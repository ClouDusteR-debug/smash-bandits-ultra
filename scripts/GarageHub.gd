extends Node3D

# 3D "One Car, Every Mode" Garage Hub:
# - Sunlit minimalist turntable stage + single DirectionalLight3D + low-poly skyline
# - One-thumb orbit camera with smart focus presets per customization category
# - Translucent dark-glass bottom UI: PLAY / GARAGE / MISSIONS + live preview drawer.
const PLAYER_CAR_SCENE := preload("res://PlayerCar.tscn")
const POLICE_CHASE_MODE := preload("res://data/modes/police_chase.tres")
const DRIFT_MODE_CONFIG := preload("res://data/modes/drift_mode.tres")
const COASTAL_DRIFT_MODE := preload("res://data/modes/coastal_drift_metropolis.tres")

const CATEGORIES: Array[Dictionary] = [
	{"id": "car", "label": "Cars", "slot": "car_id"},
	{"id": "paint", "label": "Paint", "slot": "paint_id"},
	{"id": "finish", "label": "Finish", "slot": "finish_id"},
	{"id": "tattoo", "label": "Tattoo", "slot": "tattoo_id"},
	{"id": "sticker", "label": "Stickers", "slot": "hood"},
	{"id": "wing", "label": "Wing", "slot": "wing_id"},
	{"id": "front_bumper", "label": "Bumper", "slot": "front_bumper_id"},
	{"id": "exhaust", "label": "Exhaust", "slot": "exhaust_id"},
	{"id": "smoke", "label": "Smoke", "slot": "smoke_id"},
	{"id": "upgrades", "label": "Upgrades", "slot": ""},
]

const STICKER_LABELS: Dictionary = {
	"hood": "Hood",
	"left_door": "L-Door",
	"right_door": "R-Door",
	"roof": "Roof",
	"rear_wing": "Wing",
	"rear_glass": "Glass",
}

var _car: RigidBody3D
var _assembler: Node
var _cam: Camera3D
var _orbit_yaw: float = 0.64
var _orbit_pitch: float = 0.26
var _orbit_dist: float = 9.5
var _target_yaw: float = 0.64
var _target_pitch: float = 0.26
var _target_dist: float = 9.5
var _focus_pos: Vector3 = Vector3(0.0, 0.58, 0.0)
var _target_focus: Vector3 = Vector3(0.0, 0.58, 0.0)
var _dragging: bool = false
var _last_touch_pos: Vector2 = Vector2.ZERO
var _idle_timer: float = 0.0

var _cash_label: Label
var _home_dock: HBoxContainer
var _play_sheet: PanelContainer
var _garage_sheet: PanelContainer
var _missions_sheet: PanelContainer
var _missions_list: VBoxContainer
var _cat_row: HBoxContainer
var _sub_scroll: ScrollContainer
var _sub_row: HBoxContainer
var _items_row: HBoxContainer
var _action_btn: Button
var _preview_hint: Label

var _active_cat: String = "car"
var _active_sticker_slot: String = "hood"
var _selected_item_id: String = ""
var _sheet_open: String = "" # "", "play", "garage", "missions"


func _ready() -> void:
	_build_stage()
	_spawn_preview_car()
	_build_camera()
	_build_ui()
	PlayerGarage.cash_changed.connect(_on_cash_changed)
	MissionManager.missions_changed.connect(_rebuild_missions_content)
	_on_cash_changed(PlayerGarage.cash)


func _exit_tree() -> void:
	if MissionManager.missions_changed.is_connected(_rebuild_missions_content):
		MissionManager.missions_changed.disconnect(_rebuild_missions_content)


func _safe_top_pad() -> int:
	var win_sz := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if win_sz.y > 0 and safe.size.y > 0:
		var vp_h := get_viewport().get_visible_rect().size.y
		return maxi(int(float(safe.position.y) * (vp_h / float(win_sz.y))) + 8, 18)
	return 18


