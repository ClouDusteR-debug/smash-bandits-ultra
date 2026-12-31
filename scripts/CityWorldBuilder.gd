extends Node3D

# Builds an organic, semi-realistic mobile-light city with 3 distinct regions:
#   1. Downtown Core (wide avenues, stepped skyscrapers + rooftop AC units)
#   2. Residential Colonies (irregular blocks, narrow streets, alleys, pocket parks)
#   3. Waterfront Boulevard + Coastal Bay (scrolling normal-map water + drivable bridge)
# Keeps < 10 shared materials and uses MultiMeshInstance3D batching + zero dynamic OmniLights.
const SMASH_SCRIPT := preload("res://scripts/SmashProp.gd")
const POLICE_SCRIPT := preload("res://scripts/PoliceCar.gd")
const HEAT_MANAGER_SCRIPT := preload("res://scripts/PoliceHeatManager.gd")
const TRAFFIC_SCRIPT := preload("res://scripts/TrafficCar.gd")
const POLICE_MODEL := preload("res://assets/npc/shelby_patrol/scene.gltf")
const TRAFFIC_PACK := preload("res://assets/npc/traffic_pack/scene.gltf")
const STREETLIGHT := preload("res://assets/kaykit_city/streetlight.gltf")
const TRAFFIC_LIGHT := preload("res://assets/kaykit_city/trafficlight_A.gltf")
const BUSH := preload("res://assets/kaykit_city/bush.gltf")
const BENCH := preload("res://assets/kaykit_city/bench.gltf")
const CONE := preload("res://assets/kenney_roads/construction-cone.glb")
const BARRIER := preload("res://assets/kenney_roads/construction-barrier.glb")
const FENCE := preload("res://assets/kenney_roads/construction-fence.glb")
const DUMPSTER := preload("res://assets/kenney_roads/dumpster.glb")
const BOX_A := preload("res://assets/kaykit_city/box_A.gltf")

const TEX_ROAD := "res://assets/textures/city/road_asphalt.png"
const TEX_SIDEWALK := "res://assets/textures/city/sidewalk_concrete.png"
const TEX_DOWNTOWN := "res://assets/textures/city/building_downtown_atlas.png"
const TEX_COLONY := "res://assets/textures/city/building_colony_atlas.png"
const TEX_GRASS := "res://assets/textures/city/ground_grass_park.png"
const TEX_WATER_N := "res://assets/textures/city/water_normal.png"
const TEX_INDUSTRIAL := "res://assets/textures/city/facade_industrial.png"
const PREFAB_WAREHOUSE := preload("res://scenes/city_buildings/IndustrialWarehouseA.tscn")
const PREFAB_DEPOT := preload("res://scenes/city_buildings/IndustrialDepotB.tscn")
const SHADER_WATER := preload("res://shaders/mobile_water.gdshader")

# Shared 2D map geometry read directly by Minimap.gd (Rect2 in world XZ).
var map_water: Array[Rect2] = []
var map_parks: Array[Rect2] = []
var map_roads: Array[Rect2] = []
var map_blocks: Array[Rect2] = []

const WORLD_UV_SHADER_CODE := """
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float uv_scale = 0.1;
uniform float rough_val = 0.85;
uniform float metal_val = 0.0;
uniform float window_gloss = 0.0;
uniform float road_grain = 0.0;
varying vec3 v_world_pos;
varying vec3 v_world_normal;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 an = abs(v_world_normal);
	bool is_wall = an.y < 0.5;
	vec2 uv = is_wall ? (an.x > 0.5 ? vec2(v_world_pos.z, -v_world_pos.y) : vec2(v_world_pos.x, -v_world_pos.y)) : v_world_pos.xz;
	vec3 tex_rgb = texture(albedo_tex, uv * uv_scale).rgb;
	if (road_grain > 0.01) {
		vec3 det = texture(albedo_tex, uv * (uv_scale * 2.7 + vec2(0.03))).rgb;
		tex_rgb = mix(tex_rgb, det, 0.38);
		// Subtle asphalt aggregate normal relief without extra texture fetches.
		if (road_grain > 0.6 && !is_wall) {
			float g = dot(det, vec3(0.333)) - 0.5;
			NORMAL = normalize(NORMAL + vec3(g * 0.18, 0.0, -g * 0.18));
		}
	}
	vec3 col = tex_rgb * tint * COLOR.rgb;
	float lum = dot(tex_rgb, vec3(0.299, 0.587, 0.114));
	float glass_mask = 0.0;
	if (window_gloss > 0.05 && is_wall) {
		bool is_dt = window_gloss > 0.7;
		float cell_w = is_dt ? 2.6 : 2.2;
		float cell_h = is_dt ? 3.6 : 3.2;
		float wx = (an.x > 0.5 ? v_world_pos.z : v_world_pos.x) / cell_w;
		float wy = v_world_pos.y / cell_h;
		vec2 cell = fract(vec2(wx, wy));
		vec2 cid = floor(vec2(wx, wy));
		float pad_x = is_dt ? 0.09 : 0.18;
		float pad_y = is_dt ? 0.14 : 0.22;
		float pane = smoothstep(pad_x, pad_x + 0.04, cell.x) * (1.0 - smoothstep(1.0 - pad_x - 0.04, 1.0 - pad_x, cell.x))
			* smoothstep(pad_y, pad_y + 0.04, cell.y) * (1.0 - smoothstep(1.0 - pad_y - 0.04, 1.0 - pad_y, cell.y));
		float rnd = fract(sin(dot(cid, vec2(12.9898, 78.233))) * 43758.5453);
		float lobby = 1.0 - smoothstep(3.4, 4.4, v_world_pos.y);
		glass_mask = pane * (is_dt ? 0.95 : 0.68);
		vec3 glass_dark = is_dt ? vec3(0.11, 0.18, 0.25) : vec3(0.14, 0.17, 0.21);
		vec3 glass_warm = vec3(0.42, 0.36, 0.26);
		vec3 glass_col = mix(glass_dark, glass_warm, smoothstep(0.80, 0.97, rnd) * (0.45 + 0.55 * lobby));
		vec3 base_mat = is_dt ? (vec3(0.44, 0.46, 0.50) * (0.78 + 0.22 * tex_rgb) * tint * COLOR.rgb) : (col * (0.85 - 0.22 * lobby));
		vec3 frame_col = mix(base_mat, base_mat * 0.68, lobby * 0.65);
		col = mix(frame_col, glass_col, glass_mask);
	} else if (window_gloss > 0.05 && !is_wall) {
		// Flat gravel/tar roof top.
		col = vec3(0.24, 0.25, 0.27) * COLOR.rgb;
	}
	ALBEDO = col;
	ROUGHNESS = clamp(mix(rough_val - (lum - 0.35) * 0.14, 0.08, glass_mask), 0.07, 0.98);
	METALLIC = clamp(mix(metal_val, 0.62, glass_mask), 0.0, 0.9);
}
"""

var _world_uv_shader: Shader
var _mat_road: ShaderMaterial
var _mat_sidewalk: ShaderMaterial
var _mat_downtown: ShaderMaterial
var _mat_colony: ShaderMaterial
var _mat_grass: ShaderMaterial
var _mat_concrete: StandardMaterial3D
var _mat_yellow: StandardMaterial3D
var _mat_water: ShaderMaterial

var _roads_node: Node3D
var _blocks_node: Node3D
var _water_node: Node3D
var _props_node: Node3D
var _bounds_node: Node3D
var _police_node: Node3D

var _player: Node3D
var _hud: Node
var _respawn_cooldown: float = 0.0
var heat_manager: Node
var _dt_xforms: Array[Transform3D] = []
var _dt_colors: Array[Color] = []
var _col_xforms: Array[Transform3D] = []
var _col_colors: Array[Color] = []
var _roof_xforms: Array[Transform3D] = []
var _lamp_xforms: Array[Transform3D] = []
var _tl_xforms: Array[Transform3D] = []
var _bollard_xforms: Array[Transform3D] = []
var _tree_trunk_xforms: Array[Transform3D] = []
var _tree_canopy_xforms: Array[Transform3D] = []
var _tree_canopy_colors: Array[Color] = []
var _palm_trunk_xforms: Array[Transform3D] = []
var _palm_frond_xforms: Array[Transform3D] = []
var _curb_xforms: Array[Transform3D] = []
var _skyline_xforms: Array[Transform3D] = []
var _dash_xforms: Array[Transform3D] = []
var _cross_xforms: Array[Transform3D] = []
var _ramp_rects: Array[Rect2] = []
var _ramp_chevs: Array[Transform3D] = []
var _mat_white: StandardMaterial3D


