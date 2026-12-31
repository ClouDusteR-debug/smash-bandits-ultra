extends RigidBody3D

# Arcade police cruiser AI: chases PlayerCar with flashing red/blue sirens.
# Scales speed gently with GameHUD.heat; slower than the player so escapes feel fair.
@export var base_speed: float = 20.0
@export var max_speed: float = 40.0 # ~83% of player top_speed (48 m/s)
@export var acceleration: float = 2.0
@export var catchup_multiplier: float = 0.06
@export var max_catchup_bonus: float = 3.5
@export var catchup_start_dist: float = 65.0
@export var turn_speed: float = 3.0
@export var ram_damage: float = 12.0
@export var patrol_speed: float = 11.5

var role: String = "CHASER"
var heat_state: int = 0 # Mirrors PoliceHeatManager.HeatState
var _role_target: Vector3 = Vector3.ZERO
var _managed_heat: int = 1
var _patrol_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
var _patrol_flip_timer: float = 8.0
var _nav_timer: float = 0.0
var _nav_waypoint: Vector3 = Vector3.ZERO
var _has_nav_wp: bool = false

var _target: Node3D
var _hud: Node
var _siren_red: MeshInstance3D
var _siren_blue: MeshInstance3D
var _mat_red: StandardMaterial3D
var _mat_blue: StandardMaterial3D
var _siren_timer: float = 0.0
var _hit_cooldown: float = 0.0
var _stuck_timer: float = 0.0
var _world: Node


func _ready() -> void:
	add_to_group("police")
	axis_lock_angular_x = true
	axis_lock_angular_z = true
	linear_damp = 1.2
	angular_damp = 3.0
	contact_monitor = true
	max_contacts_reported = 2
	body_entered.connect(_on_body_entered)

	_world = get_tree().current_scene
	_target = _world.get_node_or_null("PlayerCar") if _world else null
	_hud = _world.get_node_or_null("GameHUD") if _world else null

	# Emissive rooftop lightbar (zero dynamic OmniLight3D cost on mobile!).
	var bar_mesh := BoxMesh.new()
	bar_mesh.size = Vector3(0.68, 0.22, 0.36)

	_mat_red = StandardMaterial3D.new()
	_mat_red.albedo_color = Color(1.0, 0.12, 0.12)
	_mat_red.emission_enabled = true
	_mat_red.emission = Color(1.0, 0.1, 0.1)
	_mat_red.emission_energy_multiplier = 4.5
	_siren_red = MeshInstance3D.new()
	_siren_red.mesh = bar_mesh
	_siren_red.material_override = _mat_red
	_siren_red.position = Vector3(-0.36, 0.66, -0.05)
	add_child(_siren_red)

	_mat_blue = StandardMaterial3D.new()
	_mat_blue.albedo_color = Color(0.12, 0.42, 1.0)
	_mat_blue.emission_enabled = true
	_mat_blue.emission = Color(0.1, 0.4, 1.0)
	_mat_blue.emission_energy_multiplier = 4.5
	_siren_blue = MeshInstance3D.new()
	_siren_blue.mesh = bar_mesh
	_siren_blue.material_override = _mat_blue
	_siren_blue.position = Vector3(0.36, 0.66, -0.05)
	add_child(_siren_blue)

	# Emissive front headlights for dusk visibility (zero dynamic lights!).
	var hl_mat := StandardMaterial3D.new()
	hl_mat.albedo_color = Color(1.0, 0.96, 0.88)
	hl_mat.emission_enabled = true
	hl_mat.emission = Color(1.0, 0.94, 0.80)
	hl_mat.emission_energy_multiplier = 2.8
	var hl_mesh := BoxMesh.new()
	hl_mesh.size = Vector3(0.34, 0.14, 0.08)
	for hx: float in [-0.66, 0.66]:
		var hl := MeshInstance3D.new()
		hl.mesh = hl_mesh
		hl.material_override = hl_mat
		hl.position = Vector3(hx, -0.10, 2.34)
		hl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(hl)

	# Grounded radial AO shadow under police cruiser (zero extra shadow passes).
	var grad := Gradient.new()
	grad.set_color(0, Color(0.02, 0.03, 0.05, 0.68))
	grad.set_color(1, Color(0.02, 0.03, 0.05, 0.0))
	var gt := GradientTexture2D.new()
	gt.width = 32; gt.height = 32
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(0.5, 0.0)
	gt.gradient = grad
	var ao := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.4, 5.0)
	var ao_mat := StandardMaterial3D.new()
	ao_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ao_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ao_mat.albedo_texture = gt
	ao_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	pm.material = ao_mat
	ao.mesh = pm
	ao.position = Vector3(0.0, -0.66, 0.0)
	ao.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ao)


