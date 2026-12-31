extends Node

# Drift Mode: Dedicated drift scoring with zones, chains, leaderboard, and unlocks.
# Active when GameHUD.mode == "drift" (set by GarageHub on mode select).
signal drift_chain_updated(chain_meters: float, multiplier: float)
signal zone_completed(zone_name: String, score: int)
signal mode_ended(final_score: int, best_chain: float)

const ZONE_REWARD_BASE: int = 150
const CHAIN_MULTIPLIER_MAX: float = 5.0
const CHAIN_DECAY_MS: float = 2500.0 # ms before chain breaks
const MIN_SPEED_FOR_CHAIN: float = 8.0 # m/s

var _hud: Node
var _car: RigidBody3D
var _car_ctrl: Node
var _world: Node
var _active: bool = false
var _drift_zones: Array[Dictionary] = []
var _current_zone_idx: int = -1
var _chain_meters: float = 0.0
var _chain_timer_ms: float = 0.0
var _chain_multiplier: float = 1.0
var _best_chain: float = 0.0
var _total_score: int = 0
var _zone_enter_time: float = 0.0
var _in_zone: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_world = get_tree().current_scene
	if _world:
		_hud = _world.get_node_or_null("GameHUD")
		_car_ctrl = _world.get_node_or_null("PlayerCar") as RigidBody3D
	_car = _car_ctrl as RigidBody3D
	_build_drift_zones()
	start_mode()

func _build_drift_zones() -> void:
	# Define drift zones around the city using CityWorldBuilder's map data
	if not _world or not _world.has_method("get_drift_zones"):
		return
	_drift_zones = _world.get_drift_zones()
	for i in _drift_zones.size():
		_drift_zones[i]["completed"] = false
		_drift_zones[i]["progress"] = 0.0
		_drift_zones[i]["best_score"] = 0

func start_mode() -> void:
	_active = true
	_chain_meters = 0.0
	_chain_timer_ms = 0.0
	_chain_multiplier = 1.0
	_best_chain = 0.0
	_total_score = 0
	_current_zone_idx = -1
	_in_zone = false
	for z in _drift_zones:
		z["completed"] = false
		z["progress"] = 0.0
	if _hud and _hud.has_method("show_toast"):
		_hud.show_toast("DRIFT MODE — Chain drifts in zones for multiplier!", Color(0.35, 1.0, 0.65))

func end_mode() -> void:
	_active = false
	mode_ended.emit(_total_score, _best_chain)
	_save_best_chain()

func _save_best_chain() -> void:
	var cfg := ConfigFile.new()
	var path := "user://drift_bests.cfg"
	if cfg.load(path) == OK:
		var best: float = cfg.get_value("stats", "best_chain", 0.0)
		if _best_chain > best:
			cfg.set_value("stats", "best_chain", _best_chain)
			cfg.save(path)
	else:
		cfg.set_value("stats", "best_chain", _best_chain)
		cfg.save(path)

func _process(delta: float) -> void:
	if not _active or not _car:
		return

	var speed := _car.linear_velocity.length()
	var src: Node = _car_ctrl if _car_ctrl else _car
	var drifting: bool = src.get("is_drifting") == true
	var slip: float = absf(src.slip_angle_deg) if src.get("slip_angle_deg") != null else 0.0

	# Update chain when drifting above min speed
	if drifting and speed >= MIN_SPEED_FOR_CHAIN:
		var drift_dist := speed * delta
		_chain_meters += drift_dist
		_chain_timer_ms = CHAIN_DECAY_MS
		# Multiplier scales with chain length (cap at 5x)
		_chain_multiplier = clampf(1.0 + _chain_meters / 80.0, 1.0, CHAIN_MULTIPLIER_MAX)
		if _chain_meters > _best_chain:
			_best_chain = _chain_meters
		drift_chain_updated.emit(_chain_meters, _chain_multiplier)
	else:
		_chain_timer_ms -= delta * 1000.0
		if _chain_timer_ms <= 0.0 and _chain_meters > 0.0:
			_break_chain()

	# Zone detection
	_check_zone(speed, drifting, slip, delta)

	# Update HUD drift chain display
	if _hud and _hud.has_method("update_drift_chain"):
		_hud.update_drift_chain(_chain_meters, _chain_multiplier)