func _ready() -> void:
	_roads_node = _ensure_group("Roads")
	_blocks_node = _ensure_group("CityBlocks")
	_water_node = _ensure_group("Water")
	_props_node = _ensure_group("Props_MultiMesh")
	_bounds_node = _ensure_group("Bounds")
	_police_node = _ensure_group("PoliceCars")

	_player = get_node_or_null("PlayerCar") as Node3D
	_hud = get_node_or_null("GameHUD")

	_init_materials()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7731

	_build_base_ground_and_roads()
	_build_water_and_bridge()
	_build_downtown(rng)
	_build_colonies(rng)
	_build_industrial_dock()
	_build_props_and_smashables(rng)
	_build_bounds()
	_build_noise_hills()
	_flush_multimeshes()
	_build_recast_navmesh()
	_build_drift_zones()

	# Check if current mode enables police (e.g., Drift Mode disables police)
	var mode_cfg: ModeConfig = PlayerGarage.active_mode if PlayerGarage.active_mode else null
	var enable_police: bool = true
	if mode_cfg:
		enable_police = mode_cfg.enable_police

	if enable_police:
		_spawn_police()
		heat_manager = HEAT_MANAGER_SCRIPT.new()
		heat_manager.name = "PoliceHeatManager"
		add_child(heat_manager)
		heat_manager.call("setup", self, _police_node, _props_node, BARRIER, CONE, SMASH_SCRIPT, Callable(self, "_spawn_single_cop"))

	_spawn_traffic_fleet()


func _process(delta: float) -> void:
	if _respawn_cooldown > 0.0:
		_respawn_cooldown -= delta
		return
	var check_node: Node3D = _player.get_node_or_null("PhysicsBall") as Node3D if _player else null
	if not check_node:
		check_node = _player
	if check_node and check_node.global_position.y < -2.2:
		_respawn_cooldown = 1.5
		check_node.global_position = Vector3(0.0, 0.9, -124.0)
		check_node.global_rotation = Vector3.ZERO
		if check_node is RigidBody3D:
			check_node.linear_velocity = Vector3.ZERO
			check_node.angular_velocity = Vector3.ZERO
		if _hud and _hud.has_method("show_popup"):
			_hud.show_popup("WATER OUT! RESPAWNED", Color(0.35, 0.85, 1.0))


func _ensure_group(node_name: String) -> Node3D:
	var n := get_node_or_null(node_name) as Node3D
	if not n:
		n = Node3D.new()
		n.name = node_name
		add_child(n)
	return n


func _load_tex(path: String) -> Texture2D:
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null


func _make_world_uv_mat(tex_path: String, tile_scale: float, tint: Color, rough: float, metal: float, win_gloss: float = 0.0, r_grain: float = 0.0) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _world_uv_shader
	var tex := _load_tex(tex_path)
	if tex:
		m.set_shader_parameter("albedo_tex", tex)
	m.set_shader_parameter("tint", Vector3(tint.r, tint.g, tint.b))
	m.set_shader_parameter("uv_scale", tile_scale)
	m.set_shader_parameter("rough_val", rough)
	m.set_shader_parameter("metal_val", metal)
	m.set_shader_parameter("window_gloss", win_gloss)
	m.set_shader_parameter("road_grain", r_grain)
	return m


func _init_materials() -> void:
	_world_uv_shader = Shader.new()
	_world_uv_shader.code = WORLD_UV_SHADER_CODE

	# 1-sample world-UV materials with luminance-based glass/asphalt roughness breakup.
	_mat_road = _make_world_uv_mat(TEX_ROAD, 0.15, Color(0.84, 0.86, 0.90), 0.70, 0.05, 0.0, 1.0)
	_mat_sidewalk = _make_world_uv_mat(TEX_SIDEWALK, 0.18, Color(0.86, 0.85, 0.81), 0.86, 0.0, 0.0, 0.35)
	_mat_downtown = _make_world_uv_mat(TEX_DOWNTOWN, 0.042, Color(0.92, 0.94, 0.98), 0.65, 0.12, 1.0, 0.0)
	_mat_colony = _make_world_uv_mat(TEX_COLONY, 0.055, Color(0.90, 0.87, 0.83), 0.86, 0.0, 0.35, 0.0)
	_mat_grass = _make_world_uv_mat(TEX_GRASS, 0.24, Color(0.68, 0.74, 0.58), 0.96, 0.0, 0.0, 0.45)

	_mat_concrete = StandardMaterial3D.new()
	_mat_concrete.albedo_color = Color(0.50, 0.51, 0.54)
	_mat_concrete.roughness = 0.88

	_mat_yellow = StandardMaterial3D.new()
	_mat_yellow.albedo_color = Color(0.90, 0.68, 0.14)
	_mat_yellow.roughness = 0.68

	_mat_white = StandardMaterial3D.new()
	_mat_white.albedo_color = Color(0.90, 0.88, 0.84)
	_mat_white.roughness = 0.85

	_mat_water = ShaderMaterial.new()
	_mat_water.shader = SHADER_WATER
	var wn := _load_tex(TEX_WATER_N)
	if wn:
		_mat_water.set_shader_parameter("normal_map", wn)


