extends Node3D

# Procedural spline-extruded Drift Track Builder for 3 dedicated pure-drift courses:
#   - "touge": Switchback Touge Course (long straight, 6 hairpins, S-curves, inner loop, rolling hills)
#   - "gymkhana": Gymkhana Arena & Figure-8 (central overpass bridge, 2 donut pads, 270-deg banked arc)
#   - "speed_circuit": Triple-Apex Speed Circuit (long straight, banked triple-apex, S-bends, 180 hairpin, inner S-loop)
# Strictly ZERO city buildings; mobile-lightweight MultiMeshInstance3D batching.

@export_enum("touge", "gymkhana", "speed_circuit") var track_id: String = "touge"

const TEX_ROAD := "res://assets/textures/city/road_asphalt.png"
const TEX_GRASS := "res://assets/textures/city/ground_grass_park.png"

# Shared minimap arrays read by Minimap.gd
var map_water: Array[Rect2] = []
var map_parks: Array[Rect2] = []
var map_roads: Array[Rect2] = []
var map_blocks: Array[Rect2] = []

const TRACK_ASPHALT_SHADER := """
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float road_width = 16.0;
varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// UV.x in [0..1] across road width, UV.y in meters/tile along spline.
	vec2 world_uv = v_world_pos.xz * 0.14;
	vec3 tex_rgb = texture(albedo_tex, world_uv).rgb;
	vec3 det = texture(albedo_tex, world_uv * 2.6 + vec2(0.07)).rgb;
	vec3 col = mix(tex_rgb, det, 0.35) * vec3(0.84, 0.86, 0.90);

	// Crisp white outer edge lines.
	float edge = abs(UV.x - 0.5) * 2.0;
	float white_line = smoothstep(0.90, 0.93, edge) * (1.0 - smoothstep(0.96, 0.985, edge));

	// Pre-baked dark rubber skid marks weaving along drift racing lines.
	float s1 = exp(-pow((UV.x - (0.35 + 0.14 * sin(UV.y * 0.11))) * 9.0, 2.0));
	float s2 = exp(-pow((UV.x - (0.65 - 0.14 * sin(UV.y * 0.11 + 0.4))) * 9.0, 2.0));
	float rubber = clamp((s1 + s2) * 0.42, 0.0, 0.52);

	col = mix(col, vec3(0.08, 0.08, 0.09), rubber);
	col = mix(col, vec3(0.92, 0.91, 0.88), white_line * 0.85);
	ALBEDO = col;
	ROUGHNESS = clamp(0.74 - rubber * 0.18, 0.45, 0.90);
	METALLIC = 0.04;
}
"""

const GRASS_SHADER := """
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 tex_rgb = texture(albedo_tex, v_world_pos.xz * 0.18).rgb;
	vec3 det = texture(albedo_tex, v_world_pos.xz * 0.04).rgb;
	ALBEDO = mix(tex_rgb, det, 0.35) * vec3(0.68, 0.76, 0.56);
	ROUGHNESS = 0.95;
	METALLIC = 0.0;
}
"""

var _mat_asphalt: ShaderMaterial
var _mat_grass: ShaderMaterial
var _mat_curb_red: StandardMaterial3D
var _mat_curb_white: StandardMaterial3D
var _mat_concrete: StandardMaterial3D
var _mat_tire: StandardMaterial3D
var _mat_gravel: StandardMaterial3D
var _mat_cone: StandardMaterial3D

var _curb_red_xforms: Array[Transform3D] = []
var _curb_white_xforms: Array[Transform3D] = []
var _wall_xforms: Array[Transform3D] = []
var _tire_xforms: Array[Transform3D] = []
var _cone_xforms: Array[Transform3D] = []
var _drift_zones: Array[Dictionary] = []
var _all_track_pts: PackedVector3Array = PackedVector3Array()


func _ready() -> void:
	_init_materials()
	var root_track := Node3D.new()
	root_track.name = "TrackGeometry"
	add_child(root_track)

	# Flat base collider at Y = 0 so flat ribbons never snag.
	var base_body := StaticBody3D.new()
	base_body.name = "BaseGroundCollider"
	var base_col := CollisionShape3D.new()
	var base_box := BoxShape3D.new()
	base_box.size = Vector3(800.0, 1.0, 800.0)
	base_col.shape = base_box
	base_col.position = Vector3(0.0, -0.5, 0.0)
	base_body.add_child(base_col)
	root_track.add_child(base_body)

	match track_id:
		"touge":
			_build_touge(root_track)
		"gymkhana":
			_build_gymkhana(root_track)
		"speed_circuit":
			_build_speed_circuit(root_track)

	_build_terrain(root_track)
	_flush_multimeshes(root_track)