func _break_chain() -> void:
	if _chain_meters >= 20.0: # Only bank significant chains
		var chain_score := int(_chain_meters * _chain_multiplier * 2.5)
		_total_score += chain_score
		if _hud and _hud.has_method("add_points"):
			_hud.add_points(chain_score, "DRIFT CHAIN %.0fm x%.1f" % [_chain_meters, _chain_multiplier])
		if _hud and _hud.has_method("show_popup"):
			_hud.show_popup("CHAIN BANKED: $%d" % chain_score, Color(0.35, 1.0, 0.55))
		# Notify mission manager
		MissionManager.on_drift_chain(_chain_meters)
		MissionManager.on_drift_chain_bank(chain_score)
	_chain_meters = 0.0
	_chain_multiplier = 1.0
	_chain_timer_ms = 0.0

func _check_zone(speed: float, drifting: bool, slip: float, delta: float) -> void:
	if _drift_zones.is_empty():
		return

	var pos := _car.global_position
	var closest_idx := -1
	var closest_dist := 9999.0

	for i in _drift_zones.size():
		var z := _drift_zones[i]
		if z["completed"]:
			continue
		var center_y: float = float(z.get("center_y", 0.0))
		var center := Vector3(z["center_x"], center_y, z["center_z"])
		var d := pos.distance_to(center)
		if d < z["radius"] + 5.0 and d < closest_dist:
			closest_dist = d
			closest_idx = i

	if closest_idx >= 0:
		if not _in_zone:
			_enter_zone(closest_idx)
		_in_zone = true
		_current_zone_idx = closest_idx
		_update_zone_progress(drifting, slip, speed, delta)
	else:
		if _in_zone:
			_exit_zone()
		_in_zone = false
		_current_zone_idx = -1

func _enter_zone(idx: int) -> void:
	_zone_enter_time = Time.get_ticks_msec() * 0.001
	if _hud and _hud.has_method("show_popup"):
		_hud.show_popup("ZONE: %s" % _drift_zones[idx]["name"], Color(0.26, 1.0, 1.0))

func _exit_zone() -> void:
	if _current_zone_idx < 0:
		return
	var z := _drift_zones[_current_zone_idx]
	if z["progress"] >= z["target"]:
		_complete_zone(_current_zone_idx)
	if _hud and _hud.has_method("update_drift_zone"):
		_hud.update_drift_zone("", 0.0)
	_in_zone = false
	_current_zone_idx = -1

func _update_zone_progress(drifting: bool, slip: float, speed: float, delta: float) -> void:
	if _current_zone_idx < 0:
		return
	var z := _drift_zones[_current_zone_idx]
	if drifting and speed >= MIN_SPEED_FOR_CHAIN and slip >= 15.0:
		var gain := slip * 0.5 * delta
		z["progress"] = minf(z["progress"] + gain, z["target"])
		if _hud and _hud.has_method("update_drift_zone"):
			_hud.update_drift_zone(z["name"], z["progress"] / z["target"])

func _complete_zone(idx: int) -> void:
	var z := _drift_zones[idx]
	z["completed"] = true
	var bonus := ZONE_REWARD_BASE * int(_chain_multiplier)
	_total_score += bonus
	if _hud and _hud.has_method("add_points"):
		_hud.add_points(bonus, "ZONE CLEAR: %s" % z["name"])
	if _hud and _hud.has_method("show_toast"):
		_hud.show_toast("ZONE COMPLETE: %s  +$%d" % [z["name"], bonus], Color(0.35, 1.0, 0.62))
	zone_completed.emit(z["name"], bonus)
	MissionManager.on_drift_zone_complete()
	_check_all_zones_complete()

func _check_all_zones_complete() -> void:
	var all_done := true
	for z in _drift_zones:
		if not z["completed"]:
			all_done = false
			break
	if not all_done:
		return
	if _hud and _hud.has_method("show_toast"):
		_hud.show_toast("ALL ZONES MASTERED! +$1000 BONUS", Color(1.0, 0.88, 0.28))
	_total_score += 1000
	if _hud and _hud.has_method("add_points"):
		_hud.add_points(1000, "MASTER DRIFTER")

func get_total_score() -> int:
	return _total_score

func get_best_chain() -> float:
	return _best_chain

func is_active() -> bool:
	return _active