func _build_base_ground_and_roads() -> void:
	# Smooth flat drivable city slab (top surface strictly at Y = 0, no shadow casting).
	_add_static_box(_roads_node, Vector3(0.0, -0.5, 92.0), Vector3(720.0, 1.0, 476.0), _mat_sidewalk, false)

	# Road strips (flat visual decals just above Y=0 so cars never snag seams).
	var road_specs := [
		# Downtown wide main avenues (N-S and E-W)
		Rect2(-12.0, -140.0, 24.0, 440.0),
		Rect2(-340.0, -12.0, 680.0, 24.0),
		# Waterfront Boulevard running beside the coastal bay
		Rect2(-340.0, -142.0, 680.0, 22.0),
		# Downtown southern boulevard & loop
		Rect2(-340.0, 128.0, 680.0, 20.0),
		Rect2(-130.0, -140.0, 20.0, 400.0),
		Rect2(110.0, -140.0, 20.0, 400.0),
		# West Colony narrower inner streets (irregular spacing)
		Rect2(-238.0, -140.0, 14.0, 380.0),
		Rect2(-334.0, -140.0, 14.0, 380.0),
		Rect2(-340.0, 54.0, 220.0, 14.0),
		Rect2(-340.0, -78.0, 220.0, 14.0),
		# East Colony narrower inner streets
		Rect2(218.0, -140.0, 14.0, 380.0),
		Rect2(318.0, -140.0, 14.0, 380.0),
		Rect2(120.0, 62.0, 220.0, 14.0),
		Rect2(120.0, -72.0, 220.0, 14.0),
		# South loop cross-road
		Rect2(-340.0, 248.0, 680.0, 18.0),
	]
	# Register stunt jump ramps BEFORE placing dashes so yellow lines never clip through them.
	_ramp_rects = [
		Rect2(-6.0, 42.0, 12.0, 20.0),
		Rect2(-6.5, 174.0, 13.0, 22.0),
		Rect2(-195.0, 122.0, 20.0, 12.0),
		Rect2(-6.0, -255.0, 12.0, 20.0),
	]

	for i in road_specs.size():
		var r: Rect2 = road_specs[i]
		map_roads.append(r)
		var center := Vector3(r.position.x + r.size.x * 0.5, 0.002, r.position.y + r.size.y * 0.5)
		_add_visual_box(_roads_node, center, Vector3(r.size.x, 0.004, r.size.y), _mat_road, false)
		# Dashed yellow centerlines trimmed cleanly out of intersections & ramps.
		var is_ns := r.size.y > r.size.x
		var length := r.size.y if is_ns else r.size.x
		var steps := int(length / 16.0)
		for s in steps:
			var t := -length * 0.5 + 8.0 + s * 16.0
			var dp := center + (Vector3(0.0, 0.02, t) if is_ns else Vector3(t, 0.02, 0.0))
			if _is_dash_blocked(dp, i, is_ns, road_specs):
				continue
			var ds := Vector3(0.36, 0.02, 5.2) if is_ns else Vector3(5.2, 0.02, 0.36)
			_dash_xforms.append(Transform3D(Basis.IDENTITY.scaled(ds), dp))

	# Batched zebra crosswalks at major Downtown / Waterfront intersections (1 draw call).
	for ix in [Vector3(0.0, 0.032, 0.0), Vector3(0.0, 0.032, -131.0), Vector3(-120.0, 0.032, 0.0), Vector3(120.0, 0.032, 0.0)]:
		for s in range(-9, 10, 3):
			_cross_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.4, 0.02, 4.2)), ix + Vector3(float(s), 0.0, 14.0)))
			_cross_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(1.4, 0.02, 4.2)), ix + Vector3(float(s), 0.0, -14.0)))

	# Batched 3D concrete sidewalk curbs + white road-edge shoulder lines along Downtown N-S avenue.
	for cz in [-68.0, 70.0, 198.0]:
		var clen := 96.0 if cz < 150.0 else 86.0
		_curb_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(0.45, 0.16, clen)), Vector3(-12.2, 0.08, cz)))
		_curb_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(0.45, 0.16, clen)), Vector3(12.2, 0.08, cz)))
		_cross_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(0.22, 0.02, clen)), Vector3(-11.1, 0.032, cz)))
		_cross_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(0.22, 0.02, clen)), Vector3(11.1, 0.032, cz)))
	# Batched 3D concrete curbs + white shoulder lines along E-W main avenue (trimmed at N-S intersections).
	for ex_seg in [Vector2(-61.0, 96.0), Vector2(61.0, 96.0), Vector2(-184.0, 96.0), Vector2(180.0, 86.0)]:
		_curb_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(ex_seg.y, 0.16, 0.45)), Vector3(ex_seg.x, 0.08, -12.2)))
		_curb_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(ex_seg.y, 0.16, 0.45)), Vector3(ex_seg.x, 0.08, 12.2)))
		_cross_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(ex_seg.y, 0.02, 0.22)), Vector3(ex_seg.x, 0.032, -11.1)))
		_cross_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(ex_seg.y, 0.02, 0.22)), Vector3(ex_seg.x, 0.032, 11.1)))
	# Waterfront Boulevard white shoulder lines + south-side curbs.
	_cross_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(315.0, 0.02, 0.24)), Vector3(-174.0, 0.032, -141.0)))
	_cross_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(315.0, 0.02, 0.24)), Vector3(174.0, 0.032, -141.0)))
	for wx_seg in [Vector2(-61.0, 96.0), Vector2(61.0, 96.0), Vector2(-184.0, 96.0), Vector2(180.0, 86.0)]:
		_curb_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(wx_seg.y, 0.16, 0.45)), Vector3(wx_seg.x, 0.08, -119.8)))
		_cross_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(wx_seg.y, 0.02, 0.22)), Vector3(wx_seg.x, 0.032, -120.8)))

	# Small downtown jump ramps (intentional smooth inclines only).
	_spawn_ramp(Vector3(0.0, 0.0, 52.0), 0.0, 8.0, 14.0, 11.0)
	_spawn_ramp(Vector3(0.0, 0.0, 185.0), 0.0, 9.0, 16.0, 14.0)
	_spawn_ramp(Vector3(-185.0, 0.0, 128.0), PI * 0.5, 8.0, 14.0, 11.0)


func _is_dash_blocked(dp: Vector3, self_idx: int, is_ns: bool, road_specs: Array) -> bool:
	var p2 := Vector2(dp.x, dp.z)
	for rr: Rect2 in _ramp_rects:
		if rr.grow(3.0).has_point(p2):
			return true
	for j in road_specs.size():
		if j == self_idx:
			continue
		var other: Rect2 = road_specs[j]
		var other_ns := other.size.y > other.size.x
		if other_ns == is_ns:
			continue
		if other.grow(6.5).has_point(p2):
			return true
	return false


func _build_water_and_bridge() -> void:
	# Coastal bay occupying Z < -146 (lightweight single PlaneMesh, no SSR/refraction).
	map_water.append(Rect2(-480.0, -480.0, 960.0, 334.0))
	var water_mesh := PlaneMesh.new()
	water_mesh.size = Vector2(960.0, 340.0)
	water_mesh.subdivide_width = 1
	water_mesh.subdivide_depth = 1
	var water_inst := MeshInstance3D.new()
	water_inst.name = "CoastalBay"
	water_inst.mesh = water_mesh
	water_inst.material_override = _mat_water
	water_inst.position = Vector3(0.0, -2.0, -314.0)
	_water_node.add_child(water_inst)

	# Textured concrete seawall along the Waterfront Boulevard (gap at X=-13..+13 for the bridge!).
	_add_static_box(_water_node, Vector3(-186.5, 0.65, -145.0), Vector3(347.0, 1.5, 2.0), _mat_sidewalk)
	_add_static_box(_water_node, Vector3(186.5, 0.65, -145.0), Vector3(347.0, 1.5, 2.0), _mat_sidewalk)
	_add_visual_box(_water_node, Vector3(-186.5, 1.44, -145.0), Vector3(347.0, 0.18, 2.12), _mat_yellow, false)
	_add_visual_box(_water_node, Vector3(186.5, 1.44, -145.0), Vector3(347.0, 0.18, 2.12), _mat_yellow, false)

	# Drivable Coastal Bridge crossing straight over the bay (X=0, Z=-144..-350).
	var bridge_rect := Rect2(-12.0, -350.0, 24.0, 206.0)
	map_roads.append(bridge_rect)
	_add_static_box(_roads_node, Vector3(0.0, -0.5, -247.0), Vector3(24.0, 1.0, 206.0), _mat_road, false)
	_add_static_box(_water_node, Vector3(-12.2, 0.65, -247.0), Vector3(0.9, 1.3, 206.0), _mat_concrete)
	_add_static_box(_water_node, Vector3(12.2, 0.65, -247.0), Vector3(0.9, 1.3, 206.0), _mat_concrete)
	_add_visual_box(_water_node, Vector3(-12.2, 1.34, -247.0), Vector3(0.96, 0.14, 206.0), _mat_yellow, false)
	_add_visual_box(_water_node, Vector3(12.2, 1.34, -247.0), Vector3(0.96, 0.14, 206.0), _mat_yellow, false)
	for pz in [-180.0, -230.0, -280.0, -330.0]:
		_add_visual_box(_water_node, Vector3(0.0, -3.0, pz), Vector3(20.0, 6.0, 4.0), _mat_concrete, false)
	# Island turnaround plaza at the north end of the bridge.
	_add_static_box(_roads_node, Vector3(0.0, -0.5, -372.0), Vector3(72.0, 1.0, 46.0), _mat_sidewalk, false)
	_add_visual_box(_roads_node, Vector3(0.0, 0.02, -372.0), Vector3(56.0, 0.03, 30.0), _mat_road, false)
	_add_static_box(_water_node, Vector3(0.0, 0.7, -395.0), Vector3(72.0, 1.4, 2.0), _mat_concrete)
	_add_static_box(_water_node, Vector3(-36.0, 0.7, -372.0), Vector3(2.0, 1.4, 46.0), _mat_concrete)
	_add_static_box(_water_node, Vector3(36.0, 0.7, -372.0), Vector3(2.0, 1.4, 46.0), _mat_concrete)
	map_roads.append(Rect2(-36.0, -395.0, 72.0, 46.0))
	_spawn_ramp(Vector3(0.0, 0.0, -245.0), PI, 8.0, 14.0, 10.0)


