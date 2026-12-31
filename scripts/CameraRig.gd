extends SpringArm3D

@export var height_offset: float = 2.25
@export var look_ahead: float = 1.4
@export var pitch_deg: float = -13.5
@export var screen_v_offset: float = 0.55
@export var follow_speed: float = 18.0
@export var follow_y_speed: float = 4.0
@export var turn_speed: float = 7.0
@export var base_fov: float = 58.0
@export var max_fov: float = 70.0
@export var fov_top_speed: float = 45.0
@export var drift_vel_blend: float = 0.70 # 70% velocity dir + 30% heading during drifts
@export var drift_pullback: float = 0.60 # Subtle extra distance during deep drifts (0.4 - 0.8m)
@export var drift_side_offset: float = 0.0 # Keep 0 for portrait-safe center framing

const PRESETS: Array[Dictionary] = [
	{"name": "Arcade", "height": 2.25, "pitch": -13.5, "length": 7.4, "v_offset": 0.55},
	{"name": "Close", "height": 1.55, "pitch": -9.5, "length": 6.0, "v_offset": 0.35},
	{"name": "High", "height": 5.8, "pitch": -32.0, "length": 12.5, "v_offset": 0.45},
]

@onready var target: RigidBody3D = get_parent() as RigidBody3D
@onready var camera: Camera3D = $Camera3D

var _yaw: float = 0.0
var _side_shift: float = 0.0
var _base_length: float = 7.4
var _preset_idx: int = 0
var _shake: float = 0.0


func add_shake(amount: float) -> void:
	_shake = minf(_shake + amount, 1.0)


func _ready() -> void:
	if target:
		add_excluded_object(target.get_rid())
		_yaw = target.global_rotation.y
	top_level = true
	_base_length = spring_length
	if camera:
		camera.current = true
		camera.v_offset = screen_v_offset


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_C:
		cycle_angle()


func cycle_angle() -> void:
	_preset_idx = (_preset_idx + 1) % PRESETS.size()
	var p := PRESETS[_preset_idx]
	height_offset = p.height
	pitch_deg = p.pitch
	_base_length = p.length
	spring_length = p.length
	screen_v_offset = p.v_offset
	if camera:
		camera.v_offset = screen_v_offset


func _physics_process(delta: float) -> void:
	if not target:
		return
	var spd := target.linear_velocity.length()
	var drifting: bool = target.get("is_drifting") == true
	var d_int: float = target.drift_intensity if target.get("drift_intensity") != null else 0.0
	var h_vel := Vector3(target.linear_velocity.x, 0.0, target.linear_velocity.z)

	# Velocity-blended horizontal yaw: 70% velocity dir + 30% heading during drifts.
	var heading_yaw := target.global_rotation.y
	var goal_yaw := heading_yaw
	if drifting and h_vel.length() > 5.0:
		var vel_yaw := atan2(h_vel.x, h_vel.z)
		goal_yaw = lerp_angle(heading_yaw, vel_yaw, drift_vel_blend)
	var yaw_rate := turn_speed * (0.9 if drifting else 1.0)
	_yaw = lerp_angle(_yaw, goal_yaw, clampf(yaw_rate * delta, 0.0, 1.0))
	global_rotation = Vector3(deg_to_rad(pitch_deg), _yaw + PI, 0.0)

	# Look-ahead: blend slightly toward inside of corner during drifts without shoving car off-center.
	var dyn_ahead := look_ahead * clampf(spd / 16.0, 0.0, 1.0)
	var ahead_dir := target.global_basis.z
	if drifting and h_vel.length() > 5.0:
		ahead_dir = ahead_dir.lerp(h_vel.normalized(), 0.5).normalized()
	var goal_pos := target.global_position + Vector3.UP * height_offset + ahead_dir * dyn_ahead
	var xz_speed := follow_speed * (1.25 if drifting else 1.0)
	var t_xz := clampf(xz_speed * delta, 0.0, 1.0)
	var t_y := clampf(follow_y_speed * delta, 0.0, 1.0)
	global_position = Vector3(
		lerpf(global_position.x, goal_pos.x, t_xz),
		lerpf(global_position.y, goal_pos.y, t_y),
		lerpf(global_position.z, goal_pos.z, t_xz)
	)

	# Subtle pullback during deep drifts so the full car stays comfortably framed in portrait.
	var target_len := _base_length + (drift_pullback * d_int if drifting else 0.0)
	spring_length = lerpf(spring_length, target_len, clampf(6.0 * delta, 0.0, 1.0))

	# Clamped optional lateral offset (0.0 by default for portrait-safe center framing).
	var goal_side := 0.0
	if drifting and drift_side_offset != 0.0:
		var slip_d: float = target.slip_angle_deg if target.get("slip_angle_deg") != null else 0.0
		goal_side = clampf(-slip_d / 35.0, -1.0, 1.0) * clampf(drift_side_offset, -0.35, 0.35)
	_side_shift = lerpf(_side_shift, goal_side, clampf(6.0 * delta, 0.0, 1.0))
	global_position += global_basis.x * _side_shift

	# Gentle micro-rumble during hard slides + impact shake.
	if drifting and d_int > 0.35:
		var rum := d_int * 0.06
		global_position += Vector3(randf_range(-rum, rum), randf_range(-rum, rum), 0.0)
	if _shake > 0.0:
		_shake = maxf(_shake - 3.5 * delta, 0.0)
		var mag := _shake * 0.45
		global_position += Vector3(randf_range(-mag, mag), randf_range(-mag, mag), 0.0)

	if camera:
		var speed_ratio := clampf(target.linear_velocity.length() / fov_top_speed, 0.0, 1.0)
		var drift_fov := d_int * 4.5
		var boost_kick := 7.0 if (target.get("_boost_timer") != null and target._boost_timer > 0.0) else 0.0
		camera.fov = lerpf(camera.fov, lerpf(base_fov, max_fov, speed_ratio) + drift_fov + boost_kick, clampf(7.0 * delta, 0.0, 1.0))
