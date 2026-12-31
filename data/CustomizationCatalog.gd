class_name CustomizationCatalog
extends RefCounted

# Single data-driven catalog for paints, finishes, full-body tattoos (liveries),
# stickers, modular body parts, tire smoke colors, and performance upgrades.
const UPGRADE_COSTS: Dictionary = {
	"engine": [250, 650, 1400],
	"tires": [220, 600, 1300],
	"armor": [240, 620, 1350],
	"boost": [260, 700, 1500],
}

const UPGRADE_INFO: Dictionary = {
	"engine": {"name": "Engine", "desc": "+Acceleration & Top Speed", "per_level": "+8% power"},
	"tires": {"name": "Tires", "desc": "+Drift Grip & Smooth Control", "per_level": "+8% grip"},
	"armor": {"name": "Armor", "desc": "+Ram Damage Resistance", "per_level": "-14% damage"},
	"boost": {"name": "Boost", "desc": "+Drift Exit Turbo Thrust", "per_level": "+12% boost"},
}

const TATTOO_PALETTE: Array[String] = [
	"#ffffff", "#e8453c", "#f6a623", "#f7e03b", "#2cd46b", "#26b8ff", "#9b59ff", "#1c2026"
]

const ITEMS: Array[Dictionary] = [
	# --- Cars (6) ---
	{"id": "car_porsche_gt3", "name": "Porsche GT3", "category": "car", "cost": 0, "unlock_source": "starter", "unlock_hint": "", "color": "#4f555e",
		"model": "res://assets/porsche_gt3/scene.gltf", "keep_native_xform": true, "target_length": 4.76, "rot_y_deg": 0.0,
		"paint_mats": ["ext_carpaint_inst"], "window_mats": ["ext_windows", "ext_windows_0"], "light_mats": ["ext_emissive_light_rear", "ext_glass_emissive_rear"]},
	{"id": "car_ford_gt", "name": "Ford GT '06", "category": "car", "cost": 600, "unlock_source": "shop", "unlock_hint": "", "color": "#2892c9",
		"model": "res://assets/cars/ford_gt/scene.gltf", "keep_native_xform": false, "target_length": 4.68, "rot_y_deg": 0.0,
		"paint_mats": ["uv1ford_gtheritageedition_2005paint_material1"], "window_mats": ["uv1ford_gtheritageedition_2005window_material1"], "light_mats": ["red_glass"]},
	{"id": "car_audi_90_imsa", "name": "Audi 90 IMSA", "category": "car", "cost": 750, "unlock_source": "shop", "unlock_hint": "", "color": "#d8dde4",
		"model": "res://assets/cars/audi_90_imsa/scene.gltf", "keep_native_xform": false, "target_length": 4.58, "rot_y_deg": 0.0,
		"paint_mats": ["audi_90_paint.002"], "window_mats": ["generic_windows.002"], "light_mats": ["audi_90_taillights.002"]},
	{"id": "car_audi_r8_52", "name": "Audi R8 V10", "category": "car", "cost": 900, "unlock_source": "shop", "unlock_hint": "", "color": "#a6aab2",
		"model": "res://assets/cars/audi_r8_52/scene.gltf", "keep_native_xform": false, "target_length": 4.52, "rot_y_deg": 0.0,
		"paint_mats": ["body"], "window_mats": ["window"], "light_mats": ["tail_light_lod0"]},
	{"id": "car_audi_r8_lms", "name": "Audi R8 LMS", "category": "car", "cost": 1100, "unlock_source": "shop", "unlock_hint": "", "color": "#c9252d",
		"model": "res://assets/cars/audi_r8_lms/scene.gltf", "keep_native_xform": false, "target_length": 4.60, "rot_y_deg": 0.0,
		"paint_mats": ["body", "body_2"], "window_mats": ["window"], "light_mats": ["tail_light_lod0"]},
	{"id": "car_audi_quattro_s1", "name": "Quattro S1", "category": "car", "cost": 0, "unlock_source": "drift", "unlock_hint": "Earn in Drift Mode", "color": "#f0c419",
		"model": "res://assets/cars/audi_quattro_s1/scene.gltf", "keep_native_xform": false, "target_length": 4.35, "rot_y_deg": 0.0,
		"paint_mats": ["body", "body_2"], "window_mats": ["window"], "light_mats": ["tail_light_lod0"]},

	# --- Paints (8) ---
	{"id": "paint_white", "name": "Clean White", "category": "paint", "cost": 0, "unlock_source": "starter", "unlock_hint": "", "color": "#f0f2f5"},
	{"id": "paint_gray", "name": "Asphalt Gray", "category": "paint", "cost": 0, "unlock_source": "starter", "unlock_hint": "", "color": "#4f555e"},
	{"id": "paint_crimson", "name": "Crimson Red", "category": "paint", "cost": 220, "unlock_source": "shop", "unlock_hint": "", "color": "#c9252d"},
	{"id": "paint_cobalt", "name": "Electric Cobalt", "category": "paint", "cost": 260, "unlock_source": "shop", "unlock_hint": "", "color": "#1a68e0"},
	{"id": "paint_amber", "name": "Sunset Amber", "category": "paint", "cost": 300, "unlock_source": "shop", "unlock_hint": "", "color": "#e8841e"},
	{"id": "paint_emerald", "name": "Midnight Emerald", "category": "paint", "cost": 340, "unlock_source": "shop", "unlock_hint": "", "color": "#0f6e52"},
	{"id": "paint_outlaw", "name": "Outlaw Matte Black", "category": "paint", "cost": 0, "unlock_source": "police_chase", "unlock_hint": "Escape a Heat 2+ chase", "color": "#14161a"},
	{"id": "paint_gold", "name": "Champion Gold", "category": "paint", "cost": 0, "unlock_source": "car_football", "unlock_hint": "Win in Car Football", "color": "#e8b931"},

	# --- Finishes (4) ---
	{"id": "finish_matte", "name": "Matte", "category": "finish", "cost": 0, "unlock_source": "starter", "unlock_hint": "", "metallic": 0.08, "roughness": 0.72, "clearcoat": 0.05},
	{"id": "finish_gloss", "name": "Gloss", "category": "finish", "cost": 180, "unlock_source": "shop", "unlock_hint": "", "metallic": 0.18, "roughness": 0.24, "clearcoat": 0.55},
	{"id": "finish_metallic", "name": "Metallic", "category": "finish", "cost": 320, "unlock_source": "shop", "unlock_hint": "", "metallic": 0.72, "roughness": 0.28, "clearcoat": 0.65},
	{"id": "finish_chrome", "name": "Pearl Chrome", "category": "finish", "cost": 550, "unlock_source": "shop", "unlock_hint": "", "metallic": 0.96, "roughness": 0.10, "clearcoat": 0.95},

	# --- Car Tattoos / Full-Body Liveries (5) ---
	{"id": "tattoo_none", "name": "None", "category": "tattoo", "cost": 0, "unlock_source": "starter", "unlock_hint": "", "texture": ""},
	{"id": "tattoo_stripes", "name": "Twin Stripes", "category": "tattoo", "cost": 260, "unlock_source": "shop", "unlock_hint": "", "texture": "res://assets/textures/liveries/twin_racing_stripes.png"},
	{"id": "tattoo_flames", "name": "Tribal Flames", "category": "tattoo", "cost": 380, "unlock_source": "shop", "unlock_hint": "", "texture": "res://assets/textures/liveries/tribal_flames.png"},
	{"id": "tattoo_police_tape", "name": "Police Tape", "category": "tattoo", "cost": 0, "unlock_source": "police_chase", "unlock_hint": "Complete 2 Police Chase missions", "texture": "res://assets/textures/liveries/police_tape_livery.png"},
	{"id": "tattoo_cyber", "name": "Cyber Lines", "category": "tattoo", "cost": 0, "unlock_source": "drift", "unlock_hint": "Earn in Drift Mode", "texture": "res://assets/textures/liveries/hazard_cyber_lines.png"},

	# --- Stickers (5) ---
	{"id": "sticker_none", "name": "None", "category": "sticker", "cost": 0, "unlock_source": "starter", "unlock_hint": "", "texture": ""},
	{"id": "sticker_star", "name": "Star Badge", "category": "sticker", "cost": 120, "unlock_source": "shop", "unlock_hint": "", "texture": "res://assets/textures/stickers/star_badge.png"},
	{"id": "sticker_bolt", "name": "Bolt Emblem", "category": "sticker", "cost": 150, "unlock_source": "shop", "unlock_hint": "", "texture": "res://assets/textures/stickers/bolt_emblem.png"},
	{"id": "sticker_07", "name": "Number 07", "category": "sticker", "cost": 180, "unlock_source": "shop", "unlock_hint": "", "texture": "res://assets/textures/stickers/number_07.png"},
	{"id": "sticker_wanted", "name": "Wanted Tag", "category": "sticker", "cost": 0, "unlock_source": "police_chase", "unlock_hint": "Reach Heat 3 in Police Chase", "texture": "res://assets/textures/stickers/wanted_tag.png"},

	# --- Wings (4) ---
	{"id": "wing_none", "name": "None", "category": "wing", "cost": 0, "unlock_source": "starter", "unlock_hint": "", "scene": ""},
	{"id": "wing_lip", "name": "Street Lip", "category": "wing", "cost": 260, "unlock_source": "shop", "unlock_hint": "", "scene": "res://scenes/car_parts/WingStreetLip.tscn"},
	{"id": "wing_twin_gt", "name": "Twin-Blade GT", "category": "wing", "cost": 480, "unlock_source": "shop", "unlock_hint": "", "scene": "res://scenes/car_parts/WingTwinBladeGT.tscn"},
	{"id": "wing_drift", "name": "Tall Drift Wing", "category": "wing", "cost": 0, "unlock_source": "drift", "unlock_hint": "Earn in Drift Mode", "scene": "res://scenes/car_parts/WingTallDrift.tscn"},

	# --- Front Bumpers (3) ---
	{"id": "bumper_stock", "name": "Stock Clean", "category": "front_bumper", "cost": 0, "unlock_source": "starter", "unlock_hint": "", "scene": ""},
	{"id": "bumper_splitter", "name": "Aero Splitter", "category": "front_bumper", "cost": 290, "unlock_source": "shop", "unlock_hint": "", "scene": "res://scenes/car_parts/BumperAeroSplitter.tscn"},
	{"id": "bumper_ram", "name": "Steel Ram Bar", "category": "front_bumper", "cost": 0, "unlock_source": "police_chase", "unlock_hint": "Evade 3 chases total", "scene": "res://scenes/car_parts/BumperSteelRamBar.tscn"},

	# --- Exhausts (3) ---
	{"id": "exhaust_stock", "name": "Single Stock", "category": "exhaust", "cost": 0, "unlock_source": "starter", "unlock_hint": "", "scene": ""},
	{"id": "exhaust_dual", "name": "Dual Chrome", "category": "exhaust", "cost": 240, "unlock_source": "shop", "unlock_hint": "", "scene": "res://scenes/car_parts/ExhaustDualChrome.tscn"},
	{"id": "exhaust_quad", "name": "Quad Race", "category": "exhaust", "cost": 420, "unlock_source": "shop", "unlock_hint": "", "scene": "res://scenes/car_parts/ExhaustQuadRace.tscn"},

	# --- Tire Smoke Colors (5) ---
	{"id": "smoke_white", "name": "Classic White", "category": "smoke", "cost": 0, "unlock_source": "starter", "unlock_hint": "", "color": "#e4e6ea"},
	{"id": "smoke_red", "name": "Crimson Red", "category": "smoke", "cost": 200, "unlock_source": "shop", "unlock_hint": "", "color": "#ff3838"},
	{"id": "smoke_cyan", "name": "Neon Cyan", "category": "smoke", "cost": 240, "unlock_source": "shop", "unlock_hint": "", "color": "#26e8ff"},
	{"id": "smoke_gold", "name": "Gold Sparks", "category": "smoke", "cost": 320, "unlock_source": "shop", "unlock_hint": "", "color": "#ffcc2e"},
	{"id": "smoke_outlaw_red", "name": "Outlaw Ember", "category": "smoke", "cost": 0, "unlock_source": "police_chase", "unlock_hint": "60s at Heat 3+ or 5 missions", "color": "#cc1418"},
]