func _build_downtown(rng: RandomNumberGenerator) -> void:
	# 4 dense Downtown blocks with stepped skyscrapers, rooftop AC units, and central plazas.
	var zones := [
		Rect2(-108.0, -118.0, 92.0, 102.0),
		Rect2(16.0, -118.0, 90.0, 102.0),
		Rect2(-108.0, 16.0, 92.0, 108.0),
		Rect2(16.0, 16.0, 90.0, 108.0),
		Rect2(-108.0, 152.0, 92.0, 90.0),
		Rect2(16.0, 152.0, 90.0, 90.0),
	]
	for z: Rect2 in zones:
		map_blocks.append(z)
		# Place 2-3 varied towers per block leaving escape alleys between them!
		var cols := 2
		var rows := 2
		var cw := z.size.x / cols
		var ch := z.size.y / rows
		for ix in cols:
			for iz in rows:
				if rng.randf() < 0.14:
					# Open pocket plaza with grass & trees
					var px := z.position.x + (ix + 0.5) * cw
					var pz := z.position.y + (iz + 0.5) * ch
					_add_park(rng, Rect2(px - cw * 0.4, pz - ch * 0.4, cw * 0.8, ch * 0.8))
					continue
				var bw := rng.randf_range(cw * 0.58, cw * 0.78)
				var bd := rng.randf_range(ch * 0.58, ch * 0.78)
				var bh := rng.randf_range(18.0, 44.0)
				var cx := z.position.x + (ix + 0.5) * cw + rng.randf_range(-2.5, 2.5)
				var cz := z.position.y + (iz + 0.5) * ch + rng.randf_range(-2.5, 2.5)
				_add_downtown_tower(Vector3(cx, 0.0, cz), Vector3(bw, bh, bd), rng)


func _build_colonies(rng: RandomNumberGenerator) -> void:
	var palette := [
		Color(0.95, 0.90, 0.82),
		Color(0.88, 0.79, 0.70),
		Color(0.86, 0.89, 0.82),
		Color(0.92, 0.83, 0.79),
		Color(0.82, 0.86, 0.90),
	]
	var zones := [
		# West Residential Colony
		Rect2(-220.0, -116.0, 86.0, 34.0),
		Rect2(-220.0, -60.0, 86.0, 44.0),
		Rect2(-220.0, 16.0, 86.0, 34.0),
		Rect2(-220.0, 72.0, 86.0, 52.0),
		Rect2(-316.0, -116.0, 74.0, 34.0),
		Rect2(-316.0, -60.0, 74.0, 44.0),
		Rect2(-316.0, 16.0, 74.0, 34.0),
		Rect2(-316.0, 72.0, 74.0, 52.0),
		# East Residential Colony
		Rect2(134.0, -116.0, 80.0, 40.0),
		Rect2(134.0, -54.0, 80.0, 38.0),
		Rect2(134.0, 16.0, 80.0, 42.0),
		Rect2(134.0, 80.0, 80.0, 44.0),
		Rect2(236.0, 16.0, 78.0, 42.0),
		Rect2(236.0, 80.0, 78.0, 44.0),
		# South Colony blocks
		Rect2(-220.0, 152.0, 86.0, 90.0),
		Rect2(134.0, 152.0, 80.0, 90.0),
	]
	for z: Rect2 in zones:
		if rng.randf() < 0.22:
			_add_park(rng, z)
			continue
		map_blocks.append(z)
		var count := 3 if z.size.x > 78.0 else 2
		var step := z.size.x / count
		for i in count:
			var bw := rng.randf_range(step * 0.56, step * 0.76)
			var bd := rng.randf_range(z.size.y * 0.55, z.size.y * 0.80)
			var bh := rng.randf_range(6.5, 16.0)
			var cx := z.position.x + (i + 0.5) * step + rng.randf_range(-1.8, 1.8)
			var cz := z.position.y + z.size.y * 0.5 + rng.randf_range(-2.5, 2.5)
			var col: Color = palette[rng.randi_range(0, palette.size() - 1)]
			_col_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(bw, bh, bd)), Vector3(cx, bh * 0.5, cz)))
			_col_colors.append(col)
			_roof_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(bw + 0.5, 0.5, bd + 0.5)), Vector3(cx, bh + 0.25, cz)))
			_add_static_collider(_blocks_node, Vector3(cx, bh * 0.5, cz), Vector3(bw, bh, bd))
		# Small smashable yard fences along colony alleys.
		_spawn_smashable(FENCE, Vector3(z.position.x + z.size.x * 0.5, 0.7, z.position.y + 1.5), Vector3(2.8, 2.8, 2.8), Vector3(3.2, 1.4, 0.6), 1.8, 45, "SHORTCUT!", 0.12)


func _build_industrial_dock() -> void:
	# East waterfront Industrial / Dock zone using our modular warehouse & depot prefabs.
	var dock_rect := Rect2(236.0, -116.0, 78.0, 100.0)
	map_blocks.append(dock_rect)
	var wh := PREFAB_WAREHOUSE.instantiate() as Node3D
	wh.position = Vector3(264.0, 0.0, -94.0)
	_blocks_node.add_child(wh)
	var wh2 := PREFAB_WAREHOUSE.instantiate() as Node3D
	wh2.position = Vector3(286.0, 0.0, -34.0)
	wh2.rotation.y = PI * 0.5
	_blocks_node.add_child(wh2)
	var dep := PREFAB_DEPOT.instantiate() as Node3D
	dep.position = Vector3(294.0, 0.0, -94.0)
	dep.rotation.y = PI * 0.5
	_blocks_node.add_child(dep)
	# Smashable cargo crates in the dock yard.
	for cp in [Vector3(250.0, 0.7, -58.0), Vector3(253.0, 0.7, -58.0), Vector3(251.5, 0.7, -54.0), Vector3(268.0, 0.7, -64.0)]:
		_spawn_smashable(BOX_A, cp, Vector3(7.0, 7.0, 7.0), Vector3(1.4, 1.4, 1.4), 3.0, 60, "CARGO!", 0.2)


func _add_downtown_tower(pos: Vector3, size: Vector3, rng: RandomNumberGenerator) -> void:
	var dt_palette := [
		Color(0.82, 0.86, 0.92),
		Color(0.90, 0.84, 0.76),
		Color(0.74, 0.78, 0.82),
		Color(0.86, 0.86, 0.85),
		Color(0.76, 0.82, 0.88),
	]
	var t_col: Color = dt_palette[rng.randi_range(0, dt_palette.size() - 1)]
	_dt_xforms.append(Transform3D(Basis.IDENTITY.scaled(size), Vector3(pos.x, size.y * 0.5, pos.z)))
	_dt_colors.append(t_col)
	_add_static_collider(_blocks_node, Vector3(pos.x, size.y * 0.5, pos.z), size)
	# Ground-floor architectural concrete plinth & mid-rise cornice band.
	_roof_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(size.x + 0.7, 0.55, size.z + 0.7)), Vector3(pos.x, 4.3, pos.z)))
	# Rooftop parapet + AC unit + slim spire on tall towers.
	_roof_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(size.x + 0.6, 0.9, size.z + 0.6)), Vector3(pos.x, size.y + 0.45, pos.z)))
	_roof_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(3.6, 2.2, 3.0)), Vector3(pos.x + rng.randf_range(-3, 3), size.y + 1.9, pos.z + rng.randf_range(-3, 3))))
	if size.y > 28.0:
		var top_s := Vector3(size.x * 0.62, size.y * 0.28, size.z * 0.62)
		_dt_xforms.append(Transform3D(Basis.IDENTITY.scaled(top_s), Vector3(pos.x, size.y + top_s.y * 0.5, pos.z)))
		_dt_colors.append(t_col.darkened(0.06))
		_add_static_collider(_blocks_node, Vector3(pos.x, size.y + top_s.y * 0.5, pos.z), top_s)
		_roof_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(top_s.x + 0.5, 0.65, top_s.z + 0.5)), Vector3(pos.x, size.y + top_s.y + 0.3, pos.z)))
		_roof_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.45, 7.5, 0.45)), Vector3(pos.x, size.y + top_s.y + 4.0, pos.z)))


