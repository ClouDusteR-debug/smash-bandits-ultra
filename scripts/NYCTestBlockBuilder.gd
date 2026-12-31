extends Node3D

# Assembles a lightweight ~300m Manhattan Canyon test avenue from Sculta .glb assets:
# - Shared StandardMaterial3D slot mapping (res://assets/materials/nyc/)
# - BoxShape3D colliders on buildings (zero heavy trimesh colliders)
# - MultiMeshInstance3D street props (visibility_range_end = 140m)
# - Destructible curb fire hydrants + Brooklyn-style bridge over mobile water shader.
const SMASH_SCRIPT := preload("res://scripts/SmashProp.gd")
const SHADER_WATER := preload("res://shaders/mobile_water.gdshader")

const BLDG_ARTDECO := preload("res://assets/nyc_sculta/bldg_artdeco_tower.glb")
const BLDG_GLASS := preload("res://assets/nyc_sculta/bldg_glass_modern.glb")
const BLDG_SOHO := preload("res://assets/nyc_sculta/bldg_brick_soho.glb")
const BLDG_PREWAR := preload("res://assets/nyc_sculta/bldg_prewar_midrise.glb")
const BRIDGE_TOWER := preload("res://assets/nyc_sculta/bridge_tower.glb")
const BRIDGE_DECK := preload("res://assets/nyc_sculta/bridge_deck_segment.glb")

const PROP_LAMP := preload("res://assets/nyc_sculta/prop_streetlamp.glb")
const PROP_SIGNAL := preload("res://assets/nyc_sculta/prop_traffic_signal.glb")
const PROP_WATER_TANK := preload("res://assets/nyc_sculta/prop_water_tower.glb")
const PROP_AC := preload("res://assets/nyc_sculta/prop_rooftop_ac.glb")
const PROP_HYDRANT := preload("res://assets/nyc_sculta/prop_fire_hydrant.glb")
const PROP_SUBWAY := preload("res://assets/nyc_sculta/prop_subway_rail.glb")
const PROP_BARRIER := preload("res://assets/nyc_sculta/prop_jersey_barrier.glb")

var _mats: Dictionary = {}
var _mat_water: ShaderMaterial
var _player: Node3D


func _ready() -> void:
	_load_nyc_materials()
	_player = get_node_or_null("PlayerCar") as Node3D
	_build_avenue_ground()
	_build_canyon_buildings()
	_build_bridge_and_river()
	_build_props_multimesh()
	_spawn_hydrants()


func _process(_delta: float) -> void:
	if _player and _player.global_position.y < -3.0:
		_player.global_position = Vector3(0.0, 0.7, 0.0)
		_player.global_rotation = Vector3.ZERO
		if _player is RigidBody3D:
			_player.linear_velocity = Vector3.ZERO
			_player.angular_velocity = Vector3.ZERO


func _load_nyc_materials() -> void:
	for k in ["nyc_glass_a", "nyc_glass_b", "nyc_brick", "nyc_limestone", "nyc_stone", "nyc_metal_dark", "nyc_yellow", "nyc_red", "nyc_asphalt", "nyc_sidewalk"]:
		var path := "res://assets/materials/nyc/%s.tres" % k
		if ResourceLoader.exists(path):
			_mats[k] = load(path)
	_mat_water = ShaderMaterial.new()
	_mat_water.shader = SHADER_WATER
	if ResourceLoader.exists("res://assets/textures/city/water_normal.png"):
		_mat_water.set_shader_parameter("normal_map", load("res://assets/textures/city/water_normal.png"))
	_mat_water.set_shader_parameter("shore_z", 242.0)


func _build_avenue_ground() -> void:
	var road_grp := Node3D.new()
	road_grp.name = "AvenueGround"
	add_child(road_grp)
	# Flat drivable slab (300m avenue Z=-60..240, 64m wide sidewalks + road).
	_add_static_box(road_grp, Vector3(0.0, -0.5, 90.0), Vector3(72.0, 1.0, 300.0), _mats.get("nyc_sidewalk"), false)
	# Smooth main asphalt ribbon (16m wide).
	_add_visual_box(road_grp, Vector3(0.0, 0.015, 90.0), Vector3(16.0, 0.03, 300.0), _mats.get("nyc_asphalt"), false)
	# 2 cross-street intersections at Z=60 and Z=160.
	for cz in [60.0, 160.0]:
		_add_visual_box(road_grp, Vector3(0.0, 0.016, cz), Vector3(72.0, 0.03, 14.0), _mats.get("nyc_asphalt"), false)
	# Double yellow centerlines (batched MultiMesh).
	var dash_xf: Array[Transform3D] = []
	for z in range(-48, 236, 12):
		if absf(float(z) - 60.0) < 9.0 or absf(float(z) - 160.0) < 9.0:
			continue
		dash_xf.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.28, 0.02, 5.0)), Vector3(0.0, 0.035, float(z))))
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	_emit_mm(road_grp, bm, _mats.get("nyc_yellow"), dash_xf, 180.0, false)