func _build_stage() -> void:
	# Textured rooftop concrete pad floor (1-sample world-UV, zero shadow acne).
	var floor_mi := MeshInstance3D.new()
	var floor_m := CylinderMesh.new()
	floor_m.top_radius = 48.0
	floor_m.bottom_radius = 48.0
	floor_m.height = 0.5
	floor_m.radial_segments = 32
	var floor_sh := Shader.new()
	floor_sh.code = """
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec3 tint : source_color = vec3(1.0);
uniform float uv_scale = 0.12;
uniform float rough_val = 0.85;
uniform float metal_val = 0.0;
varying vec3 v_wp;
varying vec3 v_wn;
void vertex() {
	v_wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_wn = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}
void fragment() {
	vec3 an = abs(v_wn);
	vec2 uv = an.y > 0.5 ? v_wp.xz : (an.x > 0.5 ? vec2(v_wp.z, -v_wp.y) : vec2(v_wp.x, -v_wp.y));
	ALBEDO = texture(albedo_tex, uv * uv_scale).rgb * tint;
	ROUGHNESS = rough_val;
	METALLIC = metal_val;
}
"""
	var floor_mat := ShaderMaterial.new()
	floor_mat.shader = floor_sh
	if ResourceLoader.exists("res://assets/textures/city/sidewalk_concrete.png"):
		floor_mat.set_shader_parameter("albedo_tex", load("res://assets/textures/city/sidewalk_concrete.png"))
	floor_mat.set_shader_parameter("tint", Vector3(0.28, 0.30, 0.34))
	floor_mat.set_shader_parameter("uv_scale", 0.18)
	floor_mat.set_shader_parameter("rough_val", 0.84)
	floor_m.material = floor_mat
	floor_mi.mesh = floor_m
	floor_mi.position = Vector3(0.0, -0.35, 0.0)
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(floor_mi)

	# Rooftop parapet rim border around the showroom deck.
	var para_mi := MeshInstance3D.new()
	var para_m := TorusMesh.new()
	para_m.inner_radius = 24.0
	para_m.outer_radius = 25.0
	para_m.rings = 48
	para_m.ring_segments = 6
	var para_mat := StandardMaterial3D.new()
	para_mat.albedo_color = Color(0.18, 0.20, 0.24)
	para_mat.roughness = 0.88
	para_m.material = para_mat
	para_mi.mesh = para_m
	para_mi.position = Vector3(0.0, 0.42, 0.0)
	para_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(para_mi)

	# Showcase turntable disc
	var table_mi := MeshInstance3D.new()
	var table_m := CylinderMesh.new()
	table_m.top_radius = 3.9
	table_m.bottom_radius = 4.1
	table_m.height = 0.22
	table_m.radial_segments = 48
	var table_mat := StandardMaterial3D.new()
	table_mat.albedo_color = Color(0.09, 0.10, 0.13)
	table_mat.roughness = 0.36
	table_mat.metallic = 0.42
	table_m.material = table_mat
	table_mi.mesh = table_m
	table_mi.position = Vector3(0.0, -0.11, 0.0)
	table_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(table_mi)

	# Subtle inner accent ring on the turntable surface
	var inner_ring := MeshInstance3D.new()
	var inner_m := TorusMesh.new()
	inner_m.inner_radius = 2.90
	inner_m.outer_radius = 2.96
	inner_m.rings = 40
	inner_m.ring_segments = 6
	var inner_mat := StandardMaterial3D.new()
	inner_mat.albedo_color = Color(0.32, 0.36, 0.44)
	inner_mat.roughness = 0.35
	inner_mat.metallic = 0.7
	inner_m.material = inner_mat
	inner_ring.mesh = inner_m
	inner_ring.position = Vector3(0.0, 0.005, 0.0)
	inner_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(inner_ring)

	# Subtle warm amber outer rim ring (emissive — zero dynamic OmniLights!)
	var rim_mi := MeshInstance3D.new()
	var rim_m := TorusMesh.new()
	rim_m.inner_radius = 3.88
	rim_m.outer_radius = 3.98
	rim_m.rings = 48
	rim_m.ring_segments = 8
	var rim_mat := StandardMaterial3D.new()
	rim_mat.albedo_color = Color(0.95, 0.58, 0.22)
	rim_mat.emission_enabled = true
	rim_mat.emission = Color(0.95, 0.52, 0.16)
	rim_mat.emission_energy_multiplier = 1.15
	rim_m.material = rim_mat
	rim_mi.mesh = rim_m
	rim_mi.position = Vector3(0.0, 0.01, 0.0)
	rim_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rim_mi)

	# Batched distant WINDOWED skyline skyscrapers + rooftop caps (2 draw calls total!).
	var rng := RandomNumberGenerator.new()
	rng.seed = 4021
	var sky_mm := MultiMesh.new()
	var roof_mm := MultiMesh.new()
	sky_mm.transform_format = MultiMesh.TRANSFORM_3D
	roof_mm.transform_format = MultiMesh.TRANSFORM_3D
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE
	sky_mm.mesh = bm
	roof_mm.mesh = bm
	var b_count := 30
	sky_mm.instance_count = b_count
	roof_mm.instance_count = b_count
	for i in b_count:
		var ang := (float(i) / b_count) * TAU + rng.randf_range(-0.06, 0.06)
		var dist := rng.randf_range(44.0, 68.0)
		var w := rng.randf_range(7.0, 14.0)
		var h := rng.randf_range(16.0, 48.0)
		var pos := Vector3(cos(ang) * dist, h * 0.5 - 6.0, sin(ang) * dist)
		var b_rot := Basis.from_euler(Vector3(0.0, -ang, 0.0))
		sky_mm.set_instance_transform(i, Transform3D(b_rot.scaled_local(Vector3(w, h, w * 0.85)), pos))
		roof_mm.set_instance_transform(i, Transform3D(b_rot.scaled_local(Vector3(w + 0.5, 0.8, w * 0.85 + 0.5)), Vector3(pos.x, h - 5.6, pos.z)))
	var sky_mmi := MultiMeshInstance3D.new()
	sky_mmi.multimesh = sky_mm
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = floor_sh
	if ResourceLoader.exists("res://assets/textures/city/building_downtown_atlas.png"):
		sky_mat.set_shader_parameter("albedo_tex", load("res://assets/textures/city/building_downtown_atlas.png"))
	sky_mat.set_shader_parameter("tint", Vector3(0.56, 0.62, 0.76))
	sky_mat.set_shader_parameter("uv_scale", 0.07)
	sky_mat.set_shader_parameter("rough_val", 0.38)
	sky_mat.set_shader_parameter("metal_val", 0.25)
	sky_mmi.material_override = sky_mat
	sky_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(sky_mmi)

	var roof_mmi := MultiMeshInstance3D.new()
	roof_mmi.multimesh = roof_mm
	var roof_mat := StandardMaterial3D.new()
	roof_mat.albedo_color = Color(0.26, 0.28, 0.32)
	roof_mat.roughness = 0.88
	roof_mmi.material_override = roof_mat
	roof_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(roof_mmi)