func _queue_tree(rng: RandomNumberGenerator, x: float, z: float, scale_f: float) -> void:
	var th := rng.randf_range(2.8, 4.4) * scale_f
	var cr := rng.randf_range(1.9, 2.7) * scale_f
	_tree_trunk_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(0.42 * scale_f, th, 0.42 * scale_f)), Vector3(x, th * 0.5, z)))
	# Multi-lobed flattened canopy (2 overlapping puffs per tree, zero extra draw calls).
	var greens := [
		Color(0.14, 0.28, 0.13),
		Color(0.18, 0.33, 0.15),
		Color(0.12, 0.24, 0.11),
		Color(0.22, 0.35, 0.16),
	]
	var c_base: Color = greens[rng.randi_range(0, greens.size() - 1)]
	_tree_canopy_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(cr * 1.15, cr * 0.72, cr * 1.05)), Vector3(x, th + cr * 0.34, z)))
	_tree_canopy_colors.append(c_base)
	var ox := rng.randf_range(-0.65, 0.65) * scale_f
	var oz := rng.randf_range(-0.65, 0.65) * scale_f
	_tree_canopy_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(cr * 0.85, cr * 0.65, cr * 0.85)), Vector3(x + ox, th + cr * 0.76, z + oz)))
	_tree_canopy_colors.append(c_base.lightened(0.10))


func _add_park(rng: RandomNumberGenerator, rect: Rect2) -> void:
	map_parks.append(rect)
	var center := Vector3(rect.position.x + rect.size.x * 0.5, 0.002, rect.position.y + rect.size.y * 0.5)
	_add_static_box(_blocks_node, center, Vector3(rect.size.x, 0.004, rect.size.y), _mat_grass, false)
	var tree_count := rng.randi_range(3, 6)
	for _i in tree_count:
		var bx := rng.randf_range(rect.position.x + 4.5, rect.end.x - 4.5)
		var bz := rng.randf_range(rect.position.y + 4.5, rect.end.y - 4.5)
		_queue_tree(rng, bx, bz, rng.randf_range(0.95, 1.35))
	_spawn_smashable(BENCH, Vector3(center.x, 0.55, center.z), Vector3(5.0, 5.0, 5.0), Vector3(2.0, 1.1, 1.0), 3.0, 60, "SMASH!", 0.16)


func _build_props_and_smashables(rng: RandomNumberGenerator) -> void:
	# Batched streetlights along main N-S, E-W, and waterfront avenues (zero dynamic OmniLights!).
	for z in range(-120, 240, 40):
		_lamp_xforms.append(Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)).scaled(Vector3(6, 6, 6)), Vector3(14.0, 0.0, float(z))))
		_lamp_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(6, 6, 6)), Vector3(-14.0, 0.0, float(z))))
	for x in range(-300, 320, 45):
		if absf(float(x)) < 16.0:
			continue
		_lamp_xforms.append(Transform3D(Basis.from_euler(Vector3(0.0, PI * 0.5, 0.0)).scaled(Vector3(6, 6, 6)), Vector3(float(x), 0.0, -142.0)))
		_lamp_xforms.append(Transform3D(Basis.from_euler(Vector3(0.0, -PI * 0.5, 0.0)).scaled(Vector3(6, 6, 6)), Vector3(float(x), 0.0, 14.0)))
		_lamp_xforms.append(Transform3D(Basis.from_euler(Vector3(0.0, PI * 0.5, 0.0)).scaled(Vector3(6, 6, 6)), Vector3(float(x), 0.0, 244.0)))

	# Break up barren outer sidewalk borders with green park belts, curbs & batched trees.
	for edge_r in [
		Rect2(-346.0, 270.0, 692.0, 50.0),
		Rect2(-354.0, -140.0, 12.0, 410.0),
		Rect2(342.0, -140.0, 12.0, 410.0),
	]:
		map_parks.append(edge_r)
		var ec := Vector3(edge_r.position.x + edge_r.size.x * 0.5, 0.002, edge_r.position.y + edge_r.size.y * 0.5)
		_add_static_box(_blocks_node, ec, Vector3(edge_r.size.x, 0.004, edge_r.size.y), _mat_grass, false)
		# Crisp low concrete curb separating grass belt from sidewalk.
		if edge_r.size.x > edge_r.size.y:
			_curb_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(edge_r.size.x, 0.16, 0.40)), Vector3(ec.x, 0.08, edge_r.position.y)))
		elif edge_r.position.x < 0.0:
			_curb_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(0.40, 0.16, edge_r.size.y)), Vector3(edge_r.end.x, 0.08, ec.z)))
		else:
			_curb_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(0.40, 0.16, edge_r.size.y)), Vector3(edge_r.position.x, 0.08, ec.z)))
		var tc := maxi(int(edge_r.get_area() / 900.0), 8)
		for _ti in tc:
			var tx := rng.randf_range(edge_r.position.x + 3.0, edge_r.end.x - 3.0)
			var tz := rng.randf_range(edge_r.position.y + 3.0, edge_r.end.y - 3.0)
			_queue_tree(rng, tx, tz, rng.randf_range(1.0, 1.65))

	# Batched traffic lights at major intersections (zero dynamic lights!).
	for ix in [Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, -131.0), Vector3(-120.0, 0.0, 0.0), Vector3(120.0, 0.0, 0.0)]:
		_tl_xforms.append(Transform3D(Basis.from_euler(Vector3(0.0, PI * 0.5, 0.0)).scaled(Vector3(6.0, 6.0, 6.0)), ix + Vector3(13.5, 0.0, 13.5)))
		_tl_xforms.append(Transform3D(Basis.from_euler(Vector3(0.0, -PI * 0.5, 0.0)).scaled(Vector3(6.0, 6.0, 6.0)), ix + Vector3(-13.5, 0.0, -13.5)))

	# Batched waterfront seawall bollards + coastal palm trees for Miami/California vibe.
	for bx in range(-320, 324, 18):
		if absf(float(bx)) < 15.0:
			continue
		_bollard_xforms.append(Transform3D(Basis.IDENTITY.scaled(Vector3(0.55, 1.0, 0.55)), Vector3(float(bx), 0.5, -142.8)))
	for px in range(-280, 290, 36):
		if absf(float(px)) < 20.0:
			continue
		_queue_palm(rng, float(px), -143.2)
	# Downtown avenue palms along sidewalk edges (culled cleanly at 190m).
	for pz in [-96.0, -40.0, 36.0, 96.0, 168.0]:
		_queue_palm(rng, -13.2, pz)
		_queue_palm(rng, 13.2, pz)

	# Smashable cones, barriers, dumpsters, and boxes for Smash Bandits fun.
	for i in 6:
		var z := 14.0 + i * 3.5
		_spawn_smashable(CONE, Vector3(-9.5, 0.6, z), Vector3(2.5, 2.5, 2.5), Vector3(0.8, 1.2, 0.8), 1.5, 25, "SMASH!", 0.1)
		_spawn_smashable(CONE, Vector3(9.5, 0.6, z), Vector3(2.5, 2.5, 2.5), Vector3(0.8, 1.2, 0.8), 1.5, 25, "SMASH!", 0.1)
	for spot in [
		Vector3(-60.0, 0.6, 0.0), Vector3(60.0, 0.6, 0.0),
		Vector3(-180.0, 0.6, -130.0), Vector3(180.0, 0.6, -130.0),
	]:
		_spawn_smashable(BARRIER, spot, Vector3(2.2, 2.2, 2.2), Vector3(2.2, 1.2, 0.8), 4.0, 75, "CRASH!", 0.25)
	for d_pos in [Vector3(-11.0, 0.9, 95.0), Vector3(11.0, 0.9, -65.0), Vector3(-126.0, 0.9, 45.0), Vector3(115.0, 0.9, 85.0)]:
		_spawn_smashable(DUMPSTER, d_pos, Vector3(2.2, 2.2, 2.2), Vector3(2.6, 1.8, 1.6), 9.0, 120, "WRECKED!", 0.35)
	# Neat roadside & ramp-side crate clusters for Smash Bandits airtime hits.
	for cluster in [Vector3(-13.2, 0.7, 36.0), Vector3(13.2, 0.7, -48.0), Vector3(-2.6, 0.7, 41.5), Vector3(2.6, 0.7, 173.5), Vector3(-88.0, 0.7, -138.0), Vector3(92.0, 0.7, -138.0), Vector3(-165.0, 0.7, 138.5), Vector3(165.0, 0.7, 138.5)]:
		_spawn_smashable(BOX_A, cluster, Vector3(7.0, 7.0, 7.0), Vector3(1.4, 1.4, 1.4), 3.0, 50, "SMASH!", 0.18)
		_spawn_smashable(BOX_A, cluster + Vector3(1.6, 0.0, 0.3), Vector3(7.0, 7.0, 7.0), Vector3(1.4, 1.4, 1.4), 3.0, 50, "SMASH!", 0.18)


