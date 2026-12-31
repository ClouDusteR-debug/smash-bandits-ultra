extends Node

# Persistent 3-mission rotating tracker & 5 exclusive Outlaw unlocks for Police Chase.
# Stored inside user://garage.json via PlayerGarage.missions_data.
signal missions_changed
signal mission_completed(title: String, reward: int)
signal outlaw_unlocked(item_id: String, item_name: String)

const ACTIVE_COUNT: int = 3
const OUTLAW_IDS: Array[String] = [
	"paint_outlaw",
	"tattoo_police_tape",
	"sticker_wanted",
	"bumper_ram",
	"smoke_outlaw_red",
]

const POOL: Array[Dictionary] = [
	{"id": "near_miss_4", "event": "near_miss", "title": "Chain 4 Near Misses in a run", "target": 4, "reward": 220, "run_scoped": true},
	{"id": "evade_heat_2", "event": "evade_h2", "title": "Evade a Heat 2+ chase", "target": 1, "reward": 260, "run_scoped": false},
	{"id": "drift_150", "event": "drift_m", "title": "Drift 150m in a run", "target": 150, "reward": 200, "run_scoped": true},
	{"id": "smash_5", "event": "smash", "title": "Smash 5 road props", "target": 5, "reward": 180, "run_scoped": false},
	{"id": "bank_1000", "event": "run_score", "title": "Score $1,000 in one run", "target": 1000, "reward": 300, "run_scoped": true},
	{"id": "air_jump_3", "event": "jump", "title": "Land 3 big jumps", "target": 3, "reward": 210, "run_scoped": false},
	{"id": "traffic_clip_3", "event": "traffic", "title": "Ram 3 traffic vehicles", "target": 3, "reward": 240, "run_scoped": false},
	{"id": "heat3_survive_30", "event": "heat3_s", "title": "Survive 30s at Heat 3+", "target": 30, "reward": 320, "run_scoped": false},
	# Drift Mode exclusive missions
	{"id": "drift_chain_2500", "event": "drift_chain", "title": "Score a 2,500 drift chain (Drift Mode)", "target": 2500, "reward": 400, "run_scoped": true},
	{"id": "drift_zone_3", "event": "drift_zone", "title": "Complete 3 drift zones (Drift Mode)", "target": 3, "reward": 350, "run_scoped": true},
	{"id": "drift_chain_bank_5k", "event": "drift_chain_bank", "title": "Bank $5,000 from drift chains (Drift Mode)", "target": 5000, "reward": 500, "run_scoped": true},
]

var active_missions: Array[Dictionary] = []
var stats: Dictionary = {
	"total_escapes": 0,
	"missions_completed": 0,
	"heat3_seconds": 0.0,
	"max_heat_reached": 1,
}
var run_unlocks: Array[String] = []
var _dirty_save_timer: float = 0.0
var _needs_save: bool = false
var _recent_ids: Array[String] = []


func _ready() -> void:
	_load_from_garage()


func _process(delta: float) -> void:
	if _needs_save:
		_dirty_save_timer -= delta
		if _dirty_save_timer <= 0.0:
			_needs_save = false
			_persist()


func _load_from_garage() -> void:
	var saved: Dictionary = PlayerGarage.missions_data
	var s: Variant = saved.get("stats", {})
	if s is Dictionary:
		stats["total_escapes"] = int(s.get("total_escapes", 0))
		stats["missions_completed"] = int(s.get("missions_completed", 0))
		stats["heat3_seconds"] = float(s.get("heat3_seconds", 0.0))
		stats["max_heat_reached"] = maxi(int(s.get("max_heat_reached", 1)), 1)

	active_missions.clear()
	var arr: Variant = saved.get("active", [])
	if arr is Array:
		for raw in arr:
			if raw is Dictionary and _find_template(str(raw.get("id", ""))).size() > 0:
				var tpl := _find_template(str(raw["id"]))
				active_missions.append({
					"id": tpl["id"],
					"event": tpl["event"],
					"title": tpl["title"],
					"target": int(tpl["target"]),
					"reward": int(tpl["reward"]),
					"run_scoped": bool(tpl["run_scoped"]),
					"progress": clampf(float(raw.get("progress", 0.0)), 0.0, float(tpl["target"])),
				})
	_fill_slots()
	_check_outlaw_unlocks()


func _persist() -> void:
	PlayerGarage.save_missions_data({
		"active": active_missions,
		"stats": stats,
	})


func _mark_dirty(immediate: bool = false) -> void:
	if immediate:
		_needs_save = false
		_persist()
	else:
		_needs_save = true
		if _dirty_save_timer <= 0.0:
			_dirty_save_timer = 2.0


func _find_template(id: String) -> Dictionary:
	for tpl in POOL:
		if tpl["id"] == id:
			return tpl
	return {}


func _fill_slots() -> void:
	var active_ids: Array[String] = []
	for m in active_missions:
		active_ids.append(str(m["id"]))
	var safety := 0
	while active_missions.size() < ACTIVE_COUNT and safety < 24:
		safety += 1
		var candidates: Array[Dictionary] = []
		for tpl in POOL:
			var id := str(tpl["id"])
			if not active_ids.has(id) and not _recent_ids.has(id):
				candidates.append(tpl)
		if candidates.is_empty():
			_recent_ids.clear()
			for tpl in POOL:
				if not active_ids.has(str(tpl["id"])):
					candidates.append(tpl)
		if candidates.is_empty():
			break
		var pick: Dictionary = candidates[randi() % candidates.size()]
		active_missions.append({
			"id": pick["id"],
			"event": pick["event"],
			"title": pick["title"],
			"target": int(pick["target"]),
			"reward": int(pick["reward"]),
			"run_scoped": bool(pick["run_scoped"]),
			"progress": 0.0,
		})
		active_ids.append(str(pick["id"]))