func _init_materials() -> void:
	var ash := Shader.new()
	ash.code = TRACK_ASPHALT_SHADER
	_mat_asphalt = ShaderMaterial.new()
	_mat_asphalt.shader = ash
	if ResourceLoader.exists(TEX_ROAD):
		_mat_asphalt.set_shader_parameter("albedo_tex", load(TEX_ROAD))

	var gsh := Shader.new()
	gsh.code = GRASS_SHADER
	_mat_grass = ShaderMaterial.new()
	_mat_grass.shader = gsh
	if ResourceLoader.exists(TEX_GRASS):
		_mat_grass.set_shader_parameter("albedo_tex", load(TEX_GRASS))

	_mat_curb_red = StandardMaterial3D.new()
	_mat_curb_red.albedo_color = Color(0.84, 0.16, 0.14)
	_mat_curb_red.roughness = 0.78

	_mat_curb_white = StandardMaterial3D.new()
	_mat_curb_white.albedo_color = Color(0.92, 0.91, 0.88)
	_mat_curb_white.roughness = 0.80

	_mat_concrete = StandardMaterial3D.new()
	_mat_concrete.albedo_color = Color(0.56, 0.57, 0.58)
	_mat_concrete.roughness = 0.90

	_mat_tire = StandardMaterial3D.new()
	_mat_tire.albedo_color = Color(0.11, 0.11, 0.12)
	_mat_tire.roughness = 0.88

	_mat_gravel = StandardMaterial3D.new()
	_mat_gravel.albedo_color = Color(0.62, 0.56, 0.46)
	_mat_gravel.roughness = 0.96

	_mat_cone = StandardMaterial3D.new()
	_mat_cone.albedo_color = Color(0.95, 0.42, 0.08)
	_mat_cone.roughness = 0.55


func _build_touge(parent: Node3D) -> void:
	# Switchback Touge Course: long launch straight, 6 tight switchback hairpins, S-curves, inner loop.
	var pts: Array[Vector3] = [
		Vector3(0.0, 0.02, -60.0),
		Vector3(0.0, 0.02, 45.0),
		Vector3(18.0, 0.02, 95.0),
		Vector3(75.0, 0.02, 105.0),   # Hairpin 1 exit
		Vector3(110.0, 0.02, 65.0),
		Vector3(55.0, 0.02, 30.0),    # Hairpin 2
		Vector3(25.0, 0.02, -5.0),
		Vector3(85.0, 0.02, -35.0),   # Hairpin 3
		Vector3(125.0, 0.02, -10.0),
		Vector3(145.0, 0.02, -65.0),  # S-curve into Hairpin 4
		Vector3(90.0, 0.02, -95.0),
		Vector3(35.0, 0.02, -75.0),   # Hairpin 5
		Vector3(-25.0, 0.02, -105.0),
		Vector3(-75.0, 0.02, -85.0),  # Hairpin 6
		Vector3(-60.0, 0.02, -30.0),
		Vector3(-25.0, 0.02, -75.0),
	]
	_extrude_spline(parent, pts, true, 15.0, [], [], true, true)
	# Inner circular turnaround loop.
	_add_donut_pad(parent, Vector3(68.0, 0.025, 0.0), 18.0, 9.0, false)
	_drift_zones = [
		{"name": "TOUGE HAIRPIN 1", "center_x": 75.0, "center_z": 105.0, "radius": 26.0, "target": 120.0, "progress": 0.0},
		{"name": "SWITCHBACK S-BEND", "center_x": 55.0, "center_z": 30.0, "radius": 26.0, "target": 140.0, "progress": 0.0},
		{"name": "UPPER HAIRPIN", "center_x": 90.0, "center_z": -95.0, "radius": 26.0, "target": 130.0, "progress": 0.0},
		{"name": "RETURN LOOP", "center_x": -75.0, "center_z": -85.0, "radius": 26.0, "target": 130.0, "progress": 0.0},
	]


