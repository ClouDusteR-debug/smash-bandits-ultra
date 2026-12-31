extends Node3D

# Modular Dusk NYC City Builder (408m x 408m 17x17 GridMap, cell_size=24m):
# 1. Builds/caches MeshLibrary (Straight, Curve, T-Junction, 4-Way, Sidewalk Block)
# 2. Fills inner city blocks with Sculta .glb buildings + 2 shared emissive window shaders
# 3. Scatters MultiMeshInstance3D streetlamps/signals/rails (visibility_range_end=130m)
# 4. Places Times Square emissive billboards + smashable hydrants + Shelby Patrol AI.
const SHADER_WINDOWS := preload("res://shaders/nyc_emissive_windows.gdshader")
const SHADER_BILLBOARD := preload("res://shaders/nyc_billboard.gdshader")
const SMASH_SCRIPT := preload("res://scripts/SmashProp.gd")
const POLICE_SCRIPT := preload("res://scripts/PoliceCar.gd")
const HEAT_MANAGER_SCRIPT := preload("res://scripts/PoliceHeatManager.gd")
const POLICE_MODEL := preload("res://assets/npc/shelby_patrol/scene.gltf")

const BLDG_ARTDECO := preload("res://assets/nyc_sculta/bldg_artdeco_tower.glb")
const BLDG_GLASS := preload("res://assets/nyc_sculta/bldg_glass_modern.glb")
const BLDG_SOHO := preload("res://assets/nyc_sculta/bldg_brick_soho.glb")
const BLDG_PREWAR := preload("res://assets/nyc_sculta/bldg_prewar_midrise.glb")
const PROP_LAMP := preload("res://assets/nyc_sculta/prop_streetlamp.glb")
const PROP_SIGNAL := preload("res://assets/nyc_sculta/prop_traffic_signal.glb")
const PROP_WATER_TANK := preload("res://assets/nyc_sculta/prop_water_tower.glb")
const PROP_AC := preload("res://assets/nyc_sculta/prop_rooftop_ac.glb")
const PROP_HYDRANT := preload("res://assets/nyc_sculta/prop_fire_hydrant.glb")
const PROP_SUBWAY := preload("res://assets/nyc_sculta/prop_subway_rail.glb")

const MESH_LIB_PATH := "res://assets/materials/nyc/nyc_road_library.tres"
const GRID_N: int = 17
const CELL: float = 24.0
const HALF_GRID: int = 8 # Indices -8..+8 -> [-204..+204]

# Shared by Minimap.gd and PoliceHeatManager.gd
var map_water: Array[Rect2] = []
var map_parks: Array[Rect2] = []
var map_roads: Array[Rect2] = []
var map_blocks: Array[Rect2] = []
var heat_manager: Node

var _mats: Dictionary = {}
var _mat_win_tower: ShaderMaterial
var _mat_win_brick: ShaderMaterial
var _mat_billboard: ShaderMaterial
var _mat_lane_white: StandardMaterial3D
var _grid_map: GridMap
var _blocks_node: Node3D
var _props_node: Node3D
var _police_node: Node3D


func _ready() -> void:
	_init_shared_materials()
	_blocks_node = _ensure_node("CityBuildings")
	_props_node = _ensure_node("Props_MultiMesh")
	_police_node = _ensure_node("PoliceCars")

	_build_grid_roads()
	_populate_blocks_and_billboards()
	_scatter_street_props()
	_spawn_police_and_heat()


func _ensure_node(n: String) -> Node3D:
	var node := get_node_or_null(n) as Node3D
	if not node:
		node = Node3D.new()
		node.name = n
		add_child(node)
	return node


