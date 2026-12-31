extends Node

# Reads PlayerGarage loadout/upgrades and applies car model, paints, finishes, liveries,
# stickers, modular body parts, smoke color, and upgrade/ModeConfig multipliers live onto PlayerCar.
const PAINT_SHADER := preload("res://shaders/car_paint_livery.gdshader")
const DEFAULT_MODE := preload("res://data/modes/police_chase.tres")

@export var start_in_preview: bool = false
@export var mode_config: ModeConfig

var _car: RigidBody3D
var _visual_pivot: Node3D
var _car_model: Node3D
var _active_car_id: String = ""
var _paint_mat: ShaderMaterial
var _sockets: Dictionary = {}
var _sticker_nodes: Dictionary = {}
var _equipped_parts: Dictionary = {}
var _tex_cache: Dictionary = {}


func _ready() -> void:
	_car = get_parent() as RigidBody3D
	if not _car:
		return
	_visual_pivot = _car.get_node_or_null("VisualPivot") as Node3D
	if _visual_pivot:
		_car_model = _visual_pivot.get_node_or_null("PorscheModel") as Node3D
		_active_car_id = "car_porsche_gt3" if _car_model else ""
		_sockets = {
			"wing_id": _visual_pivot.get_node_or_null("WingSocket") as Node3D,
			"front_bumper_id": _visual_pivot.get_node_or_null("FrontBumperSocket") as Node3D,
			"rear_diffuser_id": _visual_pivot.get_node_or_null("RearDiffuserSocket") as Node3D,
			"hood_id": _visual_pivot.get_node_or_null("HoodSocket") as Node3D,
			"roof_id": _visual_pivot.get_node_or_null("RoofSocket") as Node3D,
			"exhaust_id": _visual_pivot.get_node_or_null("ExhaustSocket") as Node3D,
		}
		var stickers_root := _visual_pivot.get_node_or_null("Stickers") as Node3D
		if stickers_root:
			for slot in PlayerGarage.STICKER_SLOTS:
				_sticker_nodes[slot] = stickers_root.get_node_or_null("Sticker_" + slot) as Decal

	_paint_mat = ShaderMaterial.new()
	_paint_mat.shader = PAINT_SHADER
	if _car_model:
		var starter_meta := CustomizationCatalog.get_item("car_porsche_gt3")
		_style_car_meshes(_car_model, starter_meta)

	if not mode_config:
		mode_config = PlayerGarage.active_mode if PlayerGarage.active_mode else DEFAULT_MODE
	if start_in_preview:
		set_preview_mode(true)

	PlayerGarage.loadout_changed.connect(_on_loadout_changed)
	PlayerGarage.upgrades_changed.connect(_on_upgrades_changed)
	apply_loadout(PlayerGarage.equipped)
	apply_upgrades(PlayerGarage.upgrades)


func _process(_delta: float) -> void:
	if _paint_mat and _visual_pivot:
		_paint_mat.set_shader_parameter("car_world_to_local", _visual_pivot.global_transform.affine_inverse())


func _on_loadout_changed(eq: Dictionary) -> void:
	apply_loadout(eq)


func _on_upgrades_changed(up: Dictionary) -> void:
	apply_upgrades(up)