func _spawn_preview_car() -> void:
	_car = PLAYER_CAR_SCENE.instantiate() as RigidBody3D
	_car.position = Vector3(0.0, 0.02, 0.0)
	_assembler = _car.get_node_or_null("CarVisualAssembler")
	if _assembler:
		_assembler.set("start_in_preview", true)
	add_child(_car)
	if _assembler and _assembler.has_method("set_preview_mode"):
		_assembler.set_preview_mode(true)


func _build_camera() -> void:
	_cam = Camera3D.new()
	_cam.current = true
	_cam.fov = 44.0
	_cam.far = 180.0
	add_child(_cam)
	_update_camera_transform()


func _process(delta: float) -> void:
	if not _dragging:
		_idle_timer += delta
		if _idle_timer > 2.5 and _sheet_open == "":
			_target_yaw += delta * 0.20
	else:
		_idle_timer = 0.0

	_orbit_yaw = lerp_angle(_orbit_yaw, _target_yaw, clampf(8.0 * delta, 0.0, 1.0))
	_orbit_pitch = lerpf(_orbit_pitch, _target_pitch, clampf(8.0 * delta, 0.0, 1.0))
	_orbit_dist = lerpf(_orbit_dist, _target_dist, clampf(6.0 * delta, 0.0, 1.0))
	_focus_pos = _focus_pos.lerp(_target_focus, clampf(6.0 * delta, 0.0, 1.0))
	_update_camera_transform()


func _update_camera_transform() -> void:
	if not _cam:
		return
	var offset := Vector3(
		sin(_orbit_yaw) * cos(_orbit_pitch),
		sin(_orbit_pitch),
		cos(_orbit_yaw) * cos(_orbit_pitch)
	) * _orbit_dist
	_cam.global_position = _focus_pos + offset
	_cam.look_at(_focus_pos, Vector3.UP)


func _input(event: InputEvent) -> void:
	# Allow one-thumb orbiting above the active bottom UI sheet.
	var vh := get_viewport().get_visible_rect().size.y
	var block_y := vh - (390.0 if _sheet_open != "" else 130.0)
	if event is InputEventScreenTouch:
		if event.pressed and event.position.y > 88.0 and event.position.y < block_y:
			_dragging = true
			_last_touch_pos = event.position
			_idle_timer = 0.0
		elif not event.pressed:
			_dragging = false
	elif event is InputEventScreenDrag and _dragging:
		var d: Vector2 = event.position - _last_touch_pos
		_last_touch_pos = event.position
		_target_yaw -= d.x * 0.0085
		_target_pitch = clampf(_target_pitch + d.y * 0.0055, 0.08, 0.92)


