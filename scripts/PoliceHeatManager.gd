extends Node
class_name PoliceHeatManager

# 5-stage arcade police heat state machine & cheap multi-car role coordinator.
# Zero NavigationServer queries: uses raycast sightlines + road-rect snapping.
enum HeatState { IDLE, SUSPICIOUS, PURSUING, ROADBLOCK, ESCALATED }

const STATE_NAMES: Array[String] = ["PATROL", "ALERT", "PURSUIT", "ROADBLOCK", "MANHUNT"]
const ROLES: Array[String] = ["CHASER", "INTERCEPTOR", "FLANKER_L", "FLANKER_R"]

@export_group("Heat & Detection")
@export var detection_radius: float = 75.0
@export var evade_radius: float = 95.0
@export var suspicious_time: float = 1.4
@export var heat_decay_time: float = 8.0
@export var max_active_cops: int = 4

@export_group("Coordination & Roadblocks")
@export var intercept_lead_time: float = 1.15
@export var flank_offset: float = 11.0
@export var roadblock_ahead_dist: float = 92.0
@export var roadblock_cooldown: float = 18.0
@export var roadblock_cleanup_dist: float = 180.0

var state: int = HeatState.IDLE
var evade_timer: float = 0.0
var suspicious_timer: float = 0.0
var has_line_of_sight: bool = false

var _world: Node3D
var _player: RigidBody3D
var _hud: Node
var _police_node: Node3D
var _props_node: Node3D
var _barrier_scene: PackedScene
var _cone_scene: PackedScene
var _smash_script: Script
var _spawn_cop_cb: Callable

var _roadblocks: Array[Node3D] = []
var _rb_cooldown: float = 4.0
var _escalation_timer: float = 3.0
var _los_timer: float = 0.0


func setup(world: Node3D, police_node: Node3D, props_node: Node3D, barrier_scene: PackedScene, cone_scene: PackedScene, smash_script: Script, spawn_cop_cb: Callable) -> void:
	_world = world
	_police_node = police_node
	_props_node = props_node
	_barrier_scene = barrier_scene
	_cone_scene = cone_scene
	_smash_script = smash_script
	_spawn_cop_cb = spawn_cop_cb
	_player = world.get_node_or_null("PlayerCar") as RigidBody3D
	_hud = world.get_node_or_null("GameHUD")


func get_state_label() -> String:
	return STATE_NAMES[clampi(state, 0, STATE_NAMES.size() - 1)]


func get_evade_remaining() -> float:
	if state < HeatState.PURSUING or has_line_of_sight:
		return 0.0
	return maxf(heat_decay_time - evade_timer, 0.0)


func notify_player_action(urgent: bool = false) -> void:
	if state == HeatState.IDLE:
		state = HeatState.SUSPICIOUS
		suspicious_timer = suspicious_time * (0.8 if urgent else 0.25)
	elif state == HeatState.SUSPICIOUS and urgent:
		_enter_chase()