func _build_canyon_buildings() -> void:
	var grp := Node3D.new()
	grp.name = "NYCBuildings"
	add_child(grp)
	var rng := RandomNumberGenerator.new()
	rng.seed = 2120
	var catalog := [
		[BLDG_ARTDECO, Vector3(22.6, 78.7, 23.9), 0.0],
		[BLDG_GLASS, Vector3(24.0, 84.95, 20.0), 0.0],
		[BLDG_SOHO, Vector3(18.6, 22.3, 15.8), 22.3],
		[BLDG_PREWAR, Vector3(20.2, 35.7, 18.2), 35.7],
	]
	var z_slots := [-40.0, -12.0, 16.0, 42.0, 82.0, 110.0, 138.0, 182.0, 210.0]
	for zi in z_slots.size():
		var bz: float = z_slots[zi]
		for side: float in [-1.0, 1.0]:
			var pick: Array = catalog[(zi + (1 if side > 0.0 else 0)) % catalog.size()]
			var packed: PackedScene = pick[0]
			var box_sz: Vector3 = pick[1]
			var roof_h: float = pick[2]
			var inst := packed.instantiate() as Node3D
			var sx := rng.randf_range(0.95, 1.05)
			var sy := rng.randf_range(0.92, 1.12)
			inst.scale = Vector3(sx, sy, sx)
			inst.rotation.y = (PI * 0.5) if side < 0.0 else (-PI * 0.5)
			var bx := side * (16.5 + box_sz.x * 0.5 * sx)
			inst.position = Vector3(bx, 0.0, bz)
			_apply_nyc_materials(inst)
			grp.add_child(inst)

			# Simple BoxShape3D collider (never heavy trimesh!).
			_add_static_collider(grp, Vector3(bx, box_sz.y * sy * 0.5, bz), Vector3(box_sz.x * sx, box_sz.y * sy, box_sz.z * sx))

			# Rooftop water tower + AC unit on mid-rise roofs.
			if roof_h > 0.0:
				var ry := roof_h * sy
				var wt := PROP_WATER_TANK.instantiate() as Node3D
				wt.position = Vector3(bx - side * 2.5, ry, bz - 2.0)
				_apply_nyc_materials(wt)
				grp.add_child(wt)
				var ac := PROP_AC.instantiate() as Node3D
				ac.position = Vector3(bx + side * 2.5, ry, bz + 2.5)
				_apply_nyc_materials(ac)
				grp.add_child(ac)


func _build_bridge_and_river() -> void:
	var br := Node3D.new()
	br.name = "BrooklynBridgeSection"
	add_child(br)
	# Lightweight mobile water plane under Z = 242..342.
	var wm := PlaneMesh.new()
	wm.size = Vector2(280.0, 110.0)
	var wi := MeshInstance3D.new()
	wi.mesh = wm
	wi.material_override = _mat_water
	wi.position = Vector3(0.0, -2.2, 295.0)
	br.add_child(wi)

	# 4 modular bridge deck segments (Z = 250, 270, 290, 310) + flat drivable collider.
	for dz in [250.0, 270.0, 290.0, 310.0]:
		var seg := BRIDGE_DECK.instantiate() as Node3D
		seg.position = Vector3(0.0, 0.0, dz)
		_apply_nyc_materials(seg)
		br.add_child(seg)
	_add_static_collider(br, Vector3(0.0, -0.4, 280.0), Vector3(14.4, 0.8, 80.0))
	_add_static_collider(br, Vector3(-7.6, 0.55, 280.0), Vector3(0.8, 1.1, 80.0))
	_add_static_collider(br, Vector3(7.6, 0.55, 280.0), Vector3(0.8, 1.1, 80.0))

	# Twin Gothic stone bridge towers spanning the road.
	for tz in [250.0, 300.0]:
		var tw := BRIDGE_TOWER.instantiate() as Node3D
		tw.position = Vector3(0.0, 0.0, tz)
		_apply_nyc_materials(tw)
		br.add_child(tw)