func _build_ui() -> void:
	var cl := CanvasLayer.new()
	cl.layer = 5
	add_child(cl)

	# Top bar: Title pill + Persistent cash badge
	var top := MarginContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.add_theme_constant_override("margin_left", 18)
	top.add_theme_constant_override("margin_right", 18)
	top.add_theme_constant_override("margin_top", _safe_top_pad())
	cl.add_child(top)

	var top_row := HBoxContainer.new()
	top.add_child(top_row)

	var title_box := PanelContainer.new()
	title_box.add_theme_stylebox_override("panel", _glass_style(Color(0.08, 0.10, 0.14, 0.78), 14))
	top_row.add_child(title_box)
	var title_v := VBoxContainer.new()
	title_v.add_theme_constant_override("separation", 0)
	title_box.add_child(title_v)
	title_v.add_child(_lbl("SMASH HUB", 22, Color.WHITE))
	title_v.add_child(_lbl("ONE CAR • EVERY MODE", 11, Color(1.0, 0.72, 0.28)))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.add_child(spacer)

	var cash_box := PanelContainer.new()
	cash_box.add_theme_stylebox_override("panel", _glass_style(Color(0.08, 0.10, 0.14, 0.84), 14, Color(1.0, 0.82, 0.24, 0.45)))
	top_row.add_child(cash_box)
	_cash_label = _lbl("$0", 24, Color(1.0, 0.88, 0.26))
	cash_box.add_child(_cash_label)

	# Bottom Home Dock (3 big thumb-reachable buttons)
	_home_dock = HBoxContainer.new()
	_home_dock.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_home_dock.offset_left = 18
	_home_dock.offset_right = -18
	_home_dock.offset_top = -98
	_home_dock.offset_bottom = -24
	_home_dock.add_theme_constant_override("separation", 10)
	cl.add_child(_home_dock)

	_home_dock.add_child(_big_dock_btn("GARAGE", Color(0.14, 0.18, 0.26, 0.90), func(): _open_sheet("garage")))
	_home_dock.add_child(_big_dock_btn("PLAY", Color(0.95, 0.56, 0.12, 0.96), func(): _open_sheet("play")))
	_home_dock.add_child(_big_dock_btn("MISSIONS", Color(0.14, 0.18, 0.26, 0.90), func(): _open_sheet("missions")))

	_build_play_sheet(cl)
	_build_garage_sheet(cl)
	_build_missions_sheet(cl)


func _build_play_sheet(cl: CanvasLayer) -> void:
	_play_sheet = _make_bottom_sheet(cl, 360)
	var v := _play_sheet.get_child(0) as VBoxContainer
	v.add_child(_sheet_header("SELECT MODE"))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)

	for m in CustomizationCatalog.MODE_CARDS:
		var card := PanelContainer.new()
		var is_active: bool = m["active"]
		card.add_theme_stylebox_override("panel", _glass_style(
			Color(0.22, 0.16, 0.08, 0.92) if is_active else Color(0.10, 0.12, 0.16, 0.85),
			12,
			Color(1.0, 0.65, 0.18, 0.85) if is_active else Color(1, 1, 1, 0.15)
		))
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_child(_lbl(str(m["name"]), 18, Color.WHITE if is_active else Color(0.75, 0.78, 0.84)))
		info.add_child(_lbl("Unlock Pack: " + str(m["pack"]), 12, Color(1.0, 0.76, 0.36) if is_active else Color(0.58, 0.62, 0.70)))
		row.add_child(info)
		if is_active:
			var go := Button.new()
			go.text = "PLAY"
			go.custom_minimum_size = Vector2(96, 46)
			go.add_theme_stylebox_override("normal", _glass_style(Color(0.95, 0.56, 0.12), 10))
			go.pressed.connect(func(mi = m):
				var mode_cfg: ModeConfig
				if str(mi["id"]) == "police_chase":
					mode_cfg = POLICE_CHASE_MODE
				elif str(mi["id"]) == "drift":
					mode_cfg = DRIFT_MODE_CONFIG
				elif str(mi["id"]) == "coastal_drift":
					mode_cfg = COASTAL_DRIFT_MODE
				else:
					mode_cfg = POLICE_CHASE_MODE
				PlayerGarage.active_mode = mode_cfg
				get_tree().change_scene_to_file(str(mi["scene"]))
			)
			row.add_child(go)
		else:
			row.add_child(_lbl("Soon", 13, Color(0.58, 0.62, 0.70)))
		list.add_child(card)