func _init_shared_materials() -> void:
	for k in ["nyc_asphalt", "nyc_sidewalk", "nyc_yellow", "nyc_metal_dark", "nyc_red", "nyc_brick", "nyc_limestone", "nyc_stone"]:
		var p := "res://assets/materials/nyc/%s.tres" % k
		if ResourceLoader.exists(p):
			_mats[k] = load(p)

	_mat_lane_white = StandardMaterial3D.new()
	_mat_lane_white.albedo_color = Color(0.84, 0.82, 0.78)
	_mat_lane_white.roughness = 0.88

	_mat_win_tower = ShaderMaterial.new()
	_mat_win_tower.shader = SHADER_WINDOWS
	_mat_win_tower.set_shader_parameter("wall_base_color", Color(0.14, 0.16, 0.22))
	_mat_win_tower.set_shader_parameter("lit_density", 0.58)
	_mat_win_tower.set_shader_parameter("emission_strength", 1.75)

	_mat_win_brick = ShaderMaterial.new()
	_mat_win_brick.shader = SHADER_WINDOWS
	_mat_win_brick.set_shader_parameter("wall_base_color", Color(0.24, 0.13, 0.11))
	_mat_win_brick.set_shader_parameter("bay_width", 2.4)
	_mat_win_brick.set_shader_parameter("floor_height", 3.2)
	_mat_win_brick.set_shader_parameter("lit_density", 0.48)
	_mat_win_brick.set_shader_parameter("emission_strength", 1.45)

	_mat_billboard = ShaderMaterial.new()
	_mat_billboard.shader = SHADER_BILLBOARD


func _build_grid_roads() -> void:
	var lib := _build_or_load_mesh_library()
	_grid_map = get_node_or_null("RoadGridMap") as GridMap
	if not _grid_map:
		_grid_map = GridMap.new()
		_grid_map.name = "RoadGridMap"
		add_child(_grid_map)
	_grid_map.mesh_library = lib
	_grid_map.cell_size = Vector3(CELL, 4.0, CELL)
	_grid_map.cell_center_y = false
	_grid_map.clear()

	# Flat snag-free road collider covering the entire 408m x 408m Manhattan grid at Y=0.
	var ground_sb := StaticBody3D.new()
	ground_sb.name = "FlatRoadCollider"
	ground_sb.position = Vector3(0.0, -0.5, 0.0)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(GRID_N * CELL, 1.0, GRID_N * CELL)
	col.shape = box
	ground_sb.add_child(col)
	add_child(ground_sb)

	# Perimeter Jersey walls so neither player nor police can fall off the grid.
	var half_w := GRID_N * CELL * 0.5
	for w in [
		[Vector3(0, 1.5, -half_w - 1.5), Vector3(half_w * 2.0 + 4.0, 3.0, 3.0)],
		[Vector3(0, 1.5, half_w + 1.5), Vector3(half_w * 2.0 + 4.0, 3.0, 3.0)],
		[Vector3(-half_w - 1.5, 1.5, 0), Vector3(3.0, 3.0, half_w * 2.0 + 4.0)],
		[Vector3(half_w + 1.5, 1.5, 0), Vector3(3.0, 3.0, half_w * 2.0 + 4.0)],
	]:
		_add_static_box(self, w[0], w[1], _mats.get("nyc_stone"))

	# GridMap road avenues at gx/gz in {-8, -4, 0, 4, 8} (spaced every 96m!).
	var road_idx := [-8, -4, 0, 4, 8]
	var rot_90 := _grid_map.get_orthogonal_index_from_basis(Basis(Vector3.UP, PI * 0.5))
	var rot_180 := _grid_map.get_orthogonal_index_from_basis(Basis(Vector3.UP, PI))
	var rot_270 := _grid_map.get_orthogonal_index_from_basis(Basis(Vector3.UP, -PI * 0.5))

	for gx in range(-HALF_GRID, HALF_GRID + 1):
		for gz in range(-HALF_GRID, HALF_GRID + 1):
			var is_ns := road_idx.has(gx)
			var is_ew := road_idx.has(gz)
			if is_ns and is_ew:
				var at_edge_x := absf(gx) == HALF_GRID
				var at_edge_z := absf(gz) == HALF_GRID
				if at_edge_x and at_edge_z:
					# Corner curve (Item 1)
					var ori := 0
					if gx == -HALF_GRID and gz == -HALF_GRID: ori = 0
					elif gx == HALF_GRID and gz == -HALF_GRID: ori = rot_270
					elif gx == HALF_GRID and gz == HALF_GRID: ori = rot_180
					else: ori = rot_90
					_grid_map.set_cell_item(Vector3i(gx, 0, gz), 1, ori)
				elif at_edge_x or at_edge_z:
					# T-Junction (Item 2, default stems open -X, +X, +Z)
					var ori := 0
					if gz == -HALF_GRID: ori = 0
					elif gz == HALF_GRID: ori = rot_180
					elif gx == -HALF_GRID: ori = rot_90
					else: ori = rot_270
					_grid_map.set_cell_item(Vector3i(gx, 0, gz), 2, ori)
				else:
					_grid_map.set_cell_item(Vector3i(gx, 0, gz), 3, 0) # 4-Way Intersection
			elif is_ns:
				_grid_map.set_cell_item(Vector3i(gx, 0, gz), 0, 0) # Straight N-S
			elif is_ew:
				_grid_map.set_cell_item(Vector3i(gx, 0, gz), 0, rot_90) # Straight E-W
			else:
				_grid_map.set_cell_item(Vector3i(gx, 0, gz), 4, 0) # Sidewalk block

	# Register road rects for Minimap.gd & PoliceHeatManager.gd
	for r_i: int in road_idx:
		var c: float = float(r_i) * CELL
		map_roads.append(Rect2(c - 9.0, -half_w, 18.0, half_w * 2.0))
		map_roads.append(Rect2(-half_w, c - 9.0, half_w * 2.0, 18.0))