func _build_bounds() -> void:
	# Concrete Jersey perimeter walls with thin muted amber safety stripe.
	var walls := [
		[Vector3(0.0, 1.6, 326.0), Vector3(724.0, 3.2, 3.5)],
		[Vector3(-358.0, 1.6, 92.0), Vector3(3.5, 3.2, 476.0)],
		[Vector3(358.0, 1.6, 92.0), Vector3(3.5, 3.2, 476.0)],
	]
	for w in walls:
		_add_static_box(_bounds_node, w[0], w[1], _mat_concrete)
		var sz: Vector3 = w[1]
		var wp: Vector3 = w[0]
		_add_visual_box(_bounds_node, Vector3(wp.x, wp.y + sz.y * 0.5 + 0.1, wp.z), Vector3(sz.x, 0.22, sz.z + 0.15), _mat_yellow, false)

	# Distant outer city skyline silhouettes (1 batched draw call, zero shadows) so horizon never feels empty.
	var srng := RandomNumberGenerator.new()
	srng.seed = 9182
	for x in range(-360, 380, 44):
		var h := srng.randf_range(26.0, 68.0)
		var w := srng.randf_range(24.0, 38.0)
		_skyline_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(w, h, 26.0)), Vector3(float(x), h * 0.5, 368.0 + srng.randf_range(0.0, 28.0))))
	for z in range(-120, 340, 44):
		var h1 := srng.randf_range(24.0, 62.0)
		var d1 := srng.randf_range(24.0, 38.0)
		_skyline_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(26.0, h1, d1)), Vector3(-396.0 - srng.randf_range(0.0, 24.0), h1 * 0.5, float(z))))
		var h2 := srng.randf_range(24.0, 62.0)
		var d2 := srng.randf_range(24.0, 38.0)
		_skyline_xforms.append(Transform3D(Basis.IDENTITY.scaled_local(Vector3(26.0, h2, d2)), Vector3(396.0 + srng.randf_range(0.0, 24.0), h2 * 0.5, float(z))))


func _build_noise_hills() -> void:
	# Built-in FastNoiseLite rolling coastal/valley hills outside city bounds (zero physics cost).
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.seed = 7731
	noise.frequency = 0.014
	noise.fractal_octaves = 3
	var bands := [
		Rect2(-480.0, -140.0, 116.0, 560.0),
		Rect2(364.0, -140.0, 116.0, 560.0),
		Rect2(-364.0, 332.0, 728.0, 116.0),
	]
	for b: Rect2 in bands:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var cols := maxi(int(b.size.x / 24.0), 3)
		var rows := maxi(int(b.size.y / 24.0), 3)
		var dx := b.size.x / float(cols)
		var dz := b.size.y / float(rows)
		for rz in rows:
			for cx in cols:
				var x0 := b.position.x + cx * dx
				var x1 := x0 + dx
				var z0 := b.position.y + rz * dz
				var z1 := z0 + dz
				var p00 := Vector3(x0, _hill_h(noise, x0, z0), z0)
				var p10 := Vector3(x1, _hill_h(noise, x1, z0), z0)
				var p01 := Vector3(x0, _hill_h(noise, x0, z1), z1)
				var p11 := Vector3(x1, _hill_h(noise, x1, z1), z1)
				st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p11)
				st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p01)
		st.generate_normals()
		var mi := MeshInstance3D.new()
		mi.name = "FastNoiseHills"
		mi.mesh = st.commit()
		mi.material_override = _mat_grass
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_blocks_node.add_child(mi)


func _hill_h(noise: FastNoiseLite, x: float, z: float) -> float:
	# Blend smoothly down near city walls so hills never clip roads or seawalls.
	var edge_x := maxf(absf(x) - 364.0, 0.0)
	var edge_z := maxf(z - 332.0, 0.0)
	var ramp := clampf(maxf(edge_x, edge_z) / 36.0, 0.0, 1.0)
	return (noise.get_noise_2d(x, z) * 0.5 + 0.5) * 26.0 * ramp - 0.4


func _build_recast_navmesh() -> void:
	# Built-in Recast NavigationRegion3D baked asynchronously from static road + block colliders.
	_roads_node.add_to_group("nav_source")
	_blocks_node.add_to_group("nav_source")
	var nav_region := NavigationRegion3D.new()
	nav_region.name = "RecastNavRegion"
	var nav_mesh := NavigationMesh.new()
	nav_mesh.agent_radius = 1.6
	nav_mesh.agent_height = 2.0
	nav_mesh.agent_max_slope = 30.0
	nav_mesh.cell_size = 1.25
	nav_mesh.cell_height = 0.5
	nav_mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nav_mesh.geometry_source_geometry_mode = NavigationMesh.SOURCE_GEOMETRY_GROUPS_EXPLICIT
	nav_mesh.geometry_source_group_name = &"nav_source"
	nav_region.navigation_mesh = nav_mesh
	add_child(nav_region)
	nav_region.bake_navigation_mesh(true)


func _flush_multimeshes() -> void:
	var box_mesh := BoxMesh.new()
	box_mesh.size = Vector3.ONE

	_emit_mm(_blocks_node, box_mesh, _mat_downtown, _dt_xforms, _dt_colors, 0.0, true)
	_emit_mm(_blocks_node, box_mesh, _mat_colony, _col_xforms, _col_colors, 0.0, true)
	_emit_mm(_blocks_node, box_mesh, _mat_concrete, _roof_xforms, [], 0.0, true)
	_emit_mm(_blocks_node, box_mesh, _mat_downtown, _skyline_xforms, [], 0.0, false)
	_emit_mm(_roads_node, box_mesh, _mat_yellow, _dash_xforms, [], 0.0, false)
	_emit_mm(_roads_node, box_mesh, _mat_white, _cross_xforms, [], 180.0, false)
	_emit_mm(_roads_node, box_mesh, _mat_road, _ramp_chevs, [], 190.0, false)

	var lamp_m := _extract_mesh(STREETLIGHT)
	if lamp_m:
		_emit_mm(_props_node, lamp_m, null, _lamp_xforms, [], 180.0, true)
	var tl_m := _extract_mesh(TRAFFIC_LIGHT)
	if tl_m:
		_emit_mm(_props_node, tl_m, null, _tl_xforms, [], 160.0, true)
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.5
	cyl.bottom_radius = 0.55
	cyl.height = 1.0
	cyl.radial_segments = 8
	_emit_mm(_props_node, cyl, _mat_concrete, _bollard_xforms, [], 130.0, false)
	_emit_mm(_blocks_node, box_mesh, _mat_concrete, _curb_xforms, [], 190.0, false)

	# Batched semi-realistic low-poly trees (textured foliage + grounded trunk shadows).
	var trunk_m := CylinderMesh.new()
	trunk_m.top_radius = 0.42
	trunk_m.bottom_radius = 0.55
	trunk_m.height = 1.0
	trunk_m.radial_segments = 6
	var trunk_mat := StandardMaterial3D.new()
	trunk_mat.albedo_color = Color(0.28, 0.21, 0.15)
	trunk_mat.roughness = 0.94
	_emit_mm(_props_node, trunk_m, trunk_mat, _tree_trunk_xforms, [], 190.0, true)

	var canopy_m := SphereMesh.new()
	canopy_m.radius = 1.0
	canopy_m.height = 1.9
	canopy_m.radial_segments = 8
	canopy_m.rings = 5
	var canopy_mat := StandardMaterial3D.new()
	canopy_mat.vertex_color_use_as_albedo = true
	canopy_mat.albedo_color = Color.WHITE
	var leaf_tex := _load_tex(TEX_GRASS)
	if leaf_tex:
		canopy_mat.albedo_texture = leaf_tex
		canopy_mat.uv1_scale = Vector3(2.2, 2.2, 2.2)
	canopy_mat.roughness = 0.94
	_emit_mm(_props_node, canopy_m, canopy_mat, _tree_canopy_xforms, _tree_canopy_colors, 210.0, true)

	# Batched coastal palm trees (2 draw calls total, culled at 190m).
	if not _palm_trunk_xforms.is_empty():
		var p_trunk_m := CylinderMesh.new()
		p_trunk_m.top_radius = 0.22
		p_trunk_m.bottom_radius = 0.38
		p_trunk_m.height = 1.0
		p_trunk_m.radial_segments = 6
		_emit_mm(_props_node, p_trunk_m, trunk_mat, _palm_trunk_xforms, [], 190.0, true)
		var frond_m := BoxMesh.new()
		frond_m.size = Vector3.ONE
		var frond_mat := StandardMaterial3D.new()
		frond_mat.albedo_color = Color(0.18, 0.36, 0.14)
		frond_mat.roughness = 0.85
		_emit_mm(_props_node, frond_m, frond_mat, _palm_frond_xforms, [], 190.0, true)