func _build_garage_sheet(cl: CanvasLayer) -> void:
	_garage_sheet = _make_bottom_sheet(cl, 360)
	var v := _garage_sheet.get_child(0) as VBoxContainer
	v.add_child(_sheet_header("GARAGE"))

	# Scrollable category pills
	var cat_scroll := ScrollContainer.new()
	cat_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	cat_scroll.custom_minimum_size = Vector2(0, 44)
	v.add_child(cat_scroll)
	_cat_row = HBoxContainer.new()
	_cat_row.add_theme_constant_override("separation", 6)
	cat_scroll.add_child(_cat_row)
	for cat in CATEGORIES:
		var cid: String = cat["id"]
		var btn := Button.new()
		btn.text = str(cat["label"])
		btn.custom_minimum_size = Vector2(84, 38)
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_stylebox_override("normal", _glass_style(Color(0.14, 0.17, 0.23), 10))
		btn.pressed.connect(func(): _select_category(cid))
		_cat_row.add_child(btn)

	# Sub-row (sticker slots OR tattoo color palette; hidden on other categories!)
	_sub_scroll = ScrollContainer.new()
	_sub_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_sub_scroll.custom_minimum_size = Vector2(0, 38)
	_sub_scroll.visible = false
	v.add_child(_sub_scroll)
	_sub_row = HBoxContainer.new()
	_sub_row.add_theme_constant_override("separation", 6)
	_sub_scroll.add_child(_sub_row)

	# Horizontal item swatches/cards
	var items_scroll := ScrollContainer.new()
	items_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	items_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	items_scroll.custom_minimum_size = Vector2(0, 92)
	v.add_child(items_scroll)
	_items_row = HBoxContainer.new()
	_items_row.add_theme_constant_override("separation", 8)
	items_scroll.add_child(_items_row)

	_preview_hint = _lbl("", 13, Color(0.82, 0.86, 0.92))
	_preview_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_preview_hint)

	_action_btn = Button.new()
	_action_btn.text = "EQUIPPED"
	_action_btn.custom_minimum_size = Vector2(0, 52)
	_action_btn.focus_mode = Control.FOCUS_NONE
	_action_btn.add_theme_font_size_override("font_size", 18)
	_action_btn.add_theme_stylebox_override("normal", _glass_style(Color(0.95, 0.56, 0.12), 12))
	_action_btn.add_theme_stylebox_override("hover", _glass_style(Color(1.0, 0.64, 0.20), 12))
	_action_btn.add_theme_stylebox_override("disabled", _glass_style(Color(0.18, 0.21, 0.27, 0.92), 12, Color(1, 1, 1, 0.16)))
	_action_btn.add_theme_color_override("font_color", Color.WHITE)
	_action_btn.add_theme_color_override("font_disabled_color", Color(0.82, 0.85, 0.90))
	_action_btn.pressed.connect(_on_action_pressed)
	v.add_child(_action_btn)


func _build_missions_sheet(cl: CanvasLayer) -> void:
	_missions_sheet = _make_bottom_sheet(cl, 410)
	var v := _missions_sheet.get_child(0) as VBoxContainer
	v.add_child(_sheet_header("POLICE CHASE MISSIONS"))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_missions_list = VBoxContainer.new()
	_missions_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_missions_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_missions_list)
	_rebuild_missions_content()