func _build_gymkhana(parent: Node3D) -> void:
	# Gymkhana Arena & Figure-8: central overpass bridge + 2 donut pads + wide 270-deg banked outer arc.
	var outer_pts: Array[Vector3] = [
		Vector3(0.0, 0.02, -70.0),
		Vector3(0.0, 0.02, 45.0),
		Vector3(45.0, 0.02, 105.0),
		Vector3(115.0, 0.02, 95.0),
		Vector3(145.0, 0.02, 25.0),   # 270-deg banked outer sweeping arc
		Vector3(120.0, 0.02, -55.0),
		Vector3(60.0, 0.02, -95.0),
		Vector3(-45.0, 0.02, -105.0),
		Vector3(-115.0, 0.02, -65.0),
		Vector3(-125.0, 0.02, 15.0),
		Vector3(-85.0, 0.02, 85.0),
		Vector3(-25.0, 0.02, 95.0),
	]
	var banks: Array[float] = [0.0, 0.0, 4.0, 7.0, 8.0, 7.0, 4.0, 0.0, 3.0, 5.0, 4.0, 0.0]
	_extrude_spline(parent, outer_pts, true, 16.0, [], banks, true, true)

	# Central Figure-8 Overpass Bridge (smoothly rises to Y=4.5m over X=0, Z=0).
	var bridge_pts: Array[Vector3] = [
		Vector3(-68.0, 0.02, 0.0),
		Vector3(-36.0, 1.4, 0.0),
		Vector3(0.0, 4.4, 0.0),
		Vector3(36.0, 1.4, 0.0),
		Vector3(68.0, 0.02, 0.0),
	]
	_extrude_spline(parent, bridge_pts, false, 13.0, [], [], false, true, true)

	# Two large Gymkhana Donut Pads with central guide poles & cones.
	_add_donut_pad(parent, Vector3(-66.0, 0.025, 44.0), 22.0, 3.2, true)
	_add_donut_pad(parent, Vector3(72.0, 0.025, -42.0), 22.0, 3.2, true)
	_drift_zones = [
		{"name": "WEST DONUT PAD", "center_x": -66.0, "center_z": 44.0, "radius": 25.0, "target": 140.0, "progress": 0.0},
		{"name": "EAST DONUT PAD", "center_x": 72.0, "center_z": -42.0, "radius": 25.0, "target": 140.0, "progress": 0.0},
		{"name": "270 BANKED SWEEP", "center_x": 145.0, "center_z": 25.0, "radius": 32.0, "target": 160.0, "progress": 0.0},
		{"name": "FIGURE-8 CROSS", "center_x": 0.0, "center_z": 0.0, "radius": 24.0, "target": 120.0, "progress": 0.0},
	]


func _build_speed_circuit(parent: Node3D) -> void:
	# Triple-Apex Speed Circuit: long initiation straight, banked triple-apex sweep, S-bends, 180 hairpin, inner S-loop.
	var pts: Array[Vector3] = [
		Vector3(0.0, 0.02, -85.0),
		Vector3(0.0, 0.02, 70.0),     # Long initiation straight
		Vector3(38.0, 0.02, 135.0),   # Triple-apex entry
		Vector3(105.0, 0.02, 145.0),  # Apex 1
		Vector3(165.0, 0.02, 100.0),  # Apex 2
		Vector3(175.0, 0.02, 25.0),   # Apex 3
		Vector3(120.0, 0.02, -25.0),  # Rapid S-bend left
		Vector3(75.0, 0.02, 15.0),    # Rapid S-bend right
		Vector3(45.0, 0.02, -45.0),   # Inner technical S-loop
		Vector3(105.0, 0.02, -95.0),  # Deep late-apex 180 hairpin
		Vector3(55.0, 0.02, -135.0),
		Vector3(-20.0, 0.02, -125.0),
	]
	var banks: Array[float] = [0.0, 0.0, 5.0, 8.0, 8.0, 6.0, 0.0, 0.0, 2.0, 5.0, 3.0, 0.0]
	_extrude_spline(parent, pts, true, 17.5, [], banks, true, true)

	# Gravel runoff traps outside high-speed apexes.
	for gp in [Vector3(175.0, 0.008, 115.0), Vector3(115.0, 0.008, -115.0), Vector3(-25.0, 0.008, -135.0)]:
		var gm := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(46.0, 32.0)
		gm.mesh = pm
		gm.material_override = _mat_gravel
		gm.position = gp
		parent.add_child(gm)

	_drift_zones = [
		{"name": "TRIPLE-APEX SWEEP", "center_x": 135.0, "center_z": 115.0, "radius": 42.0, "target": 180.0, "progress": 0.0},
		{"name": "RAPID S-BENDS", "center_x": 95.0, "center_z": -5.0, "radius": 28.0, "target": 140.0, "progress": 0.0},
		{"name": "LATE-APEX 180", "center_x": 95.0, "center_z": -105.0, "radius": 30.0, "target": 150.0, "progress": 0.0},
	]


