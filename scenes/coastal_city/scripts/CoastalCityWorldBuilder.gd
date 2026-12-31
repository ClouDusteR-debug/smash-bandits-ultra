extends Node3D
class_name CoastalCityWorldBuilder

# Master World Builder for Coastal Drift Metropolis
# Assembles Sectors A through F, ocean background, lighting, and spawn points.

@export var spawn_drift: bool = true

# Respawn system
var _respawn_cooldown: float = 0.0

# Sector teleport data storage (used by debug hotkeys 1-6)
var _sector_teleport_positions: Array[Vector3] = []
var _drift_zones: Array[Dictionary] = []

# Node references (populated during _ready)
var _player: Node3D
var _hud: Node
var _roads_node: Node3D
var _blocks_node: Node3D
var _water_node: Node3D
var _props_node: Node3D
var _bounds_node: Node3D
var _police_node: Node3D

func _ready() -> void:
	# Initialize node references (same pattern as CityWorldBuilder.gd)
	_roads_node = _ensure_group("Roads")
	_blocks_node = _ensure_group("CityBlocks")
	_water_node = _ensure_group("Water")
	_props_node = _ensure_group("Props_MultiMesh")
	_bounds_node = _ensure_group("Bounds")
	_police_node = _ensure_group("PoliceCars")

	# Reference player and HUD (matches CityWorldBuilder.gd pattern)
	_player = get_node_or_null("PlayerCar") as Node3D
	_hud = get_node_or_null("GameHUD")

	set_process_input(true)
	set_process(true)
	_build_base_ground_and_roads()
	_build_coastal_drift_metropolis()
	print("Coastal Drift Metropolis Master World Initialized.")

func _process(delta: float) -> void:
	# Respawn system: if player falls below Y=-2.2, respawn at default spawn
	if _respawn_cooldown > 0.0:
		_respawn_cooldown -= delta
		return
	var check_node: Node3D = _player as Node3D if _player else null
	if check_node and check_node.global_position.y < -2.2:
		_respawn_cooldown = 1.5
		# Default spawn at Sector A Coastal Boulevard
		check_node.global_position = Vector3(125.0, 0.6, 650.0)
		check_node.global_rotation = Vector3.ZERO
		if check_node is RigidBody3D:
			check_node.linear_velocity = Vector3.ZERO
			check_node.angular_velocity = Vector3.ZERO
		if _hud and _hud.has_method("show_popup"):
			_hud.show_popup("RESPAWNED", Color(0.35, 0.85, 1.0))

func _ensure_group(node_name: String) -> Node3D:
	var n := get_node_or_null(node_name) as Node3D
	if not n:
		n = Node3D.new()
		n.name = node_name
		add_child(n)
	return n

func _build_base_ground_and_roads() -> void:
	# Base ground plane (thin visual at Y=0, thick collision from Y=-1.0 to Y=0)
	# Visual mesh at Y=0 with 0.004 thickness, collision shape from Y=-1.0 to Y=0
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_color = Color(0.50, 0.51, 0.54)
	ground_mat.roughness = 0.88

	var ground_body := StaticBody3D.new()
	ground_body.position = Vector3(0.0, -0.5, 0.0)
	# Visual mesh: top surface at Y=0
	var bm := BoxMesh.new()
	bm.size = Vector3(2600.0, 0.004, 2200.0)
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = ground_mat
	mi.position = Vector3(0.0, 0.5, 0.0)  # Offset so top of mesh is at Y=0
	ground_body.add_child(mi)

	# Collision: from Y=-1.0 to Y=0 (car at Y=0.6 has 0.6m contact)
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2600.0, 1.0, 2200.0)
	col.shape = box
	ground_body.add_child(col)
	_roads_node.add_child(ground_body)

func _setup_sector_teleport_data() -> void:
	# Sector teleport positions for debug hotkeys (1-6)
	# Y=0.6 puts car body at standard ground clearance (matches DriftMode.tscn spawn)
	_sector_teleport_positions = [
		Vector3(125.0, 0.6, 650.0),    # Sector A - Coastal
		Vector3(125.0, 0.6, -150.0),   # Sector B - Downtown
		Vector3(0.0, 0.6, 0.0),        # Sector C - Plaza
		Vector3(-800.0, 0.6, -450.0),  # Sector D - Touge
		Vector3(850.0, 0.6, 450.0),    # Sector E - Docks
		Vector3(0.0, 2.6, -750.0),     # Sector F - Highway (Y=2.0 + 0.6 for car)
	]

func _build_coastal_drift_metropolis() -> void:
	# Build all 6 sectors based on SECTOR_CONTRACTS.md
	_build_sector_a_coast()
	_build_sector_b_downtown()
	_build_sector_c_plaza()
	_build_sector_d_touge()
	_build_sector_e_docks()
	_build_sector_f_highway()
	_setup_sector_teleport_data()
	_build_drift_zones()