func start_run() -> void:
	run_unlocks.clear()
	var changed := false
	for m in active_missions:
		if bool(m["run_scoped"]) and float(m["progress"]) > 0.0:
			m["progress"] = 0.0
			changed = true
	if changed:
		_mark_dirty(false)
		missions_changed.emit()


func on_near_miss() -> void:
	_advance_event("near_miss", 1.0)


func on_drift_meters(meters: float) -> void:
	if meters > 0.0:
		_advance_event("drift_m", meters)


func on_drift_chain(chain_meters: float) -> void:
	if chain_meters > 0.0:
		_advance_event("drift_chain", chain_meters)


func on_drift_zone_complete() -> void:
	_advance_event("drift_zone", 1.0)


func on_drift_chain_bank(banked_score: int) -> void:
	if banked_score > 0:
		_advance_event("drift_chain_bank", float(banked_score))


func on_prop_smashed() -> void:
	_advance_event("smash", 1.0)


func on_traffic_hit() -> void:
	_advance_event("traffic", 1.0)


func on_jump() -> void:
	_advance_event("jump", 1.0)


func on_run_score(score: int) -> void:
	for i in active_missions.size():
		if str(active_missions[i]["event"]) == "run_score":
			var target := float(active_missions[i]["target"])
			if float(score) > float(active_missions[i]["progress"]):
				active_missions[i]["progress"] = minf(float(score), target)
				if float(active_missions[i]["progress"]) >= target:
					_complete_at(i)
					return
				_mark_dirty(false)
				missions_changed.emit()


func on_heat_changed(heat_level: int) -> void:
	if heat_level > int(stats["max_heat_reached"]):
		stats["max_heat_reached"] = heat_level
		_mark_dirty(true)
	if heat_level >= 3:
		_try_unlock("sticker_wanted")


func on_heat3_time(delta: float) -> void:
	if delta <= 0.0:
		return
	stats["heat3_seconds"] = float(stats["heat3_seconds"]) + delta
	_advance_event("heat3_s", delta)
	if float(stats["heat3_seconds"]) >= 60.0:
		_try_unlock("smoke_outlaw_red")
	_mark_dirty(false)


func on_chase_evaded(evaded_heat: int) -> void:
	stats["total_escapes"] = int(stats["total_escapes"]) + 1
	if evaded_heat >= 2:
		_advance_event("evade_h2", 1.0)
		_try_unlock("paint_outlaw")
	if int(stats["total_escapes"]) >= 3:
		_try_unlock("bumper_ram")
	_mark_dirty(true)


func _advance_event(event_key: String, amount: float) -> void:
	var any_hit := false
	for i in range(active_missions.size() - 1, -1, -1):
		if str(active_missions[i]["event"]) != event_key:
			continue
		var target := float(active_missions[i]["target"])
		active_missions[i]["progress"] = minf(float(active_missions[i]["progress"]) + amount, target)
		any_hit = true
		if float(active_missions[i]["progress"]) >= target:
			_complete_at(i)
	if any_hit:
		_mark_dirty(false)
		missions_changed.emit()


func _complete_at(idx: int) -> void:
	if idx < 0 or idx >= active_missions.size():
		return
	var m := active_missions[idx]
	var title := str(m["title"])
	var reward := int(m["reward"])
	_recent_ids.append(str(m["id"]))
	if _recent_ids.size() > 3:
		_recent_ids.pop_front()
	active_missions.remove_at(idx)
	stats["missions_completed"] = int(stats["missions_completed"]) + 1
	_fill_slots()
	PlayerGarage.add_cash(reward)
	_check_outlaw_unlocks()
	_mark_dirty(true)
	mission_completed.emit(title, reward)
	missions_changed.emit()


func _check_outlaw_unlocks() -> void:
	if int(stats["max_heat_reached"]) >= 3:
		_try_unlock("sticker_wanted")
	if int(stats["missions_completed"]) >= 2:
		_try_unlock("tattoo_police_tape")
	if int(stats["total_escapes"]) >= 3:
		_try_unlock("bumper_ram")
	if float(stats["heat3_seconds"]) >= 60.0 or int(stats["missions_completed"]) >= 5:
		_try_unlock("smoke_outlaw_red")


func _try_unlock(item_id: String) -> void:
	if PlayerGarage.unlock_item(item_id):
		if not run_unlocks.has(item_id):
			run_unlocks.append(item_id)
		var item := CustomizationCatalog.get_item(item_id)
		outlaw_unlocked.emit(item_id, str(item.get("name", item_id)))


func get_nearest_locked_goal() -> Dictionary:
	var best_item: Dictionary = {}
	var best_cost := 999999
	for item in CustomizationCatalog.ITEMS:
		if str(item.get("unlock_source", "")) != "shop":
			continue
		var id := str(item["id"])
		if PlayerGarage.owns_item(id):
			continue
		var cost := int(item.get("cost", 0))
		if cost > 0 and cost < best_cost:
			best_cost = cost
			best_item = item
	if best_item.is_empty():
		return {}
	var remaining := maxi(best_cost - PlayerGarage.cash, 0)
	var ratio := clampf(float(PlayerGarage.cash) / float(best_cost), 0.0, 1.0)
	return {
		"name": str(best_item["name"]),
		"cost": best_cost,
		"remaining": remaining,
		"ratio": ratio,
	}


func get_outlaw_status() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in OUTLAW_IDS:
		var item := CustomizationCatalog.get_item(id)
		if item.is_empty():
			continue
		out.append({
			"id": id,
			"name": str(item["name"]),
			"hint": str(item.get("unlock_hint", "")),
			"owned": PlayerGarage.owns_item(id),
		})
	return out