func _build_props_multimesh() -> void:
	var props := Node3D.new()
	props.name = "NYCProps_MultiMesh"
	add_child(props)

	var lamp_xf: Array[Transform3D] = []
	for z in range(-45, 235, 28):
		lamp_xf.append(Transform3D(Basis.IDENTITY, Vector3(-9.2, 0.0, float(z))))
		lamp_xf.append(Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)), Vector3(9.2, 0.0, float(z))))
	_emit_glb_mm(props, PROP_LAMP, lamp_xf, 140.0)

	var sig_xf: Array[Transform3D] = []
	for cz in [52.0, 152.0]:
		sig_xf.append(Transform3D(Basis.IDENTITY, Vector3(-9.5, 0.0, cz)))
		sig_xf.append(Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)), Vector3(9.5, 0.0, cz + 16.0)))
	_emit_glb_mm(props, PROP_SIGNAL, sig_xf, 140.0)

	var sub_xf: Array[Transform3D] = [
		Transform3D(Basis.IDENTITY, Vector3(-13.5, 0.0, 28.0)),
		Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)), Vector3(13.5, 0.0, 124.0)),
	]
	_emit_glb_mm(props, PROP_SUBWAY, sub_xf, 140.0)

	var bar_xf: Array[Transform3D] = []
	for z in range(-36, 230, 36):
		bar_xf.append(Transform3D(Basis.IDENTITY, Vector3(-8.4, 0.0, float(z))))
		bar_xf.append(Transform3D(Basis.IDENTITY, Vector3(8.4, 0.0, float(z))))
	_emit_glb_mm(props, PROP_BARRIER, bar_xf, 140.0)


func _spawn_hydrants() -> void:
	for hz: float in [-24.0, 12.0, 46.0, 96.0, 144.0, 196.0]:
		for side: float in [-1.0, 1.0]:
			var rb := RigidBody3D.new()
			rb.set_script(SMASH_SCRIPT)
			rb.set("points", 75)
			rb.set("label_text", "HYDRANT!")
			rb.set("shake_amount", 0.16)
			rb.mass = 2.0
			rb.position = Vector3(side * 8.8, 0.45, hz)
			var col := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(0.5, 0.9, 0.5)
			col.shape = box
			rb.add_child(col)
			var mesh := PROP_HYDRANT.instantiate() as Node3D
			mesh.position = Vector3(0.0, -0.45, 0.0)
			_apply_nyc_materials(mesh)
			rb.add_child(mesh)
			add_child(rb)


func _apply_nyc_materials(node: Node) -> void:
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh:
			for si in n.mesh.get_surface_count():
				var m: Material = n.mesh.surface_get_material(si)
				if m and _mats.has(m.resource_name):
					n.set_surface_override_material(si, _mats[m.resource_name])
		for ch in n.get_children():
			stack.append(ch)


func _emit_glb_mm(parent: Node, scene: PackedScene, xforms: Array[Transform3D], cull_dist: float) -> void:
	if xforms.is_empty():
		return
	var inst := scene.instantiate()
	var meshes: Array[MeshInstance3D] = []
	var stack: Array[Node] = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh:
			meshes.append(n)
		for ch in n.get_children():
			stack.append(ch)
	for mi in meshes:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mi.mesh
		mm.instance_count = xforms.size()
		for i in xforms.size():
			mm.set_instance_transform(i, xforms[i] * mi.transform)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.visibility_range_end = cull_dist
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh.get_surface_count() > 0:
			var sm: Material = mi.mesh.surface_get_material(0)
			if sm and _mats.has(sm.resource_name):
				mmi.material_override = _mats[sm.resource_name]
		parent.add_child(mmi)
	inst.free()


func _emit_mm(parent: Node, mesh: Mesh, mat: Material, xforms: Array[Transform3D], cull_dist: float, cast_shadow: bool) -> void:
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
	if mat:
		mmi.material_override = mat
	if cull_dist > 0.0:
		mmi.visibility_range_end = cull_dist
	if not cast_shadow:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)


func _add_static_box(parent: Node, pos: Vector3, size: Vector3, mat: Material, cast_shadow: bool) -> void:
	var sb := StaticBody3D.new()
	sb.position = pos
	_add_visual_box(sb, Vector3.ZERO, size, mat, cast_shadow)
	_add_static_collider(sb, Vector3.ZERO, size)
	parent.add_child(sb)


func _add_visual_box(parent: Node, pos: Vector3, size: Vector3, mat: Material, cast_shadow: bool) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	bm.material = mat
	var mi := MeshInstance3D.new()
	mi.position = pos
	mi.mesh = bm
	if not cast_shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _add_static_collider(parent: Node, pos: Vector3, size: Vector3) -> void:
	var sb := StaticBody3D.new()
	sb.position = pos
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	sb.add_child(col)
	parent.add_child(sb)