# Called from CoastalWorldBuilder (the main world node) to handle debug teleports
func teleport_to_sector(sector_idx: int) -> bool:
	# Try to find PlayerCar - the root node might have different names
	var player := get_node_or_null("PlayerCar") as RigidBody3D
	if not player:
		# Try common root node names
		var root := get_tree().current_scene
		if root:
			player = root.get_node_or_null("PlayerCar") as RigidBody3D
	if player and sector_idx >= 0 and sector_idx < _sector_teleport_positions.size():
		var target_pos := _sector_teleport_positions[sector_idx]
		player.global_position = target_pos
		player.linear_velocity = Vector3.ZERO
		player.angular_velocity = Vector3.ZERO
		var sector_name: String = "ABCDEF"[sector_idx]
		print("Teleported to Sector %s at %s" % [sector_name, target_pos])
		return true
	return false

# ============================================================================
# SECTOR A - Sunset Coastal (X: 0 to 1250, Z: 0 to 900)
# ============================================================================
func _build_sector_a_coast() -> void:
	# Coastal Boulevard - 4-lane 15.2m wide coastal road with seawall, piers, and ramps
	var road_center_x = 125.0  # Center of coastal road

	# Main coastal road (4 lanes = 15.2m wide)
	_add_road_segment(Vector3(road_center_x, 0.0, 650.0), Vector3(15.2, 0.04, 600.0), Vector3(2.0, 0.01, 0.0))

	# Coastal seawall along ocean edge (Z = 900)
	_add_static_box(_roads_node, Vector3(road_center_x, 0.65, 900.0), Vector3(625.0, 1.5, 2.0), load("res://assets/textures/city/sidewalk_concrete.png"))

	# Beach/ground edge fencing
	var yellow_mat := StandardMaterial3D.new()
	yellow_mat.albedo_color = Color(0.90, 0.68, 0.14)
	_add_visual_box(_roads_node, Vector3(road_center_x, 0.08, 898.0), Vector3(625.0, 0.16, 2.04), yellow_mat)

# ============================================================================
# SECTOR B - Downtown Grid (X: -200 to 450, Z: -500 to 100)
# ============================================================================
func _build_sector_b_downtown() -> void:
	# Downtown Grid - Wide avenues and grid system

	# N-S main avenue through downtown
	_add_road_segment(Vector3(125.0, 0.0, -200.0), Vector3(15.2, 0.04, 600.0), Vector3(2.0, 0.0, 0.0))

	# E-W cross avenue at downtown center
	_add_road_segment(Vector3(-25.0, 0.0, -50.0), Vector3(250.0, 0.04, 15.2), Vector3(0.0, 0.0, 2.0))

# ============================================================================
# SECTOR C - Central Civic Plaza (X: -300 to 300, Z: -300 to 300)
# ============================================================================
func _build_sector_c_plaza() -> void:
	# Central Civic Plaza - Roundabout with park

	# Outer ring road around plaza (rounded)
	_add_road_segment(Vector3(0.0, 0.0, 0.0), Vector3(100.0, 0.04, 100.0), Vector3(0.0, 0.0, 0.0))

# ============================================================================
# SECTOR D - Mountain Touge (X: -1250 to -300, Z: -900 to 0)
# ============================================================================
func _build_sector_d_touge() -> void:
	# Mountain Touge - Switchback mountain road

	# Serpentine switchbacks (simulated with segments)
	_add_road_segment(Vector3(-800.0, 0.0, -450.0), Vector3(11.4, 0.04, 150.0), Vector3(3.0, 0.0, 0.0))

# ============================================================================
# SECTOR E - Industrial Docks (X: 450 to 1250, Z: 0 to 900)
# ============================================================================
func _build_sector_e_docks() -> void:
	# Industrial Docks - Port area with warehouses

	# Dock roads and container lanes
	_add_road_segment(Vector3(850.0, 0.0, 450.0), Vector3(15.2, 0.04, 400.0), Vector3(2.0, 0.0, 0.0))

# ============================================================================
# SECTOR F - Highway & Warehouse (X: -600 to 600, Z: -900 to -500)
# ============================================================================
func _build_sector_f_highway() -> void:
	# Highway & Warehouse - Elevated highway and industrial zones

	# Elevated highway segment
	_add_road_segment(Vector3(0.0, 2.0, -700.0), Vector3(20.0, 0.04, 600.0), Vector3(0.0, 0.0, 2.0))