func _process(delta: float) -> void:
	if not _player or not _police_node:
		return
	var is_busted: bool = _hud != null and _hud.get("is_busted") == true
	if is_busted:
		return

	var heat_lvl: int = _hud.heat if (_hud and _hud.get("heat") != null) else 1
	var cops := _police_node.get_children()

	# Throttle sightline checks to ~5 Hz for mobile CPU savings.
	_los_timer -= delta
	if _los_timer <= 0.0:
		_los_timer = 0.20
		has_line_of_sight = _check_any_cop_sees_player(cops, evade_radius if state >= HeatState.PURSUING else detection_radius)

	# State transitions driven by player Heat + line-of-sight.
	var p_speed := _player.linear_velocity.length()
	var p_drifting: bool = _player.get("is_drifting") == true
	var provokes := has_line_of_sight and (p_speed > 18.0 or p_drifting)

	match state:
		HeatState.IDLE:
			evade_timer = 0.0
			if has_line_of_sight or heat_lvl >= 2:
				state = HeatState.SUSPICIOUS
				suspicious_timer = 0.0
		HeatState.SUSPICIOUS:
			if has_line_of_sight or heat_lvl >= 2:
				suspicious_timer += delta * (1.8 if provokes else 1.0)
				if suspicious_timer >= suspicious_time:
					_enter_chase()
			else:
				suspicious_timer -= delta * 0.6
				if suspicious_timer <= 0.0:
					state = HeatState.IDLE
		HeatState.PURSUING, HeatState.ROADBLOCK, HeatState.ESCALATED:
			if has_line_of_sight:
				evade_timer = 0.0
			else:
				evade_timer += delta
				if evade_timer >= heat_decay_time:
					_complete_evade(heat_lvl)
					return
			# Match active chase tier to live Heat level while staying pursued.
			if heat_lvl >= 4:
				state = HeatState.ESCALATED
			elif heat_lvl == 3:
				state = HeatState.ROADBLOCK
			else:
				state = HeatState.PURSUING

	# Track lifetime Heat 3+ survival time for Outlaw unlock & missions.
	if heat_lvl >= 3 and state >= HeatState.PURSUING:
		MissionManager.on_heat3_time(delta)

	# Assign role slots + target vectors to each cruiser (cheap vector math!).
	_assign_cop_roles(cops, heat_lvl)

	# Heat 3+ roadblock spawner + distance cleanup.
	_update_roadblocks(delta, heat_lvl)

	# Heat 4-5 unit escalation capped at max_active_cops.
	_escalation_timer -= delta
	if _escalation_timer <= 0.0:
		_escalation_timer = 3.0
		var desired := clampi(2 + maxi(heat_lvl - 2, 0), 3, max_active_cops)
		if state >= HeatState.ESCALATED:
			desired = max_active_cops
		if cops.size() < desired and _spawn_cop_cb.is_valid():
			var ang := randf_range(-PI, PI)
			var sp := _snap_to_nearest_road(_player.global_position + Vector3(cos(ang) * 95.0, 0.7, sin(ang) * 95.0))
			_spawn_cop_cb.call(Vector3(sp.x, 0.7, sp.z))
			if _hud and _hud.has_method("show_popup"):
				_hud.show_popup("BACKUP INBOUND!", Color(1.0, 0.25, 0.2))


func _enter_chase() -> void:
	evade_timer = 0.0
	var heat_lvl: int = _hud.heat if (_hud and _hud.get("heat") != null) else 1
	if heat_lvl >= 4:
		state = HeatState.ESCALATED
	elif heat_lvl == 3:
		state = HeatState.ROADBLOCK
	else:
		state = HeatState.PURSUING


func _complete_evade(evaded_heat: int) -> void:
	evade_timer = 0.0
	suspicious_timer = 0.0
	state = HeatState.IDLE
	if _hud and _hud.has_method("register_police_evaded"):
		_hud.register_police_evaded(evaded_heat)
	else:
		MissionManager.on_chase_evaded(evaded_heat)


func _check_any_cop_sees_player(cops: Array, radius: float) -> bool:
	var space := _world.get_world_3d().direct_space_state
	if not space:
		return false
	var p_eye := _player.global_position + Vector3(0.0, 1.0, 0.0)
	var rad_sq := radius * radius
	for node in cops:
		if not (node is CollisionObject3D):
			continue
		var cop := node as CollisionObject3D
		if cop.global_position.distance_squared_to(_player.global_position) > rad_sq:
			continue
		var q := PhysicsRayQueryParameters3D.create(cop.global_position + Vector3(0.0, 1.0, 0.0), p_eye)
		q.exclude = [_player.get_rid(), cop.get_rid()]
		if space.intersect_ray(q).is_empty():
			return true
	return false


func _assign_cop_roles(cops: Array, heat_lvl: int) -> void:
	var p_pos := _player.global_position
	var p_vel := Vector3(_player.linear_velocity.x, 0.0, _player.linear_velocity.z)
	var p_fwd := p_vel.normalized() if p_vel.length() > 3.0 else Vector3(_player.global_basis.z.x, 0.0, _player.global_basis.z.z).normalized()
	var p_right := Vector3.UP.cross(p_fwd).normalized()

	for i in cops.size():
		var cop: Node = cops[i]
		if not cop.has_method("set_ai_directive"):
			continue
		var role: String = ROLES[i % ROLES.size()]
		var target_pt := p_pos
		match role:
			"CHASER":
				target_pt = p_pos - p_fwd * 2.5
			"INTERCEPTOR":
				var lead := clampf(p_vel.length() * intercept_lead_time, 8.0, 34.0)
				target_pt = _snap_to_nearest_road(p_pos + p_fwd * lead)
			"FLANKER_L":
				target_pt = _snap_to_nearest_road(p_pos - p_fwd * 5.0 + p_right * flank_offset)
			"FLANKER_R":
				target_pt = _snap_to_nearest_road(p_pos - p_fwd * 5.0 - p_right * flank_offset)
		cop.call("set_ai_directive", state, role, target_pt, heat_lvl)