func _queue_palm(rng: RandomNumberGenerator, x: float, z: float) -> void:
	var h := rng.randf_range(7.2, 9.4)
	var lean := rng.randf_range(-0.10, 0.10)
	var t_bas := Basis.from_euler(Vector3(lean, rng.randf_range(0.0, TAU), lean * 0.5)).scaled_local(Vector3(0.65, h, 0.65))
	_palm_trunk_xforms.append(Transform3D(t_bas, Vector3(x, h * 0.5, z)))
	var top := Vector3(x + sin(lean) * h * 0.4, h, z)
	for i in 7:
		var yaw := (float(i) / 7.0) * TAU + rng.randf_range(-0.16, 0.16)
		var droop := rng.randf_range(0.22, 0.48)
		var f_bas := Basis.from_euler(Vector3(droop, yaw, 0.0)).scaled_local(Vector3(0.85, 0.14, 3.8))
		_palm_frond_xforms.append(Transform3D(f_bas, top + f_bas.z * 0.44))


func _emit_mm(parent: Node, mesh: Mesh, mat: Material, xforms: Array[Transform3D], colors: Array[Color], cull_dist: float, cast_shadow: bool = true) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = not colors.is_empty()
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])
		if not colors.is_empty():
			mm.set_instance_color(i, colors[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	if mat:
		mmi.material_override = mat
	if cull_dist > 0.0:
		mmi.visibility_range_end = cull_dist
	if not cast_shadow:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)


func _spawn_police() -> void:
	for p_pos in [
		Vector3(0.0, 0.7, -82.0),
		Vector3(-120.0, 0.7, 0.0),
		Vector3(120.0, 0.7, -130.0),
	]:
		_spawn_single_cop(p_pos)


func _spawn_single_cop(p_pos: Vector3) -> void:
	var rb := RigidBody3D.new()
	rb.set_script(POLICE_SCRIPT)
	rb.mass = 120.0
	rb.position = p_pos
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2.0, 1.4, 4.7)
	col.shape = box
	rb.add_child(col)
	var visual := Node3D.new()
	rb.add_child(visual)
	var mesh := POLICE_MODEL.instantiate() as Node3D
	visual.add_child(mesh)
	_normalize_npc_mesh(mesh, visual, 4.75, -0.70, true)
	# Lightweight 12-tri shadow proxy for Shelby GT500 Patrol (zero high-poly shadow cost!).
	var sp := MeshInstance3D.new()
	var sbm := BoxMesh.new()
	sbm.size = Vector3(1.65, 0.9, 4.0)
	sp.mesh = sbm
	sp.position = Vector3(0.0, -0.1, 0.0)
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	rb.add_child(sp)
	_police_node.add_child(rb)


func _normalize_npc_mesh(inst: Node3D, parent_ref: Node3D, target_len: float, ground_y: float, is_cop: bool) -> Vector3:
	var bb := _merged_local_aabb(inst, parent_ref)
	if bb.size.length_squared() < 0.0001:
		return Vector3(2.0, 1.4, 4.6)
	if bb.size.x > bb.size.z * 1.15:
		inst.rotation.y += PI * 0.5
		bb = _merged_local_aabb(inst, parent_ref)
	var sc := target_len / maxf(maxf(bb.size.x, bb.size.z), 0.001)
	inst.scale *= sc
	bb = _merged_local_aabb(inst, parent_ref)
	var c := bb.get_center()
	inst.position += Vector3(-c.x, ground_y - bb.position.y, -c.z)
	var stack: Array[Node] = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D:
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if not is_cop:
				n.visibility_range_end = 190.0
		for ch in n.get_children():
			stack.append(ch)
	return bb.size