# ============================================================================
# HELPER FUNCTIONS
# ============================================================================
func _add_road_segment(pos: Vector3, size: Vector3, _direction: Vector3) -> void:
	# Create road material
	var mat := StandardMaterial3D.new()
	if ResourceLoader.exists("res://assets/textures/city/road_asphalt.png"):
		mat.albedo_texture = load("res://assets/textures/city/road_asphalt.png")
	else:
		mat.albedo_color = Color(0.15, 0.15, 0.15)
	mat.roughness = 0.75

	# Visual road surface
	_add_visual_box(_roads_node, pos, Vector3(size.x, 0.02, size.z), mat, false)

	# Collision for roads above ground level (Y > 0.5)
	if pos.y > 0.5:
		var road_body := StaticBody3D.new()
		road_body.position = pos
		var col := CollisionShape3D.new()
		col.position = Vector3.ZERO
		var box := BoxShape3D.new()
		box.size = Vector3(size.x, 0.04, size.z)
		col.shape = box
		road_body.add_child(col)
		_roads_node.add_child(road_body)

func _add_ground_collider(parent: Node, pos: Vector3, size: Vector3) -> void:
	# Adds CollisionShape3D directly to parent StaticBody3D (like original CityWorldBuilder._add_collider)
	var col := CollisionShape3D.new()
	col.position = pos
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	parent.add_child(col)

func _add_visual_box(parent: Node, pos: Vector3, size: Vector3, mat: Material = null, cast_shadow: bool = true) -> void:
	var bm := BoxMesh.new()
	bm.size = size
	if mat != null:
		bm.material = mat
	var mi := MeshInstance3D.new()
	mi.position = pos
	mi.mesh = bm
	if not cast_shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

func _add_static_box(parent: Node, pos: Vector3, size: Vector3, texture_or_mat = null, cast_shadow: bool = true) -> void:
	var sb := StaticBody3D.new()
	sb.position = pos
	var mat: Material
	if texture_or_mat is Texture2D:
		mat = StandardMaterial3D.new()
		mat.albedo_texture = texture_or_mat as Texture2D
	elif texture_or_mat is Material:
		mat = texture_or_mat as Material
	elif texture_or_mat is Color:
		mat = StandardMaterial3D.new()
		mat.albedo_color = texture_or_mat as Color
	_add_visual_box(sb, Vector3.ZERO, size, mat, cast_shadow)
	_add_ground_collider(sb, Vector3.ZERO, size)
	parent.add_child(sb)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1:
				teleport_to_sector(0)
			KEY_2:
				teleport_to_sector(1)
			KEY_3:
				teleport_to_sector(2)
			KEY_4:
				teleport_to_sector(3)
			KEY_5:
				teleport_to_sector(4)
			KEY_6:
				teleport_to_sector(5)

func get_drift_zones() -> Array[Dictionary]:
	return _drift_zones

func _build_drift_zones() -> void:
	# Define drift zones for Coastal Drift Metropolis
	# Based on main roads and drivable areas across all 6 sectors
	# Each zone: center_x, center_y, center_z, radius, target progress, name
	var zones := [
		# Sector A - Coastal Boulevard (wide 4-lane coastal road at Y=0)
		{"center_x": 125.0, "center_y": 0.05, "center_z": 650.0, "radius": 45.0, "target": 800.0, "name": "COASTAL BLVD"},
		# Sector B - Downtown Grid (N-S avenue at Y=0)
		{"center_x": 125.0, "center_y": 0.05, "center_z": -200.0, "radius": 35.0, "target": 600.0, "name": "DOWNTOWN AVE"},
		# Sector B - Downtown Cross (E-W avenue at Y=0)
		{"center_x": -25.0, "center_y": 0.05, "center_z": -50.0, "radius": 30.0, "target": 500.0, "name": "CROSS STREET"},
		# Sector C - Central Plaza (roundabout/ring road at Y=0)
		{"center_x": 0.0, "center_y": 0.05, "center_z": 0.0, "radius": 55.0, "target": 700.0, "name": "CIVIC PLAZA"},
		# Sector D - Mountain Touge (switchback road at Y=0)
		{"center_x": -800.0, "center_y": 0.05, "center_z": -450.0, "radius": 28.0, "target": 550.0, "name": "TOUGE ROAD"},
		# Sector E - Docks (port industrial area at Y=0)
		{"center_x": 850.0, "center_y": 0.05, "center_z": 450.0, "radius": 40.0, "target": 650.0, "name": "DOCK YARD"},
		# Sector F - Highway (elevated highway at Y=2.0 with 0.04 height, center at Y=2.02)
		{"center_x": 0.0, "center_y": 2.02, "center_z": -700.0, "radius": 50.0, "target": 750.0, "name": "HIGHWAY"},
	]
	for z in zones.size():
		zones[z]["completed"] = false
		zones[z]["progress"] = 0.0
		zones[z]["best_score"] = 0
	zones.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["target"] < b["target"])
	_drift_zones.assign(zones)