func _build_or_load_mesh_library() -> MeshLibrary:
	var lib := MeshLibrary.new()
	var mat_asph: Material = _mats.get("nyc_asphalt")
	var mat_sw: Material = _mats.get("nyc_sidewalk")
	var mat_yel: Material = _mats.get("nyc_yellow")

	# 0: Straight (Z-axis road, 18m asphalt + 3m sidewalks)
	var m0 := _make_tile_mesh([
		[Vector3(0, 0.01, 0), Vector3(18, 0.02, CELL), mat_asph],
		[Vector3(-10.5, 0.03, 0), Vector3(3, 0.06, CELL), mat_sw],
		[Vector3(10.5, 0.03, 0), Vector3(3, 0.06, CELL), mat_sw],
		[Vector3(-0.22, 0.025, 0), Vector3(0.22, 0.01, CELL), mat_yel],
		[Vector3(0.22, 0.025, 0), Vector3(0.22, 0.01, CELL), mat_yel],
		[Vector3(-4.5, 0.025, -6), Vector3(0.2, 0.01, 5.0), _mat_lane_white],
		[Vector3(-4.5, 0.025, 6), Vector3(0.2, 0.01, 5.0), _mat_lane_white],
		[Vector3(4.5, 0.025, -6), Vector3(0.2, 0.01, 5.0), _mat_lane_white],
		[Vector3(4.5, 0.025, 6), Vector3(0.2, 0.01, 5.0), _mat_lane_white],
	])
	lib.create_item(0); lib.set_item_name(0, "Straight"); lib.set_item_mesh(0, m0)

	# 1: Curve (opens +X and +Z)
	var m1 := _make_tile_mesh([
		[Vector3(0, 0.005, 0), Vector3(CELL, 0.01, CELL), mat_sw],
		[Vector3(1.5, 0.015, 1.5), Vector3(21, 0.02, 21), mat_asph],
		[Vector3(-9.0, 0.03, -9.0), Vector3(6, 0.06, 6), mat_sw],
	])
	lib.create_item(1); lib.set_item_name(1, "Curve"); lib.set_item_mesh(1, m1)

	# 2: T-Junction (opens -X, +X, +Z)
	var t_boxes: Array = [
		[Vector3(0, 0.005, 0), Vector3(CELL, 0.01, CELL), mat_sw],
		[Vector3(0, 0.015, 0), Vector3(CELL, 0.02, 18), mat_asph],
		[Vector3(0, 0.015, 3), Vector3(18, 0.02, 18), mat_asph],
	]
	for s in range(-6, 7, 3):
		t_boxes.append([Vector3(float(s), 0.028, 9.8), Vector3(1.2, 0.01, 3.2), _mat_lane_white])
	var m2 := _make_tile_mesh(t_boxes)
	lib.create_item(2); lib.set_item_name(2, "T-Junction"); lib.set_item_mesh(2, m2)

	# 3: 4-Way Intersection with zebra crosswalks
	var x_boxes: Array = [
		[Vector3(0, 0.005, 0), Vector3(CELL, 0.01, CELL), mat_sw],
		[Vector3(0, 0.015, 0), Vector3(CELL, 0.02, 18), mat_asph],
		[Vector3(0, 0.015, 0), Vector3(18, 0.02, CELL), mat_asph],
	]
	for s in range(-6, 7, 3):
		x_boxes.append([Vector3(float(s), 0.028, 9.8), Vector3(1.2, 0.01, 3.2), _mat_lane_white])
		x_boxes.append([Vector3(float(s), 0.028, -9.8), Vector3(1.2, 0.01, 3.2), _mat_lane_white])
		x_boxes.append([Vector3(9.8, 0.028, float(s)), Vector3(3.2, 0.01, 1.2), _mat_lane_white])
		x_boxes.append([Vector3(-9.8, 0.028, float(s)), Vector3(3.2, 0.01, 1.2), _mat_lane_white])
	var m3 := _make_tile_mesh(x_boxes)
	lib.create_item(3); lib.set_item_name(3, "4-Way"); lib.set_item_mesh(3, m3)

	# 4: Sidewalk Block
	var m4 := _make_tile_mesh([[Vector3(0, 0.025, 0), Vector3(CELL, 0.05, CELL), mat_sw]])
	lib.create_item(4); lib.set_item_name(4, "Sidewalk"); lib.set_item_mesh(4, m4)

	ResourceSaver.save(lib, MESH_LIB_PATH)
	return lib