func _extrude_spline(parent: Node3D, pts: Array[Vector3], closed: bool, width: float, _widths: Array, banks: Array, add_curbs: bool, add_walls: bool, force_collider: bool = false) -> void:
	var curve := Curve3D.new()
	curve.bake_interval = 2.0
	for i in pts.size():
		var prev_p: Vector3 = pts[(i - 1 + pts.size()) % pts.size()] if closed else pts[maxi(i - 1, 0)]
		var next_p: Vector3 = pts[(i + 1) % pts.size()] if closed else pts[mini(i + 1, pts.size() - 1)]
		var tangent := (next_p - prev_p) * 0.24
		curve.add_point(pts[i], -tangent, tangent)
	if closed:
		curve.closed = true

	var baked := curve.get_baked_points()
	if baked.size() < 4:
		return

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w := width * 0.5
	var dist_acc := 0.0
	var need_col := force_collider or not banks.is_empty()

	for i in baked.size():
		var p: Vector3 = baked[i]
		_all_track_pts.append(p)
		var p_next: Vector3 = baked[(i + 1) % baked.size()] if closed else baked[mini(i + 1, baked.size() - 1)]
		var p_prev: Vector3 = baked[(i - 1 + baked.size()) % baked.size()] if closed else baked[maxi(i - 1, 0)]
		if i > 0:
			dist_acc += p.distance_to(baked[i - 1])

		var fwd := (p_next - p_prev).normalized()
		var right := fwd.cross(Vector3.UP).normalized()
		var bank_deg := 0.0
		if not banks.is_empty():
			var t := float(i) / float(maxi(baked.size() - 1, 1)) * float(banks.size() - 1)
			var idx0 := mini(int(t), banks.size() - 1)
			var idx1 := mini(idx0 + 1, banks.size() - 1)
			bank_deg = lerpf(float(banks[idx0]), float(banks[idx1]), t - float(idx0))
		var bank_rot := Basis(fwd, deg_to_rad(bank_deg))
		right = (bank_rot * right).normalized()
		var up := right.cross(fwd).normalized()

		var v_l := p - right * half_w
		var v_r := p + right * half_w
		if i > 0:
			var p_prev_pt: Vector3 = baked[i - 1]
			var prev_next: Vector3 = baked[(i) % baked.size()]
			var prev_prev: Vector3 = baked[(i - 2 + baked.size()) % baked.size()] if closed else baked[maxi(i - 2, 0)]
			var pfwd := (prev_next - prev_prev).normalized()
			var pright := pfwd.cross(Vector3.UP).normalized()
			var pbank := 0.0
			if not banks.is_empty():
				var pt := float(i - 1) / float(maxi(baked.size() - 1, 1)) * float(banks.size() - 1)
				var pidx0 := mini(int(pt), banks.size() - 1)
				var pidx1 := mini(pidx0 + 1, banks.size() - 1)
				pbank = lerpf(float(banks[pidx0]), float(banks[pidx1]), pt - float(pidx0))
			pright = (Basis(pfwd, deg_to_rad(pbank)) * pright).normalized()
			var pv_l := p_prev_pt - pright * half_w
			var pv_r := p_prev_pt + pright * half_w
			var prev_d := dist_acc - p.distance_to(p_prev_pt)

			st.set_normal(up); st.set_uv(Vector2(0.0, prev_d * 0.1)); st.add_vertex(pv_l)
			st.set_normal(up); st.set_uv(Vector2(1.0, dist_acc * 0.1)); st.add_vertex(v_r)
			st.set_normal(up); st.set_uv(Vector2(1.0, prev_d * 0.1)); st.add_vertex(pv_r)

			st.set_normal(up); st.set_uv(Vector2(0.0, prev_d * 0.1)); st.add_vertex(pv_l)
			st.set_normal(up); st.set_uv(Vector2(0.0, dist_acc * 0.1)); st.add_vertex(v_l)
			st.set_normal(up); st.set_uv(Vector2(1.0, dist_acc * 0.1)); st.add_vertex(v_r)

		# Curbs & perimeter barriers sampled every ~2.5m.
		if i % 2 == 0 and i > 1 and i < baked.size() - 2:
			var fwd_next := (baked[(i + 2) % baked.size()] - p).normalized()
			var turn_cross := fwd.cross(fwd_next).y
			if add_curbs and absf(turn_cross) > 0.035:
				var side_sign := 1.0 if turn_cross > 0.0 else -1.0
				var curb_p := p + right * (side_sign * (half_w + 0.55)) + Vector3(0.0, 0.06, 0.0)
				var cb := Basis(right, up, -fwd).scaled_local(Vector3(1.1, 0.12, 2.2))
				if (i >> 1) % 2 == 0:
					_curb_red_xforms.append(Transform3D(cb, curb_p))
				else:
					_curb_white_xforms.append(Transform3D(cb, curb_p))
			if add_walls and i % 4 == 0:
				for s: float in [-1.0, 1.0]:
					var wall_off: float = half_w + (3.2 if force_collider else 5.5)
					var wp: Vector3 = p + right * (s * wall_off) + Vector3(0.0, 0.55, 0.0)
					var wb := Basis(right, up, -fwd).scaled_local(Vector3(0.6, 1.1, 6.2))
					_wall_xforms.append(Transform3D(wb, wp))
					if s > 0.0 and absf(turn_cross) > 0.04:
						_tire_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.1, 1.0, 1.1)), wp - right * (s * 0.9) + Vector3(0.0, -0.05, 0.0)))

		map_roads.append(Rect2(p.x - half_w, p.z - half_w, width, width))

	var mesh := st.commit()
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _mat_asphalt
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

	if need_col:
		mi.create_trimesh_collision()