func apply_loadout(eq: Dictionary) -> void:
	# 0. Swap base car model dynamically if car_id changed.
	var want_car := str(eq.get("car_id", "car_porsche_gt3"))
	if want_car != _active_car_id:
		_swap_car_model(want_car)

	# 1. Paint + Finish + Full-body Tattoo (all via shader params — zero duplicate textures!).
	if _paint_mat:
		var paint := CustomizationCatalog.get_item(str(eq.get("paint_id", "paint_white")))
		var finish := CustomizationCatalog.get_item(str(eq.get("finish_id", "finish_matte")))
		var tattoo := CustomizationCatalog.get_item(str(eq.get("tattoo_id", "tattoo_none")))
		var p_col := Color.html(str(paint.get("color", "#f0f2f5")))
		var t_col := Color.html(str(eq.get("tattoo_color_hex", "#e8453c")))
		_paint_mat.set_shader_parameter("base_color", p_col)
		_paint_mat.set_shader_parameter("metallic_val", float(finish.get("metallic", 0.08)))
		_paint_mat.set_shader_parameter("roughness_val", float(finish.get("roughness", 0.72)))
		_paint_mat.set_shader_parameter("clearcoat_val", float(finish.get("clearcoat", 0.05)))
		_paint_mat.set_shader_parameter("tattoo_color", t_col)
		var tex_path := str(tattoo.get("texture", ""))
		var tex := _load_tex_cached(tex_path)
		if tex:
			_paint_mat.set_shader_parameter("tattoo_texture", tex)
			_paint_mat.set_shader_parameter("has_tattoo", 1.0)
		else:
			_paint_mat.set_shader_parameter("has_tattoo", 0.0)

	# 2. Modular body parts in sockets.
	for slot in ["wing_id", "front_bumper_id", "exhaust_id"]:
		_swap_part(slot, str(eq.get(slot, "")))

	# 3. Preset sticker decals (6 slots, albedo-only projecting ONLY onto layer 2 car body/glass!).
	var st_map: Dictionary = eq.get("stickers", {})
	for slot in PlayerGarage.STICKER_SLOTS:
		var dec: Decal = _sticker_nodes.get(slot)
		if not dec:
			continue
		var st_item := CustomizationCatalog.get_item(str(st_map.get(slot, "sticker_none")))
		var tex := _load_tex_cached(str(st_item.get("texture", "")))
		if tex:
			dec.texture_albedo = tex
			dec.visible = true
		else:
			dec.visible = false

	# 4. Rear tire drift smoke color.
	var smoke := CustomizationCatalog.get_item(str(eq.get("smoke_id", "smoke_white")))
	if _car and _car.has_method("set_smoke_color"):
		_car.set_smoke_color(Color.html(str(smoke.get("color", "#e4e6ea"))))


func _swap_car_model(car_id: String) -> void:
	if not _visual_pivot:
		return
	var meta := CustomizationCatalog.get_item(car_id)
	if meta.is_empty():
		meta = CustomizationCatalog.get_item("car_porsche_gt3")
		car_id = "car_porsche_gt3"
	var model_path := str(meta.get("model", ""))
	if model_path == "" or not ResourceLoader.exists(model_path):
		return
	var packed := load(model_path) as PackedScene
	if not packed:
		return

	# Cleanly remove old wheels (reparented under VisualPivot) + old car model.
	if _car and _car.has_method("clear_wheel_pivots"):
		_car.clear_wheel_pivots()
	if _car_model and is_instance_valid(_car_model):
		_car_model.free()

	var inst := packed.instantiate() as Node3D
	inst.name = "ActiveCarModel"
	_visual_pivot.add_child(inst)
	_car_model = inst
	_active_car_id = car_id

	if bool(meta.get("keep_native_xform", false)):
		inst.transform = Transform3D(Basis.IDENTITY.scaled(Vector3(100.0, 100.0, 100.0)), Vector3(0.0, -0.02, 0.0))
	else:
		_normalize_car_transform(inst, float(meta.get("target_length", 4.6)), float(meta.get("rot_y_deg", 0.0)))

	_style_car_meshes(inst, meta)

	# Pass fitted half-width/length to paint shader for symmetric livery projection.
	var fitted_bb := _compute_local_aabb(inst)
	var hw := maxf(fitted_bb.size.x * 0.5, 0.8)
	var hl := maxf(fitted_bb.size.z * 0.5, 1.8)
	_paint_mat.set_shader_parameter("body_half_w", hw)
	_paint_mat.set_shader_parameter("body_half_l", hl)
	_paint_mat.set_shader_parameter("car_world_to_local", _visual_pivot.global_transform.affine_inverse())

	if _car and _car.has_method("on_car_model_swapped"):
		_car.on_car_model_swapped(inst, meta.get("light_mats", []))


func _normalize_car_transform(inst: Node3D, target_length: float, rot_y_deg: float) -> void:
	inst.rotation = Vector3(0.0, deg_to_rad(rot_y_deg), 0.0)
	var bb := _compute_local_aabb(inst)
	if bb.size.length_squared() < 0.001:
		return
	# Auto-rotate 90° if model was authored sideways along X instead of Z.
	if bb.size.x > bb.size.z * 1.15:
		inst.rotation.y += PI * 0.5
		bb = _compute_local_aabb(inst)
	var max_horiz := maxf(bb.size.x, bb.size.z)
	var sc := target_length / maxf(max_horiz, 0.01)
	inst.scale = Vector3(sc, sc, sc)
	bb = _compute_local_aabb(inst)
	var center := bb.get_center()
	inst.position -= Vector3(center.x, bb.position.y, center.z)