func _rebuild_missions_content() -> void:
	if not _missions_list:
		return
	for ch in _missions_list.get_children():
		ch.queue_free()

	# Live 3 active rotating missions
	for m in MissionManager.active_missions:
		var card := PanelContainer.new()
		card.add_theme_stylebox_override("panel", _glass_style(Color(0.11, 0.14, 0.19, 0.90), 10, Color(1, 1, 1, 0.14)))
		var mv := VBoxContainer.new()
		mv.add_theme_constant_override("separation", 4)
		card.add_child(mv)
		var row := HBoxContainer.new()
		mv.add_child(row)
		var t := _lbl(str(m["title"]), 14, Color.WHITE)
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(t)
		row.add_child(_lbl("+$%d" % int(m["reward"]), 14, Color(1.0, 0.84, 0.28)))
		var prog := int(floor(float(m["progress"])))
		var tgt := int(m["target"])
		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = float(maxi(tgt, 1))
		bar.value = float(prog)
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 9)
		bar.add_theme_stylebox_override("background", _glass_style(Color(0.06, 0.08, 0.11), 4))
		bar.add_theme_stylebox_override("fill", _glass_style(Color(0.95, 0.60, 0.16), 4))
		mv.add_child(bar)
		mv.add_child(_lbl("%d / %d" % [prog, tgt], 11, Color(0.68, 0.76, 0.86)))
		_missions_list.add_child(card)

	# Outlaw Mastery Stats + 5 exclusive unlocks
	var st: Dictionary = MissionManager.stats
	_missions_list.add_child(_lbl(
		"MASTERY  •  Escapes: %d   Missions: %d   Heat 3+: %ds" % [int(st["total_escapes"]), int(st["missions_completed"]), int(floor(float(st["heat3_seconds"])))],
		12, Color(1.0, 0.74, 0.30)
	))
	for item in MissionManager.get_outlaw_status():
		var owned: bool = bool(item["owned"])
		var lbl := _lbl(
			"%s %s — %s" % ["✓" if owned else "🔒", str(item["name"]), "Unlocked!" if owned else str(item["hint"])],
			12, Color(0.36, 0.96, 0.56) if owned else Color(0.72, 0.76, 0.82)
		)
		_missions_list.add_child(lbl)


func _open_sheet(sheet_name: String) -> void:
	_sheet_open = sheet_name
	_home_dock.visible = sheet_name == ""
	_play_sheet.visible = sheet_name == "play"
	_garage_sheet.visible = sheet_name == "garage"
	_missions_sheet.visible = sheet_name == "missions"
	if sheet_name == "garage":
		_select_category(_active_cat)
	elif sheet_name == "missions":
		_rebuild_missions_content()
		_set_camera_focus("hero")
	else:
		# Revert any unowned preview back to real saved loadout.
		if _assembler and _assembler.has_method("apply_loadout"):
			_assembler.apply_loadout(PlayerGarage.equipped)
		_set_camera_focus("hero")


func _select_category(cid: String) -> void:
	_active_cat = cid
	_selected_item_id = ""
	if _assembler and _assembler.has_method("apply_loadout"):
		_assembler.apply_loadout(PlayerGarage.equipped)
	_set_camera_focus(cid)
	_refresh_cat_pills()
	_rebuild_sub_row()
	_rebuild_items_row()
	_refresh_action_btn()


func _refresh_cat_pills() -> void:
	for i in mini(_cat_row.get_child_count(), CATEGORIES.size()):
		var b := _cat_row.get_child(i) as Button
		var active: bool = str(CATEGORIES[i]["id"]) == _active_cat
		b.add_theme_stylebox_override("normal", _glass_style(
			Color(0.95, 0.56, 0.12) if active else Color(0.14, 0.17, 0.23),
			10,
			Color(1.0, 0.82, 0.45, 0.9) if active else Color(1, 1, 1, 0.12)
		))
		b.add_theme_color_override("font_color", Color.WHITE if active else Color(0.78, 0.82, 0.88))


func _set_camera_focus(cat: String) -> void:
	match cat:
		"wing", "exhaust":
			_target_yaw = PI + 0.48
			_target_pitch = 0.26
			_target_dist = 6.8
			_target_focus = Vector3(0.0, 0.52, -1.0)
		"front_bumper":
			_target_yaw = 0.45
			_target_pitch = 0.20
			_target_dist = 6.6
			_target_focus = Vector3(0.0, 0.36, 1.1)
		"sticker", "tattoo":
			_target_yaw = 0.64
			_target_pitch = 0.64
			_target_dist = 7.4
			_target_focus = Vector3(0.0, 0.65, 0.1)
		_:
			_target_yaw = 0.64
			_target_pitch = 0.26
			_target_dist = 9.5
			_target_focus = Vector3(0.0, 0.58, 0.0)