func _make_tile_mesh(parts: Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	var mesh := ArrayMesh.new()
	# Group boxes by material to keep each tile minimal draw calls.
	var by_mat: Dictionary = {}
	for p in parts:
		var mat: Material = p[2]
		if not by_mat.has(mat):
			by_mat[mat] = []
		by_mat[mat].append(p)
	for mat: Material in by_mat.keys():
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for p in by_mat[mat]:
			var pos: Vector3 = p[0]
			var sz: Vector3 = p[1]
			var bm := BoxMesh.new()
			bm.size = sz
			var arr := bm.surface_get_arrays(0)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
			var idxs: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
			for idx in idxs:
				st.set_normal(norms[idx])
				st.add_vertex(verts[idx] + pos)
		var surf_idx := mesh.get_surface_count()
		st.commit(mesh)
		if mat:
			mesh.surface_set_material(surf_idx, mat)
	return mesh


func _populate_blocks_and_billboards() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var block_centers := [-144.0, -48.0, 48.0, 144.0]
	var tower_tints := [Vector3(0.86, 0.92, 1.0), Vector3(1.0, 0.92, 0.84), Vector3(0.82, 0.86, 0.94)]
	var brick_tints := [Vector3(1.0, 0.88, 0.82), Vector3(0.92, 0.84, 0.78), Vector3(0.86, 0.86, 0.90)]
	var bb_palettes := [
		[Color(1.0, 0.16, 0.62), Color(0.15, 0.92, 1.0)],
		[Color(0.15, 0.92, 1.0), Color(1.0, 0.82, 0.22)],
		[Color(1.0, 0.42, 0.12), Color(1.0, 0.16, 0.62)],
	]
	var bb_count := 0

	for bx_c: float in block_centers:
		for bz_c: float in block_centers:
			map_blocks.append(Rect2(bx_c - 34.0, bz_c - 34.0, 68.0, 68.0))
			var is_center := absf(bx_c) < 80.0 and absf(bz_c) < 80.0
			# 4 buildings per 72m x 72m block (leaving central alleys!).
			for ox: float in [-18.0, 18.0]:
				for oz: float in [-18.0, 18.0]:
					var wx := bx_c + ox + rng.randf_range(-1.5, 1.5)
					var wz := bz_c + oz + rng.randf_range(-1.5, 1.5)
					var packed: PackedScene
					var sz: Vector3
					var is_tower := false
					var roof_h := 0.0
					if is_center:
						if rng.randf() < 0.55:
							packed = BLDG_ARTDECO; sz = Vector3(22.6, 78.7, 23.9); is_tower = true
						else:
							packed = BLDG_GLASS; sz = Vector3(24.0, 84.95, 20.0); is_tower = true
					else:
						if rng.randf() < 0.5:
							packed = BLDG_SOHO; sz = Vector3(18.6, 22.3, 15.8); roof_h = 22.3
						else:
							packed = BLDG_PREWAR; sz = Vector3(20.2, 35.7, 18.2); roof_h = 35.7

					var inst := packed.instantiate() as Node3D
					var sc_y := rng.randf_range(0.86, 1.12)
					inst.position = Vector3(wx, 0.0, wz)
					inst.rotation.y = float(rng.randi_range(0, 3)) * (PI * 0.5)
					inst.scale = Vector3(1.0, sc_y, 1.0)
					var tint: Vector3 = tower_tints[rng.randi() % tower_tints.size()] if is_tower else brick_tints[rng.randi() % brick_tints.size()]
					_apply_dusk_window_mat(inst, _mat_win_tower if is_tower else _mat_win_brick, tint, rng.randf_range(0.0, 100.0))
					_blocks_node.add_child(inst)

					# Simple BoxShape3D collider (never heavy trimesh).
					_add_static_box(_blocks_node, Vector3(wx, sz.y * sc_y * 0.5, wz), Vector3(sz.x * 0.94, sz.y * sc_y, sz.z * 0.94), null)

					# Rooftop water tower / AC unit on mid-rises.
					if roof_h > 0.0:
						var prop_sc := PROP_WATER_TANK if rng.randf() < 0.5 else PROP_AC
						var rp := prop_sc.instantiate() as Node3D
						rp.position = Vector3(wx + rng.randf_range(-2, 2), roof_h * sc_y, wz + rng.randf_range(-2, 2))
						_blocks_node.add_child(rp)

					# Times Square-style emissive billboards on inner avenue corners.
					if is_center and bb_count < 8 and absf(wx) < 42.0:
						var pal: Array = bb_palettes[bb_count % bb_palettes.size()]
						_spawn_billboard(Vector3(wx - signf(wx) * 11.6, 12.5, wz), Vector3(10.0, 5.2, 0.25), (PI * 0.5) if wx > 0.0 else (-PI * 0.5), pal[0], pal[1], float(bb_count))
						bb_count += 1


func _apply_dusk_window_mat(node: Node, win_mat: ShaderMaterial, tint: Vector3, seed_val: float) -> void:
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh:
			for si in n.mesh.get_surface_count():
				var m: Material = n.mesh.surface_get_material(si)
				var mn := m.resource_name if m else ""
				if mn == "nyc_metal_dark" and _mats.has("nyc_metal_dark"):
					n.set_surface_override_material(si, _mats["nyc_metal_dark"])
				else:
					n.set_surface_override_material(si, win_mat)
			n.set_instance_shader_parameter("building_tint", tint)
			n.set_instance_shader_parameter("seed_offset", seed_val)
		for ch in n.get_children():
			stack.append(ch)


func _spawn_billboard(pos: Vector3, sz: Vector3, yaw: float, ca: Color, cb: Color, phase: float) -> void:
	var bm := BoxMesh.new()
	bm.size = sz
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = _mat_billboard
	mi.position = pos
	mi.rotation.y = yaw
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.set_instance_shader_parameter("color_a", ca)
	mi.set_instance_shader_parameter("color_b", cb)
	mi.set_instance_shader_parameter("seed_phase", phase)
	_blocks_node.add_child(mi)


func _scatter_street_props() -> void:
	var road_coords := [-192.0, -96.0, 0.0, 96.0, 192.0]
	var lamp_xf: Array[Transform3D] = []
	var sig_xf: Array[Transform3D] = []
	var sub_xf: Array[Transform3D] = []

	for rx: float in road_coords:
		for z in range(-180, 185, 32):
			if road_coords.has(float(int(round(float(z) / 24.0)) * 24)):
				continue
			lamp_xf.append(Transform3D(Basis.IDENTITY, Vector3(rx - 9.6, 0.0, float(z))))
			lamp_xf.append(Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(rx + 9.6, 0.0, float(z))))

	for ix: float in [-96.0, 0.0, 96.0]:
		for iz: float in [-96.0, 0.0, 96.0]:
			sig_xf.append(Transform3D(Basis.IDENTITY, Vector3(ix - 9.8, 0.0, iz - 9.8)))
			sig_xf.append(Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(ix + 9.8, 0.0, iz + 9.8)))

	sub_xf.append(Transform3D(Basis.IDENTITY, Vector3(-13.5, 0.0, 28.0)))
	sub_xf.append(Transform3D(Basis.from_euler(Vector3(0, PI, 0)), Vector3(13.5, 0.0, -32.0)))

	_emit_glb_mm(_props_node, PROP_LAMP, lamp_xf, 130.0)
	_emit_glb_mm(_props_node, PROP_SIGNAL, sig_xf, 130.0)
	_emit_glb_mm(_props_node, PROP_SUBWAY, sub_xf, 130.0)

	# Smashable fire hydrants along the main central avenue.
	for hz: float in [-42.0, -14.0, 18.0, 46.0, 74.0, -70.0]:
		for side: float in [-1.0, 1.0]:
			var rb := RigidBody3D.new()
			rb.set_script(SMASH_SCRIPT)
			rb.set("points", 75)
			rb.set("label_text", "HYDRANT!")
			rb.set("shake_amount", 0.16)
			rb.mass = 2.0
			rb.position = Vector3(side * 9.2, 0.45, hz)
			var col := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = Vector3(0.5, 0.9, 0.5)
			col.shape = box
			rb.add_child(col)
			var mesh := PROP_HYDRANT.instantiate() as Node3D
			mesh.position = Vector3(0.0, -0.45, 0.0)
			if _mats.has("nyc_red"):
				for ch in mesh.get_children():
					if ch is MeshInstance3D:
						ch.material_override = _mats["nyc_red"]
			rb.add_child(mesh)
			_props_node.add_child(rb)