const MODE_CARDS: Array[Dictionary] = [
	{"id": "police_chase", "name": "Police Chase", "active": true, "scene": "res://world.tscn", "badge": "LIVE", "pack": "Outlaw Pack (5 unlocks)"},
	{"id": "drift", "name": "Drift Mode", "active": true, "scene": "res://scenes/DriftMode.tscn", "badge": "NEW", "pack": "Cyber Lines & Drift Wing"},
	{"id": "coastal_drift", "name": "Coastal Drift", "active": true, "scene": "res://scenes/coastal_city/coastal_drift_metropolis.tscn", "badge": "METROPOLIS", "pack": "Coastal Drift Metropolis"},
	{"id": "racing", "name": "Racing Mode", "active": false, "scene": "", "badge": "Coming Soon", "pack": "Track Aero Pack"},
	{"id": "car_fight", "name": "Car Fight", "active": false, "scene": "", "badge": "Coming Soon", "pack": "Armor Spike Pack"},
	{"id": "car_football", "name": "Car Football", "active": false, "scene": "", "badge": "Coming Soon", "pack": "Champion Gold Pack"},
]

const MISSION_TEASERS: Array[Dictionary] = [
	{"title": "Street Stylist", "desc": "Equip a Wing & escape Heat 2", "reward": "$350"},
	{"title": "Sideways Legend", "desc": "Score a 2,500 drift chain (Drift Mode)", "reward": "Cyber Lines"},
	{"title": "Iron Bumper", "desc": "Smash 20 props in one Police Chase", "reward": "Steel Ram Bar"},
	{"title": "Striker", "desc": "Win 3 matches in Car Football", "reward": "Champion Gold"},
]


static func get_item(id: String) -> Dictionary:
	for item in ITEMS:
		if item["id"] == id:
			return item
	return {}


static func get_by_category(cat: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for item in ITEMS:
		if item["category"] == cat:
			out.append(item)
	return out


static func get_starter_ids() -> Array[String]:
	var out: Array[String] = []
	for item in ITEMS:
		if item["unlock_source"] == "starter":
			out.append(item["id"])
	return out


static func get_upgrade_cost(stat_name: String, next_level: int) -> int:
	if not UPGRADE_COSTS.has(stat_name):
		return 99999
	var arr: Array = UPGRADE_COSTS[stat_name]
	var idx := next_level - 1
	if idx < 0 or idx >= arr.size():
		return 99999
	return int(arr[idx])