func _rebuild_sub_row() -> void:
	for ch in _sub_row.get_children():
		ch.queue_free()
	var show_sub := (_active_cat == "sticker" or _active_cat == "tattoo")
	if _sub_scroll:
		_sub_scroll.visible = show_sub
	if not show_sub:
		return
	if _active_cat == "sticker":
		for slot in PlayerGarage.STICKER_SLOTS:
			var b := Button.new()
			b.text = str(STICKER_LABELS.get(slot, slot))
			b.custom_minimum_size = Vector2(72, 32)
			b.focus_mode = Control.FOCUS_NONE
			var act: bool = slot == _active_sticker_slot
			b.add_theme_stylebox_override("normal", _glass_style(Color(0.95, 0.56, 0.12) if act else Color(0.14, 0.17, 0.23), 8))
			b.pressed.connect(func():
				_active_sticker_slot = slot
				_selected_item_id = ""
				_rebuild_sub_row()
				_rebuild_items_row()
				_refresh_action_btn()
			)
			_sub_row.add_child(b)
	elif _active_cat == "tattoo":
		var cur_hex := str(PlayerGarage.equipped.get("tattoo_color_hex", "#e8453c"))
		for hex in CustomizationCatalog.TATTOO_PALETTE:
			var b := Button.new()
			b.custom_minimum_size = Vector2(36, 30)
			b.focus_mode = Control.FOCUS_NONE
			var border := Color.WHITE if hex == cur_hex else Color(1, 1, 1, 0.2)
			b.add_theme_stylebox_override("normal", _glass_style(Color.html(hex), 8, border))
			b.pressed.connect(func():
				PlayerGarage.equip_item("tattoo_color_hex", hex)
				_rebuild_sub_row()
			)
			_sub_row.add_child(b)


func _rebuild_items_row() -> void:
	for ch in _items_row.get_children():
		ch.queue_free()

	if _active_cat == "upgrades":
		_preview_hint.text = "Tap an upgrade to boost performance in every mode"
		_action_btn.visible = false
		for stat in PlayerGarage.UPGRADE_STATS:
			var info: Dictionary = CustomizationCatalog.UPGRADE_INFO[stat]
			var lvl := PlayerGarage.get_upgrade_level(stat)
			var card := PanelContainer.new()
			card.custom_minimum_size = Vector2(160, 86)
			card.add_theme_stylebox_override("panel", _glass_style(Color(0.12, 0.15, 0.21), 10, Color(1, 1, 1, 0.15)))
			var v := VBoxContainer.new()
			v.add_theme_constant_override("separation", 3)
			card.add_child(v)
			var pips := "■".repeat(lvl) + "□".repeat(3 - lvl)
			v.add_child(_lbl("%s  %s" % [info["name"], pips], 14, Color.WHITE))
			v.add_child(_lbl(str(info["per_level"]), 11, Color(0.62, 0.88, 0.72)))
			var b := Button.new()
			if lvl >= 3:
				b.text = "MAXED"
				b.disabled = true
			else:
				var cost := CustomizationCatalog.get_upgrade_cost(stat, lvl + 1)
				b.text = "UPGRADE $%d" % cost
				b.disabled = PlayerGarage.cash < cost
				b.pressed.connect(func():
					PlayerGarage.upgrade_stat(stat)
					_rebuild_items_row()
				)
			v.add_child(b)
			_items_row.add_child(card)
		return

	_action_btn.visible = true
	var items := CustomizationCatalog.get_by_category(_active_cat)
	var eq_id := _current_equipped_id()
	if _selected_item_id == "":
		_selected_item_id = eq_id

	for item in items:
		var id: String = item["id"]
		var owned := PlayerGarage.owns_item(id)
		var is_sel: bool = id == _selected_item_id
		var is_eq: bool = id == eq_id
		var btn := Button.new()
		btn.custom_minimum_size = Vector2(126 if _active_cat == "car" else 106, 78)
		btn.focus_mode = Control.FOCUS_NONE
		var swatch_col := Color(0.13, 0.16, 0.22)
		if item.has("color"):
			swatch_col = Color.html(str(item["color"])).darkened(0.20)
		var border := Color(1.0, 0.72, 0.22) if is_sel else (Color(0.32, 0.95, 0.52) if is_eq else Color(1, 1, 1, 0.18))
		btn.add_theme_stylebox_override("normal", _glass_style(swatch_col, 10, border))
		# Dark ink on bright swatches (e.g. Clean White / Champion Gold / Classic White) for readability!
		var text_col := Color(0.08, 0.10, 0.14) if swatch_col.get_luminance() > 0.52 else Color.WHITE
		btn.add_theme_color_override("font_color", text_col)
		btn.add_theme_color_override("font_hover_color", text_col)
		var tag := "✓ " if is_eq else ("" if owned else ("🔒 " if str(item["unlock_source"]) != "shop" else "$%d " % int(item["cost"])))
		btn.text = "%s\n%s" % [str(item["name"]), tag.strip_edges()]
		btn.pressed.connect(func(): _on_item_tapped(id))
		_items_row.add_child(btn)


