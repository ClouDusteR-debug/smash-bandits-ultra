extends RigidBody3D

# Lightweight moving civilian NPC traffic car:
# Patrols a straight road lane cleanly and turns smashable when hit by PlayerCar.
@export var speed: float = 11.5
@export var points: int = 120
@export var label_text: String = "TRAFFIC!"

var lane_a: Vector3 = Vector3.ZERO
var lane_b: Vector3 = Vector3.ZERO
var going_to_b: bool = true

var _smashed: bool = false
var _reset_timer: float = 0.0
var _hud: Node


func _ready() -> void:
	add_to_group("traffic")
	contact_monitor = true
	max_contacts_reported = 2
	linear_damp = 0.9
	angular_damp = 2.0
	body_entered.connect(_on_body_entered)
	_hud = get_tree().current_scene.get_node_or_null("GameHUD") if get_tree().current_scene else null


func setup_lane(a: Vector3, b: Vector3, start_t: float, move_speed: float) -> void:
	lane_a = a
	lane_b = b
	speed = move_speed
	global_position = lane_a.lerp(lane_b, start_t)
	var dir := (lane_b - lane_a).normalized()
	rotation.y = atan2(dir.x, dir.z)


func _physics_process(delta: float) -> void:
	if _smashed:
		_reset_timer -= delta
		if _reset_timer <= 0.0:
			var player := get_tree().current_scene.get_node_or_null("PlayerCar") as Node3D
			if not player or player.global_position.distance_to(lane_a) > 70.0:
				_reset_to_lane()
		return

	var target := lane_b if going_to_b else lane_a
	var diff := target - global_position
	diff.y = 0.0
	if diff.length() < 3.0:
		going_to_b = not going_to_b
		return
	var dir := diff.normalized()
	rotation.y = lerp_angle(rotation.y, atan2(dir.x, dir.z), clampf(6.0 * delta, 0.0, 1.0))
	linear_velocity.x = lerpf(linear_velocity.x, dir.x * speed, clampf(5.0 * delta, 0.0, 1.0))
	linear_velocity.z = lerpf(linear_velocity.z, dir.z * speed, clampf(5.0 * delta, 0.0, 1.0))


func _reset_to_lane() -> void:
	_smashed = false
	going_to_b = true
	global_position = lane_a
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	var dir := (lane_b - lane_a).normalized()
	rotation = Vector3(0.0, atan2(dir.x, dir.z), 0.0)


func _on_body_entered(body: Node) -> void:
	if _smashed or body.name != "PlayerCar":
		return
	_smashed = true
	_reset_timer = 9.0
	if _hud and _hud.has_method("add_points"):
		_hud.add_points(points, label_text, 0.24)
	MissionManager.on_traffic_hit()
	var hm := get_tree().current_scene.get_node_or_null("PoliceHeatManager")
	if hm and hm.has_method("notify_player_action"):
		hm.call("notify_player_action", true)