func set_ai_directive(new_state: int, new_role: String, target_pt: Vector3, heat_lvl: int) -> void:
	heat_state = new_state
	role = new_role
	_role_target = target_pt
	_managed_heat = heat_lvl


func _physics_process(delta: float) -> void:
	_siren_timer += delta
	var siren_period := 0.11 if heat_state >= 4 else (0.16 if heat_state >= 2 else 0.42)
	var flash := int(_siren_timer / siren_period) % 2 == 0
	var active_e := 4.5 if heat_state >= 2 else (2.4 if heat_state == 1 else 0.75)
	_mat_red.emission_energy_multiplier = active_e if flash else 0.15
	_mat_blue.emission_energy_multiplier = 0.15 if flash else active_e

	if _hit_cooldown > 0.0:
		_hit_cooldown -= delta

	if not _target:
		return

	var to_player := _target.global_position - global_position
	to_player.y = 0.0
	var dist_to_player := to_player.length()

	# IDLE patrol: cruise casually along roads until PoliceHeatManager detects the player.
	if heat_state == 0:
		_patrol_flip_timer -= delta
		var avoid_p := _compute_avoidance()
		if _patrol_flip_timer <= 0.0 or absf(avoid_p) > 0.55:
			_patrol_flip_timer = randf_range(6.0, 12.0)
			_patrol_dir = _patrol_dir.rotated(Vector3.UP, PI * 0.5 if avoid_p >= 0.0 else -PI * 0.5).normalized()
		var p_yaw := atan2(_patrol_dir.x, _patrol_dir.z)
		if absf(avoid_p) > 0.01:
			p_yaw = rotation.y + avoid_p * 1.15
		rotation.y = lerp_angle(rotation.y, p_yaw, clampf(turn_speed * delta, 0.0, 1.0))
		var fwd_p := global_basis.z
		linear_velocity.x = lerpf(linear_velocity.x, fwd_p.x * patrol_speed, clampf(acceleration * delta, 0.0, 1.0))
		linear_velocity.z = lerpf(linear_velocity.z, fwd_p.z * patrol_speed, clampf(acceleration * delta, 0.0, 1.0))
		return

	# Use role-coordinated target point when actively chasing, direct player pos when suspicious.
	var goal_pos := _role_target if (heat_state >= 2 and _role_target != Vector3.ZERO) else _target.global_position
	# Throttled Recast NavigationServer3D path query when chasing around city blocks.
	if heat_state >= 2 and dist_to_player > 24.0:
		_nav_timer -= delta
		if _nav_timer <= 0.0:
			_nav_timer = 0.5
			var nav_map := get_world_3d().navigation_map
			if nav_map.is_valid():
				var path := NavigationServer3D.map_get_path(nav_map, global_position, goal_pos, true)
				if path.size() >= 2:
					_nav_waypoint = path[1]
					_has_nav_wp = true
				else:
					_has_nav_wp = false
	else:
		_has_nav_wp = false

	var steer_goal := _nav_waypoint if _has_nav_wp else goal_pos
	var to_target := steer_goal - global_position
	to_target.y = 0.0
	if to_target.length() < 1.5:
		to_target = to_player
	if dist_to_player < 1.0:
		return

	# Recover if stuck against a building or far out of chase range.
	if dist_to_player > 220.0 or (linear_velocity.length() < 2.2 and dist_to_player > 18.0):
		_stuck_timer += delta
		if _stuck_timer > 3.0 or dist_to_player > 260.0:
			_stuck_timer = 0.0
			_relocate_behind_player()
			return
	else:
		_stuck_timer = maxf(_stuck_timer - delta * 2.0, 0.0)

	# 3 lightweight whisker ray queries steer cleanly around buildings.
	var desired_yaw := atan2(to_target.x, to_target.z)
	var avoid := _compute_avoidance()
	if absf(avoid) > 0.01:
		desired_yaw = rotation.y + avoid * 1.15
	rotation.y = lerp_angle(rotation.y, desired_yaw, clampf(turn_speed * delta, 0.0, 1.0))

	var heat_level: int = _managed_heat if _hud == null else int(_hud.heat)
	var catchup := clampf((dist_to_player - catchup_start_dist) * catchup_multiplier, 0.0, max_catchup_bonus)
	var state_mult := 0.72 if heat_state == 1 else 1.0
	var speed := minf((base_speed + (heat_level - 1) * 2.4 + catchup) * state_mult, (max_speed + catchup) * state_mult)
	var fwd := global_basis.z
	var accel_t := clampf(acceleration * delta, 0.0, 1.0)
	linear_velocity.x = lerpf(linear_velocity.x, fwd.x * speed, accel_t)
	linear_velocity.z = lerpf(linear_velocity.z, fwd.z * speed, accel_t)


