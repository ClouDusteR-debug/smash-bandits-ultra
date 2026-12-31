extends Node

var throttle: float = 0.0        # 0.0 to 1.0 (spans top down through entire DRIFT zone!)
var brake: float = 0.0           # 0.0 to 1.0 (gentle engine-brake fraction when easing off GAS)
var steer: float = 0.0           # +1.0 (left) to -1.0 (right)
var handbrake: bool = false      # true inside lower DRIFT zone (while throttle stays live!)
var reverse_intent: bool = false # true when pulled past the lowered red REV curve

# Expanded circular pad layout (screen pixels relative to touch origin).
const PAD_RADIUS_PX: float = 164.0
const REV_RADIUS_PX: float = 152.0   # lowered red reverse arc radius
const STEER_DRAG_PX: float = 122.0
const STEER_DEADZONE: float = 0.05
const THROTTLE_TOP_PX: float = 118.0 # push UP this far for 100% gas
const DRIFT_START_Y: float = 54.0    # DRIFT area shifted down (inside lower part of GAS)
const REV_MIN_Y: float = 110.0       # REV curve starts well below DRIFT
const GAS_BOTTOM_Y: float = 148.0    # GAS extends all the way down to the REV curve!

var _touch_id: int = -1
var _touch_origin: Vector2 = Vector2.ZERO
var _touch_current: Vector2 = Vector2.ZERO
var _touch_steer: float = 0.0
var _touch_throttle: float = 0.0
var _touch_brake: float = 0.0
var _touch_handbrake: bool = false
var _touch_reverse: bool = false

var touch_active: bool:
	get: return _touch_id != -1
var touch_origin: Vector2:
	get: return _touch_origin
var touch_current: Vector2:
	get: return _touch_current


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _touch_id == -1:
			_touch_id = event.index
			_touch_origin = event.position
			_touch_current = event.position
			_reset_touch()
		elif not event.pressed and event.index == _touch_id:
			_touch_id = -1
			_reset_touch()
	elif event is InputEventScreenDrag and event.index == _touch_id:
		_touch_current = event.position
		var dp: Vector2 = event.position - _touch_origin
		var dist := dp.length()
		var dy := dp.y

		# Smooth horizontal steering with tiny deadzone.
		var raw_steer := clampf(-dp.x / STEER_DRAG_PX, -1.0, 1.0)
		var mag := absf(raw_steer)
		if mag <= STEER_DEADZONE:
			_touch_steer = 0.0
		else:
			var norm := (mag - STEER_DEADZONE) / (1.0 - STEER_DEADZONE)
			_touch_steer = signf(raw_steer) * pow(norm, 1.2)

		# Past the lowered red REV curve: immediate brake -> reverse.
		if dist > REV_RADIUS_PX and dy > REV_MIN_Y:
			_touch_throttle = 0.0
			_touch_brake = 1.0
			_touch_handbrake = false
			_touch_reverse = true
			return

		# Continuous GAS surface spanning from top (-118) all the way down to GAS_BOTTOM_Y (+148).
		# Easing thumb down reduces GAS gradually (even inside DRIFT!) so the drift tightens naturally.
		var t_lin := clampf((GAS_BOTTOM_Y - dy) / (GAS_BOTTOM_Y + THROTTLE_TOP_PX), 0.0, 1.0)
		_touch_throttle = pow(t_lin, 0.72)
		_touch_brake = clampf(1.0 - _touch_throttle, 0.0, 1.0)
		_touch_reverse = false

		# DRIFT overlaps the lower portion of the GAS area (below DRIFT_START_Y).
		_touch_handbrake = dy >= DRIFT_START_Y


func _reset_touch() -> void:
	_touch_steer = 0.0
	_touch_throttle = 0.0
	_touch_brake = 0.0
	_touch_handbrake = false
	_touch_reverse = false


func _process(_delta: float) -> void:
	var forward := Input.is_action_pressed("ui_up") or Input.is_key_pressed(KEY_W)
	var backward := Input.is_action_pressed("ui_down") or Input.is_key_pressed(KEY_S)
	var left := Input.is_action_pressed("ui_left") or Input.is_key_pressed(KEY_A)
	var right := Input.is_action_pressed("ui_right") or Input.is_key_pressed(KEY_D)
	var key_handbrake := Input.is_key_pressed(KEY_SPACE)

	if _touch_id != -1:
		steer = _touch_steer
		throttle = _touch_throttle
		brake = _touch_brake
		handbrake = _touch_handbrake or key_handbrake
		reverse_intent = _touch_reverse
	else:
		throttle = 1.0 if forward else 0.0
		brake = 1.0 if backward else 0.0
		steer = (1.0 if left else 0.0) - (1.0 if right else 0.0)
		handbrake = key_handbrake
		reverse_intent = backward