func _add_donut_pad(parent: Node3D, center: Vector3, outer_r: float, inner_r: float, with_cones: bool) -> void:
	var pad := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = outer_r
	cyl.bottom_radius = outer_r
	cyl.height = 0.05
	cyl.radial_segments = 36
	pad.mesh = cyl
	pad.material_override = _mat_asphalt
	pad.position = center
	pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(pad)
	map_roads.append(Rect2(center.x - outer_r, center.z - outer_r, outer_r * 2.0, outer_r * 2.0))

	if with_cones:
		# Central guide pole + ring of orange cones.
		var pole := MeshInstance3D.new()
		var pcyl := CylinderMesh.new()
		pcyl.top_radius = 0.25
		pcyl.bottom_radius = 0.30
		pcyl.height = 5.5
		pole.mesh = pcyl
		pole.material_override = _mat_concrete
		pole.position = center + Vector3(0.0, 2.75, 0.0)
		parent.add_child(pole)
		for a_i in 10:
			var ang := TAU * float(a_i) / 10.0
			var cp := center + Vector3(cos(ang) * inner_r, 0.45, sin(ang) * inner_r)
			_cone_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.65, 0.9, 0.65)), cp))


func _build_terrain(parent: Node3D) -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(760.0, 760.0)
	pm.subdivide_width = 56
	pm.subdivide_depth = 56
	var mesh: ArrayMesh = ArrayMesh.new()
	var st := SurfaceTool.new()
	st.create_from(pm, 0)
	var arr := st.commit_to_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	if track_id == "touge":
		var noise := FastNoiseLite.new()
		noise.seed = 404
		noise.frequency = 0.012
		for i in verts.size():
			var v := verts[i]
			var min_d := 999.0
			for j in range(0, _all_track_pts.size(), 3):
				var tp := _all_track_pts[j]
				min_d = minf(min_d, Vector2(v.x - tp.x, v.z - tp.z).length())
			var h_blend := clampf((min_d - 18.0) / 38.0, 0.0, 1.0)
			v.y = maxf(noise.get_noise_2d(v.x, v.z) * 26.0 + 10.0, 0.0) * h_blend
			verts[i] = v
		arr[Mesh.ARRAY_VERTEX] = verts
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.name = "NaturalTerrain"
	mi.mesh = mesh
	mi.material_override = _mat_grass
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _flush_multimeshes(parent: Node3D) -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	_emit_mm(parent, box, _mat_curb_red, _curb_red_xforms, 190.0)
	_emit_mm(parent, box, _mat_curb_white, _curb_white_xforms, 190.0)
	_emit_mm(parent, box, _mat_concrete, _wall_xforms, 220.0)
	for xf in _wall_xforms:
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3.ONE
		cs.shape = bs
		sb.add_child(cs)
		sb.transform = xf
		parent.add_child(sb)

	var tire_m := CylinderMesh.new()
	tire_m.top_radius = 0.5
	tire_m.bottom_radius = 0.5
	tire_m.height = 1.0
	tire_m.radial_segments = 10
	_emit_mm(parent, tire_m, _mat_tire, _tire_xforms, 180.0)

	var cone_m := CylinderMesh.new()
	cone_m.top_radius = 0.12
	cone_m.bottom_radius = 0.48
	cone_m.height = 1.0
	cone_m.radial_segments = 8
	_emit_mm(parent, cone_m, _mat_cone, _cone_xforms, 160.0)


func _emit_mm(parent: Node3D, mesh: Mesh, mat: Material, xforms: Array[Transform3D], cull_dist: float) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.visibility_range_end = cull_dist
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)


func get_drift_zones() -> Array[Dictionary]:
	return _drift_zones