func _on_item_tapped(id: String) -> void:
	_selected_item_id = id
	# Live preview right on the 3D car (doesn't persist unless bought/equipped!).
	if _assembler and _assembler.has_method("apply_loadout"):
		var preview_eq := PlayerGarage.equipped.duplicate(true)
		var slot := _current_slot_key()
		if _active_cat == "sticker":
			preview_eq["stickers"][_active_sticker_slot] = id
		else:
			preview_eq[slot] = id
		_assembler.apply_loadout(preview_eq)
	_rebuild_items_row()
	_refresh_action_btn()


func _refresh_action_btn() -> void:
	if _active_cat == "upgrades":
		return
	var item := CustomizationCatalog.get_item(_selected_item_id)
	if item.is_empty():
		return
	var eq_id := _current_equipped_id()
	var owned := PlayerGarage.owns_item(_selected_item_id)
	var src := str(item.get("unlock_source", "shop"))
	_preview_hint.text = str(item.get("name", ""))
	if _selected_item_id == eq_id:
		_action_btn.text = "EQUIPPED"
		_action_btn.disabled = true
	elif owned:
		_action_btn.text = "EQUIP"
		_action_btn.disabled = false
	elif src == "shop":
		var cost := int(item.get("cost", 0))
		_action_btn.text = "BUY  $%d" % cost
		_action_btn.disabled = PlayerGarage.cash < cost
	else:
		_action_btn.text = "LOCKED — %s" % str(item.get("unlock_hint", src.capitalize()))
		_action_btn.disabled = true


func _on_action_pressed() -> void:
	if _selected_item_id == "" or _active_cat == "upgrades":
		return
	var target_slot := _active_sticker_slot if _active_cat == "sticker" else _current_slot_key()
	if not PlayerGarage.owns_item(_selected_item_id):
		if not PlayerGarage.buy_item(_selected_item_id):
			return
	PlayerGarage.equip_item(target_slot, _selected_item_id)
	_rebuild_items_row()
	_refresh_action_btn()


func _current_slot_key() -> String:
	for cat in CATEGORIES:
		if cat["id"] == _active_cat:
			return str(cat["slot"])
	return "paint_id"


func _current_equipped_id() -> String:
	if _active_cat == "sticker":
		return str(PlayerGarage.equipped.get("stickers", {}).get(_active_sticker_slot, "sticker_none"))
	return str(PlayerGarage.equipped.get(_current_slot_key(), ""))


func _on_cash_changed(new_cash: int) -> void:
	if _cash_label:
		_cash_label.text = "$%d" % new_cash
	if _sheet_open == "garage":
		_refresh_action_btn()


func _make_bottom_sheet(cl: CanvasLayer, height_px: float) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.visible = false
	pc.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	pc.offset_left = 10
	pc.offset_right = -10
	pc.offset_top = -height_px - 10
	pc.offset_bottom = -10
	pc.add_theme_stylebox_override("panel", _glass_style(Color(0.07, 0.09, 0.13, 0.90), 18, Color(1, 1, 1, 0.14)))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	pc.add_child(v)
	cl.add_child(pc)
	return pc


func _sheet_header(title: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	var t := _lbl(title, 18, Color.WHITE)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(t)
	var close := Button.new()
	close.text = "DONE"
	close.custom_minimum_size = Vector2(74, 34)
	close.focus_mode = Control.FOCUS_NONE
	close.add_theme_stylebox_override("normal", _glass_style(Color(0.18, 0.21, 0.28), 8))
	close.pressed.connect(func(): _open_sheet(""))
	h.add_child(close)
	return h


func _big_dock_btn(txt: String, col: Color, cb: Callable) -> Button:
	var b := Button.new()
	b.text = txt
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.add_theme_font_size_override("font_size", 18)
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_stylebox_override("normal", _glass_style(col, 16, Color(1, 1, 1, 0.22)))
	b.pressed.connect(cb)
	return b


func _glass_style(bg: Color, radius: int, border: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	if border.a > 0.0:
		sb.border_width_left = 2
		sb.border_width_right = 2
		sb.border_width_top = 2
		sb.border_width_bottom = 2
		sb.border_color = border
	return sb


func _lbl(txt: String, sz: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", sz)
	l.add_theme_color_override("font_color", col)
	return l