func _merged_local_aabb(root: Node3D, ref_parent: Node3D) -> AABB:
	# Works safely BEFORE adding to SceneTree using pure local Transform3D accumulation!
	var merged := AABB()
	var first := true
	var stack: Array = [[root, root.transform]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var n: Node = pair[0]
		var xf: Transform3D = pair[1]
		if n is MeshInstance3D and n.mesh:
			var t_bb: AABB = xf * n.mesh.get_aabb()
			if first:
				merged = t_bb
				first = false
			else:
				merged = merged.merge(t_bb)
		for ch in n.get_children():
			if ch is Node3D:
				stack.append([ch, xf * (ch as Node3D).transform])
	var _unused := ref_parent
	return merged


func _spawn_traffic_fleet() -> void:
	if not TRAFFIC_PACK:
		return
	var pack := TRAFFIC_PACK.instantiate() as Node3D
	var root_node := pack.get_node_or_null("Sketchfab_model/64bfdfe1705e4300a5c1d5b94a0df206.fbx/RootNode")
	if not root_node:
		# Fallback recursive search for RootNode.
		root_node = pack.find_child("RootNode", true, false)
	if not root_node:
		pack.free()
		return

	# Separate vehicle body nodes and wheel Graphic* nodes inside RootNode.
	var body_targets := {
		"BodyAmbulance": 5.8,
		"BodyCityBus": 8.4,
		"BodyCubara": 4.5,
		"BodyGarbageTruck": 7.0,
		"BodyLiga": 4.5,
		"BodyPost_Van_Low": 5.2,
		"BodyRdServTruck": 5.3,
		"SedanBody": 4.5,
		"Terra": 4.7,
	}
	var bodies: Dictionary = {}
	var wheels: Array[Node3D] = []
	for ch in root_node.get_children():
		if not (ch is Node3D):
			continue
		if body_targets.has(ch.name):
			bodies[ch.name] = ch
		elif ch.name.begins_with("Graphic"):
			wheels.append(ch)

	# Pair every wheel node with its nearest vehicle body in XZ.
	var wheel_groups: Dictionary = {}
	for bname in bodies.keys():
		wheel_groups[bname] = []
	for wn in wheels:
		var best_b := ""
		var best_d := INF
		var wp := Vector2(wn.position.x, wn.position.z)
		for bname in bodies.keys():
			var bn: Node3D = bodies[bname]
			var d := wp.distance_squared_to(Vector2(bn.position.x, bn.position.z))
			if d < best_d:
				best_d = d
				best_b = bname
		if best_b != "":
			wheel_groups[best_b].append(wn)

	# Curated living traffic lanes across main avenues (right-hand side, zero ramp collisions!).
	var lanes := [
		["SedanBody", Vector3(6.5, 0.8, -115.0), Vector3(6.5, 0.8, 120.0), 0.25, 11.5],
		["Terra", Vector3(-6.5, 0.8, 120.0), Vector3(-6.5, 0.8, -115.0), 0.45, 10.5],
		["BodyPost_Van_Low", Vector3(-280.0, 0.8, 6.0), Vector3(280.0, 0.8, 6.0), 0.35, 10.0],
		["BodyCubara", Vector3(280.0, 0.8, -6.0), Vector3(-280.0, 0.8, -6.0), 0.62, 12.5],
		["BodyAmbulance", Vector3(-300.0, 0.8, -135.0), Vector3(300.0, 0.8, -135.0), 0.30, 13.0],
		["BodyRdServTruck", Vector3(300.0, 0.8, -126.0), Vector3(-300.0, 0.8, -126.0), 0.72, 9.5],
		["BodyLiga", Vector3(-124.0, 0.8, -110.0), Vector3(-124.0, 0.8, 220.0), 0.40, 11.0],
		["BodyCityBus", Vector3(116.0, 0.8, 220.0), Vector3(116.0, 0.8, -110.0), 0.55, 8.5],
		["BodyGarbageTruck", Vector3(-290.0, 0.8, 134.0), Vector3(290.0, 0.8, 134.0), 0.48, 8.0],
		["SedanBody", Vector3(290.0, 0.8, 254.0), Vector3(-290.0, 0.8, 254.0), 0.38, 12.0],
	]

	for spec in lanes:
		var bname: String = spec[0]
		if not bodies.has(bname):
			continue
		var target_len: float = body_targets[bname]
		var rig := Node3D.new()
		var b_copy := (bodies[bname] as Node3D).duplicate() as Node3D
		rig.add_child(b_copy)
		var origin_pos: Vector3 = (bodies[bname] as Node3D).position
		b_copy.position = Vector3.ZERO
		for wn: Node3D in wheel_groups[bname]:
			var wc := wn.duplicate() as Node3D
			wc.position = wn.position - origin_pos
			rig.add_child(wc)

		var rb := RigidBody3D.new()
		rb.set_script(TRAFFIC_SCRIPT)
		rb.mass = 160.0 if target_len < 6.0 else 320.0
		var visual := Node3D.new()
		rb.add_child(visual)
		visual.add_child(rig)
		var bb_sz := _normalize_npc_mesh(rig, visual, target_len, -0.75, false)
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(clampf(bb_sz.x, 1.8, 2.7), clampf(bb_sz.y, 1.2, 2.8), clampf(bb_sz.z, 3.8, 8.8))
		col.shape = box
		col.position = Vector3(0.0, box.size.y * 0.5 - 0.75, 0.0)
		rb.add_child(col)
		_props_node.add_child(rb)
		rb.setup_lane(spec[1], spec[2], spec[3], spec[4])

	pack.free()


func _spawn_ramp(pos: Vector3, yaw: float, width: float, length: float, angle_deg: float) -> void:
	var theta := deg_to_rad(angle_deg)
	var thickness := 1.0
	var center_y := (length * 0.5) * sin(theta) - (thickness * 0.5) * cos(theta)
	var body := StaticBody3D.new()
	body.position = Vector3(pos.x, center_y, pos.z)
	body.rotation = Vector3(-theta, yaw, 0.0)
	_add_visual_box(body, Vector3.ZERO, Vector3(width, thickness, length), _mat_yellow)
	# Slim concrete curbs with dark guide bars across the yellow stunt ramp deck.
	var side_x := width * 0.5 - 0.22
	_add_visual_box(body, Vector3(-side_x, thickness * 0.5 + 0.14, 0.0), Vector3(0.45, 0.28, length), _mat_concrete, false)
	_add_visual_box(body, Vector3(side_x, thickness * 0.5 + 0.14, 0.0), Vector3(0.45, 0.28, length), _mat_concrete, false)
	var base_b := Basis.from_euler(Vector3(-theta, yaw, 0.0))
	for zi in [-length * 0.28, 0.0, length * 0.28]:
		var local_p := Vector3(0.0, thickness * 0.5 + 0.02, zi)
		var bar_p := body.position + base_b * local_p
		_ramp_chevs.append(Transform3D(base_b.scaled_local(Vector3(width * 0.58, 0.03, 0.7)), bar_p))
	_add_collider(body, Vector3.ZERO, Vector3(width, thickness, length))
	_roads_node.add_child(body)


func _add_static_box(parent: Node, pos: Vector3, size: Vector3, mat: Material, cast_shadow: bool = true) -> void:
	var sb := StaticBody3D.new()
	sb.position = pos
	_add_visual_box(sb, Vector3.ZERO, size, mat, cast_shadow)
	_add_collider(sb, Vector3.ZERO, size)
	parent.add_child(sb)


func _add_visual_box(parent: Node, pos: Vector3, size: Vector3, mat: Material, cast_shadow: bool = true) -> void:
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
	_add_collider(sb, Vector3.ZERO, size)
	parent.add_child(sb)


func _add_collider(parent: Node, pos: Vector3, size: Vector3) -> void:
	var col := CollisionShape3D.new()
	col.position = pos
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	parent.add_child(col)


func _spawn_smashable(scene: PackedScene, pos: Vector3, scl: Vector3, col_size: Vector3, mass_val: float, pts: int, lbl: String, shake: float) -> void:
	var rb := RigidBody3D.new()
	rb.set_script(SMASH_SCRIPT)
	rb.set("points", pts)
	rb.set("label_text", lbl)
	rb.set("shake_amount", shake)
	rb.mass = mass_val
	rb.position = pos
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = col_size
	col.shape = box
	rb.add_child(col)
	var mesh := scene.instantiate()
	mesh.scale = scl
	mesh.position = Vector3(0.0, -col_size.y * 0.5, 0.0)
	for ch in mesh.get_children():
		if ch is GeometryInstance3D:
			ch.visibility_range_end = 150.0
	rb.add_child(mesh)
	_props_node.add_child(rb)


func _extract_mesh(scene: PackedScene) -> Mesh:
	var inst := scene.instantiate()
	var found: Mesh = _find_mesh(inst)
	inst.free()
	return found


func _find_mesh(node: Node) -> Mesh:
	if node is MeshInstance3D and node.mesh:
		return node.mesh
	for ch in node.get_children():
		var m := _find_mesh(ch)
		if m:
			return m
	return null


func _build_drift_zones() -> void:
	# Define drift zones on wide roads and open areas for Drift Mode
	# Each zone: center, radius, target progress, name
	var zones := [
		# Downtown main N-S avenue (wide, long)
		{"center_x": 0.0, "center_z": 0.0, "radius": 30.0, "target": 800.0, "name": "DOWNTOWN AVENUE"},
		# Downtown E-W boulevard
		{"center_x": -10.0, "center_z": 140.0, "radius": 28.0, "target": 600.0, "name": "SOUTH BOULEVARD"},
		# Waterfront Boulevard (long, scenic)
		{"center_x": 0.0, "center_z": -140.0, "radius": 35.0, "target": 1000.0, "name": "WATERFRONT BLVD"},
		# Bridge (narrow but high-speed)
		{"center_x": 0.0, "center_z": -247.0, "radius": 15.0, "target": 400.0, "name": "COASTAL BRIDGE"},
		# Bridge island turnaround
		{"center_x": 0.0, "center_z": -372.0, "radius": 25.0, "target": 500.0, "name": "BRIDGE PLAZA"},
		# West Colony inner street loop
		{"center_x": -285.0, "center_z": -40.0, "radius": 22.0, "target": 450.0, "name": "WEST COLONY LOOP"},
		# East Colony inner street loop
		{"center_x": 275.0, "center_z": 50.0, "radius": 22.0, "target": 450.0, "name": "EAST COLONY LOOP"},
		# Industrial dock wide area
		{"center_x": 275.0, "center_z": -75.0, "radius": 28.0, "target": 550.0, "name": "DOCK YARD"},
		# South loop cross-road
		{"center_x": 0.0, "center_z": 255.0, "radius": 30.0, "target": 700.0, "name": "SOUTH LOOP"},
	]
	for z in zones:
		z["completed"] = false
		z["progress"] = 0.0
		z["best_score"] = 0
	zones.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["target"] < b["target"])
	_drift_zones.assign(zones)


func get_drift_zones() -> Array[Dictionary]:
	return _drift_zones


var _drift_zones: Array[Dictionary] = []