func _emit_glb_mm(parent: Node, scene: PackedScene, xforms: Array[Transform3D], cull_dist: float) -> void:
	if xforms.is_empty():
		return
	var inst := scene.instantiate()
	var stack: Array[Node] = [inst]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = n.mesh
			mm.instance_count = xforms.size()
			for i in xforms.size():
				mm.set_instance_transform(i, xforms[i] * n.transform)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.visibility_range_end = cull_dist
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if n.mesh.get_surface_count() > 0:
				var sm: Material = n.mesh.surface_get_material(0)
				if sm and _mats.has(sm.resource_name):
					mmi.material_override = _mats[sm.resource_name]
			parent.add_child(mmi)
		for ch in n.get_children():
			stack.append(ch)
	inst.free()


func _spawn_police_and_heat() -> void:
	for p in [Vector3(0.0, 0.7, -84.0), Vector3(-96.0, 0.7, 0.0), Vector3(96.0, 0.7, -96.0)]:
		_spawn_single_cop(p)
	heat_manager = HEAT_MANAGER_SCRIPT.new()
	heat_manager.name = "PoliceHeatManager"
	add_child(heat_manager)
	heat_manager.call("setup", self, _police_node, _props_node, PROP_HYDRANT, PROP_HYDRANT, SMASH_SCRIPT, Callable(self, "_spawn_single_cop"))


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
	var mesh := POLICE_MODEL.instantiate() as Node3D
	mesh.scale *= 0.0125
	mesh.position = Vector3(0.0, -0.7, 0.0)
	for ch in mesh.get_children():
		if ch is MeshInstance3D:
			ch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rb.add_child(mesh)
	_police_node.add_child(rb)


func _add_static_box(parent: Node, pos: Vector3, size: Vector3, mat: Material) -> void:
	var sb := StaticBody3D.new()
	sb.position = pos
	if mat:
		var bm := BoxMesh.new()
		bm.size = size
		bm.material = mat
		var mi := MeshInstance3D.new()
		mi.mesh = bm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sb.add_child(mi)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	sb.add_child(col)
	parent.add_child(sb)