func _compute_avoidance() -> float:
	var space := get_world_3d().direct_space_state
	if not space:
		return 0.0
	var origin := global_position + Vector3(0.0, 0.9, 0.0)
	var fwd := global_basis.z.normalized()
	var excl: Array[RID] = [get_rid()]
	if _target is CollisionObject3D:
		excl.append((_target as CollisionObject3D).get_rid())
	var hit_c := _probe_wall(space, origin, fwd * 16.0, excl)
	var hit_l := _probe_wall(space, origin, fwd.rotated(Vector3.UP, 0.56) * 13.0, excl)
	var hit_r := _probe_wall(space, origin, fwd.rotated(Vector3.UP, -0.56) * 13.0, excl)
	if hit_c == 0.0 and hit_l == 0.0 and hit_r == 0.0:
		return 0.0
	if hit_l > hit_r:
		return -1.0 * maxf(hit_l, hit_c)
	if hit_r > hit_l:
		return 1.0 * maxf(hit_r, hit_c)
	return 1.0 * hit_c


func _probe_wall(space: PhysicsDirectSpaceState3D, origin: Vector3, ray: Vector3, excl: Array[RID]) -> float:
	var q := PhysicsRayQueryParameters3D.create(origin, origin + ray)
	q.exclude = excl
	var res := space.intersect_ray(q)
	if res.is_empty():
		return 0.0
	var n: Vector3 = res.normal
	if absf(n.y) > 0.65:
		return 0.0 # Ignore ground/ramps.
	return clampf(1.0 - origin.distance_to(res.position) / maxf(ray.length(), 1.0), 0.15, 1.0)


func _relocate_behind_player() -> void:
	if not _target:
		return
	var back := -_target.global_basis.z
	var candidate := _target.global_position + back * 75.0 + Vector3(randf_range(-16.0, 16.0), 0.0, randf_range(-16.0, 16.0))
	candidate.x = clampf(candidate.x, -330.0, 330.0)
	candidate.z = clampf(candidate.z, -135.0, 290.0)
	# Snap onto nearest road rect so cops never respawn inside a building.
	if _world and _world.get("map_roads") != null and not _world.map_roads.is_empty():
		var best_d := INF
		var best_pt := Vector2(candidate.x, candidate.z)
		var c2 := Vector2(candidate.x, candidate.z)
		for r: Rect2 in _world.map_roads:
			var clamped := Vector2(clampf(c2.x, r.position.x + 3.0, r.end.x - 3.0), clampf(c2.y, r.position.y + 3.0, r.end.y - 3.0))
			var d := c2.distance_squared_to(clamped)
			if d < best_d:
				best_d = d
				best_pt = clamped
		candidate.x = best_pt.x
		candidate.z = best_pt.y
	global_position = Vector3(candidate.x, 0.7, candidate.z)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO


func _on_body_entered(body: Node) -> void:
	if body.name != "PlayerCar" or _hit_cooldown > 0.0:
		return
	_hit_cooldown = 1.2
	if _hud and _hud.has_method("take_damage"):
		var mode_ram := PlayerGarage.active_mode.ram_damage_multiplier if PlayerGarage.active_mode else 1.0
		_hud.take_damage(ram_damage * mode_ram)
		_hud.show_popup("RAMMED!", Color(1.0, 0.3, 0.2))
