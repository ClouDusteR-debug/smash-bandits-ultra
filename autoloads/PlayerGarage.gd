extends Node

# Persistent "One Car, Every Mode" garage state saved to user://garage.json.
signal loadout_changed(equipped: Dictionary)
signal cash_changed(new_cash: int)
signal item_unlocked(item_id: String)
signal upgrades_changed(upgrades: Dictionary)

const SAVE_PATH := "user://garage.json"
const STICKER_SLOTS: Array[String] = ["hood", "left_door", "right_door", "roof", "rear_wing", "rear_glass"]
const UPGRADE_STATS: Array[String] = ["engine", "tires", "armor", "boost"]
const MAX_UPGRADE_LEVEL: int = 3

var cash: int = 0
var unlocked_items: Array[String] = []
var equipped: Dictionary = {}
var upgrades: Dictionary = {}
var missions_data: Dictionary = {}
var active_mode: ModeConfig = null


func _ready() -> void:
	_init_defaults()
	load_data()


func _init_defaults() -> void:
	cash = 0
	unlocked_items = CustomizationCatalog.get_starter_ids()
	equipped = {
		"car_id": "car_porsche_gt3",
		"paint_id": "paint_white",
		"finish_id": "finish_matte",
		"tattoo_id": "tattoo_none",
		"tattoo_color_hex": "#e8453c",
		"wing_id": "wing_none",
		"front_bumper_id": "bumper_stock",
		"exhaust_id": "exhaust_stock",
		"smoke_id": "smoke_white",
		"stickers": {
			"hood": "sticker_none",
			"left_door": "sticker_none",
			"right_door": "sticker_none",
			"roof": "sticker_none",
			"rear_wing": "sticker_none",
			"rear_glass": "sticker_none",
		},
	}
	upgrades = {
		"engine": 0,
		"tires": 0,
		"armor": 0,
		"boost": 0,
	}
	missions_data = {}


func load_data() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		save_data()
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not f:
		return
	var raw := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		_init_defaults()
		save_data()
		return
	var data: Dictionary = parsed
	cash = maxi(int(data.get("cash", 0)), 0)

	# Always ensure starter items remain unlocked.
	var starter_ids := CustomizationCatalog.get_starter_ids()
	unlocked_items.clear()
	for sid in starter_ids:
		unlocked_items.append(sid)
	var saved_unlocks: Variant = data.get("unlocked_items", [])
	if saved_unlocks is Array:
		for entry in saved_unlocks:
			var id := str(entry)
			if not unlocked_items.has(id) and CustomizationCatalog.get_item(id).size() > 0:
				unlocked_items.append(id)

	var saved_eq: Variant = data.get("equipped", {})
	if saved_eq is Dictionary:
		for k in ["car_id", "paint_id", "finish_id", "tattoo_id", "tattoo_color_hex", "wing_id", "front_bumper_id", "exhaust_id", "smoke_id"]:
			if saved_eq.has(k):
				equipped[k] = str(saved_eq[k])
		var saved_st: Variant = saved_eq.get("stickers", {})
		if saved_st is Dictionary:
			for slot in STICKER_SLOTS:
				if saved_st.has(slot):
					equipped["stickers"][slot] = str(saved_st[slot])

	var saved_up: Variant = data.get("upgrades", {})
	if saved_up is Dictionary:
		for stat in UPGRADE_STATS:
			upgrades[stat] = clampi(int(saved_up.get(stat, 0)), 0, MAX_UPGRADE_LEVEL)

	var saved_m: Variant = data.get("missions_data", {})
	if saved_m is Dictionary:
		missions_data = (saved_m as Dictionary).duplicate(true)


func save_missions_data(data: Dictionary) -> void:
	missions_data = data.duplicate(true)
	save_data()


func save_data() -> void:
	var payload := {
		"cash": cash,
		"unlocked_items": unlocked_items,
		"equipped": equipped,
		"upgrades": upgrades,
		"missions_data": missions_data,
	}
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if not f:
		push_warning("PlayerGarage: failed to open save file for writing: " + SAVE_PATH)
		return
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()


func owns_item(id: String) -> bool:
	return unlocked_items.has(id)


func unlock_item(id: String) -> bool:
	if id == "" or owns_item(id):
		return false
	if CustomizationCatalog.get_item(id).is_empty():
		return false
	unlocked_items.append(id)
	save_data()
	item_unlocked.emit(id)
	return true


func buy_item(id: String) -> bool:
	if owns_item(id):
		return true
	var item := CustomizationCatalog.get_item(id)
	if item.is_empty():
		return false
	if str(item.get("unlock_source", "shop")) != "shop":
		return false
	var cost := int(item.get("cost", 0))
	if cash < cost:
		return false
	cash -= cost
	unlocked_items.append(id)
	save_data()
	cash_changed.emit(cash)
	item_unlocked.emit(id)
	return true


func equip_item(slot: String, id: String) -> bool:
	if slot == "tattoo_color_hex":
		equipped["tattoo_color_hex"] = id
		save_data()
		loadout_changed.emit(equipped)
		return true
	if not owns_item(id):
		return false
	if STICKER_SLOTS.has(slot):
		equipped["stickers"][slot] = id
	elif equipped.has(slot):
		equipped[slot] = id
	else:
		return false
	save_data()
	loadout_changed.emit(equipped)
	return true


func get_upgrade_level(stat_name: String) -> int:
	return clampi(int(upgrades.get(stat_name, 0)), 0, MAX_UPGRADE_LEVEL)


func upgrade_stat(stat_name: String) -> bool:
	if not UPGRADE_STATS.has(stat_name):
		return false
	var lvl := get_upgrade_level(stat_name)
	if lvl >= MAX_UPGRADE_LEVEL:
		return false
	var cost := CustomizationCatalog.get_upgrade_cost(stat_name, lvl + 1)
	if cash < cost:
		return false
	cash -= cost
	upgrades[stat_name] = lvl + 1
	save_data()
	cash_changed.emit(cash)
	upgrades_changed.emit(upgrades)
	loadout_changed.emit(equipped)
	return true


func add_cash(amount: int) -> void:
	if amount <= 0:
		return
	cash += amount
	save_data()
	cash_changed.emit(cash)


func reset_to_starter() -> void:
	_init_defaults()
	save_data()
	cash_changed.emit(cash)
	upgrades_changed.emit(upgrades)
	loadout_changed.emit(equipped)