func _update_roadblocks(delta: float, heat_lvl: int) -> void:
	# Clean up roadblocks that fall far behind the player.
	var p_pos := _player.global_position
	for i in range(_roadblocks.size() - 1, -1, -1):
		var rb := _roadblocks[i]
		if not is_instance_valid(rb):
			_roadblocks.remove_at(i)
			continue
		if rb.global_position.distance_to(p_pos) > roadblock_cleanup_dist:
			rb.queue_free()
			_roadblocks.remove_at(i)

	if heat_lvl < 3 or state < HeatState.ROADBLOCK:
		return
	_rb_cooldown -= delta
	if _rb_cooldown > 0.0 or _roadblocks.size() >= 2:
		return
	if _player.linear_velocity.length() < 12.0:
		return
	_rb_cooldown = roadblock_cooldown
	_spawn_roadblock_ahead()


func _spawn_roadblock_ahead() -> void:
	if not _barrier_scene or not _cone_scene or not _props_node:
		return
	var p_vel := Vector3(_player.linear_velocity.x, 0.0, _player.linear_velocity.z)
	var fwd := p_vel.normalized() if p_vel.length() > 3.0 else Vector3(_player.global_basis.z.x, 0.0, _player.global_basis.z.z).normalized()
	var center := _snap_to_nearest_road(_player.global_position + fwd * roadblock_ahead_dist)
	center.y = 0.0
	var yaw := atan2(fwd.x, fwd.z)

	# Leave a wide readable ~10m escape gap on one side (alternates left/right).
	var gap_sign := 1.0 if randf() > 0.5 else -1.0
	var root := Node3D.new()
	root.name = "Roadblock"
	root.position = center
	root.rotation.y = yaw
	_props_node.add_child(root)

	# Place 2 smashable barriers + 2 cones covering one half of the lane, open gap on the other.
	for lx in [-5.8 * gap_sign, -2.8 * gap_sign]:
		var b := _make_rb_prop(_barrier_scene, Vector3(lx, 0.6, 0.0), Vector3(2.2, 2.2, 2.2), Vector3(2.2, 1.2, 0.8), 4.0, 85, "ROADBLOCK!", 0.25)
		root.add_child(b)
	for lx in [-7.6 * gap_sign, 0.2 * gap_sign]:
		var c := _make_rb_prop(_cone_scene, Vector3(lx, 0.6, 1.4), Vector3(2.5, 2.5, 2.5), Vector3(0.8, 1.2, 0.8), 1.5, 35, "CONE!", 0.1)
		root.add_child(c)

	_roadblocks.append(root)
	if _hud and _hud.has_method("show_popup"):
		_hud.show_popup("ROADBLOCK AHEAD!", Color(1.0, 0.62, 0.14))


func _make_rb_prop(scene: PackedScene, local_pos: Vector3, scl: Vector3, col_sz: Vector3, mass_val: float, pts: int, lbl: String, shake: float) -> RigidBody3D:
	var rb := RigidBody3D.new()
	rb.set_script(_smash_script)
	rb.set("points", pts)
	rb.set("label_text", lbl)
	rb.set("shake_amount", shake)
	rb.mass = mass_val
	rb.position = local_pos
	var col := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = col_sz
	col.shape = box
	rb.add_child(col)
	var mesh := scene.instantiate()
	mesh.scale = scl
	mesh.position = Vector3(0.0, -col_sz.y * 0.5, 0.0)
	for ch in mesh.get_children():
		if ch is GeometryInstance3D:
			ch.visibility_range_end = 150.0
	rb.add_child(mesh)
	return rb


func _snap_to_nearest_road(pt: Vector3) -> Vector3:
	var out := Vector3(clampf(pt.x, -330.0, 330.0), pt.y, clampf(pt.z, -135.0, 290.0))
	if _world and _world.get("map_roads") != null and not _world.map_roads.is_empty():
		var best_d := INF
		var c2 := Vector2(out.x, out.z)
		var best_pt := c2
		for r: Rect2 in _world.map_roads:
			var clamped := Vector2(clampf(c2.x, r.position.x + 3.0, r.end.x - 3.0), clampf(c2.y, r.position.y + 3.0, r.end.y - 3.0))
			var d := c2.distance_squared_to(clamped)
			if d < best_d:
				best_d = d
				best_pt = clamped
		out.x = best_pt.x
		out.z = best_pt.y
	return out