func _compute_local_aabb(root: Node3D) -> AABB:
	var inv_piv := _visual_pivot.global_transform.affine_inverse()
	var merged := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh:
			var ma: AABB = n.mesh.get_aabb()
			var rel_xf: Transform3D = inv_piv * (n as Node3D).global_transform
			var t_aabb := rel_xf * ma
			if first:
				merged = t_aabb
				first = false
			else:
				merged = merged.merge(t_aabb)
		for ch in n.get_children():
			stack.append(ch)
	return merged


func _style_car_meshes(node: Node, meta: Dictionary) -> void:
	var paint_keys: Array = meta.get("paint_mats", [])
	var win_keys: Array = meta.get("window_mats", [])
	var light_keys: Array = meta.get("light_mats", [])
	var stack: Array[Node] = [node]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is MeshInstance3D and n.mesh:
			n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for si in n.mesh.get_surface_count():
				var mat: Material = n.get_active_material(si)
				if not (mat is StandardMaterial3D):
					continue
				var mn := mat.resource_name.to_lower()
				if _matches_key(mn, paint_keys):
					n.set_surface_override_material(si, _paint_mat)
					n.layers = 3
				elif _matches_key(mn, win_keys):
					var glass := StandardMaterial3D.new()
					glass.albedo_color = Color(0.03, 0.05, 0.09, 1.0)
					glass.roughness = 0.05
					glass.metallic = 0.35
					glass.clearcoat = 0.90
					glass.clearcoat_roughness = 0.04
					n.set_surface_override_material(si, glass)
					n.layers = 3
				elif _matches_key(mn, light_keys):
					var dup := mat.duplicate() as StandardMaterial3D
					dup.emission_enabled = true
					dup.emission = Color(1.0, 0.06, 0.04)
					dup.emission_energy_multiplier = 0.55
					n.set_surface_override_material(si, dup)
		for ch in n.get_children():
			stack.append(ch)


func _matches_key(mat_name: String, keys: Array) -> bool:
	for k in keys:
		var ks := str(k).to_lower()
		if mat_name == ks or (ks.length() > 5 and ks in mat_name):
			return true
	return false


func _swap_part(slot: String, item_id: String) -> void:
	var socket: Node3D = _sockets.get(slot)
	if not socket:
		return
	if _equipped_parts.get(slot, "") == item_id:
		return
	_equipped_parts[slot] = item_id
	for ch in socket.get_children():
		ch.queue_free()
	var item := CustomizationCatalog.get_item(item_id)
	var scene_path := str(item.get("scene", ""))
	if scene_path == "" or not ResourceLoader.exists(scene_path):
		return
	var packed := load(scene_path) as PackedScene
	if packed:
		var inst := packed.instantiate() as Node3D
		if slot == "wing_id":
			_enable_decal_layer_recursive(inst)
		socket.add_child(inst)


func _enable_decal_layer_recursive(node: Node) -> void:
	if node is MeshInstance3D:
		node.layers = 3
	for ch in node.get_children():
		_enable_decal_layer_recursive(ch)


func apply_upgrades(up: Dictionary) -> void:
	if not _car:
		return
	var eng_lvl := clampi(int(up.get("engine", 0)), 0, 3)
	var tire_lvl := clampi(int(up.get("tires", 0)), 0, 3)
	var armor_lvl := clampi(int(up.get("armor", 0)), 0, 3)
	var boost_lvl := clampi(int(up.get("boost", 0)), 0, 3)
	if _car.has_method("apply_garage_stats"):
		_car.apply_garage_stats(
			1.0 + eng_lvl * 0.08,
			1.0 + tire_lvl * 0.08,
			1.0 + boost_lvl * 0.12,
			maxf(1.0 - armor_lvl * 0.14, 0.50),
			mode_config
		)


func set_preview_mode(enabled: bool) -> void:
	if _car and _car.has_method("set_preview_mode"):
		_car.set_preview_mode(enabled)


func _load_tex_cached(path: String) -> Texture2D:
	if path == "" or not ResourceLoader.exists(path):
		return null
	if _tex_cache.has(path):
		return _tex_cache[path]
	var tex := load(path) as Texture2D
	if tex:
		_tex_cache[path] = tex
	return tex
