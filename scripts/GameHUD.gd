extends CanvasLayer

# Minimal Smash Bandits-style mobile HUD: Score, Combo, Heat Stars, Health,
# floating event popups, Camera button, and BUSTED -> RETRY overlay.
signal retry_pressed

const MINIMAP_SCRIPT := preload("res://scripts/Minimap.gd")
const THUMB_GUIDE_SCRIPT := preload("res://scripts/ThumbGuide.gd")
const VIGNETTE_SHADER := preload("res://shaders/vignette.gdshader")
const HEAT_THRESHOLDS: Array[int] = [0, 300, 900, 2000, 4000]

const SAVE_PATH := "user://save.cfg"

var score: int = 0
var best_score: int = 0
var combo: int = 1
var combo_timer: float = 0.0
var heat: int = 1
var health: float = 100.0
var max_health: float = 100.0
var is_busted: bool = false
var is_paused: bool = false
var _banked_cash: int = 0

var _score_label: Label
var _heat_label: Label
var _heat_state_label: Label
var _combo_label: Label
var _popup_label: Label
var _toast_label: Label
var _toast_timer: float = 0.0
var _speed_label: Label
var _gear_label: Label
var _gear_pill: StyleBoxFlat
var _fps_label: Label
var _fps_timer: float = 0.0
var _health_bar: ProgressBar
var _health_fill: StyleBoxFlat
var _nitro_bar: ProgressBar
var _combo_bar: ProgressBar
var _combo_fill: StyleBoxFlat
var _drift_chain_label: Label
var _zone_label: Label
var _zone_bar: ProgressBar
var _damage_flash: ColorRect
var _damage_flash_alpha: float = 0.0
var _mute_btn: Button
var _pause_mute_btn: Button
var _pause_panel: PanelContainer
var _busted_panel: PanelContainer
var _busted_score: Label
var _busted_unlocks: Label
var _goal_label: Label
var _goal_bar: ProgressBar
var _popup_timer: float = 0.0
var _hitstop_end_ms: int = 0
var _bust_timer: float = 0.0
var _bust_grace: float = 4.5
var _bust_label: Label
var _near_miss_cd: Dictionary = {}
var _car: RigidBody3D
var _cam_rig: Node
var _heat_mgr: Node


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	var cfg := ConfigFile.new()
	if cfg.load(SAVE_PATH) == OK:
		best_score = int(cfg.get_value("stats", "best_score", 0))
	MissionManager.start_run()
	MissionManager.mission_completed.connect(_on_mission_completed)
	MissionManager.outlaw_unlocked.connect(_on_outlaw_unlocked)
	_build_ui()
	_car = get_parent().get_node_or_null("PlayerCar/PhysicsBall") as RigidBody3D
	if not _car:
		_car = get_parent().get_node_or_null("PlayerCar") as RigidBody3D
	_heat_mgr = get_parent().get_node_or_null("PoliceHeatManager")
	if _hitstop_end_ms > 0 and Time.get_ticks_msec() >= _hitstop_end_ms:
		_hitstop_end_ms = 0
		if not is_busted and not is_paused:
			Engine.time_scale = 1.0

	if _car:
		_cam_rig = _car.get_node_or_null("CameraRig")
	_refresh()


func _exit_tree() -> void:
	if MissionManager.mission_completed.is_connected(_on_mission_completed):
		MissionManager.mission_completed.disconnect(_on_mission_completed)
	if MissionManager.outlaw_unlocked.is_connected(_on_outlaw_unlocked):
		MissionManager.outlaw_unlocked.disconnect(_on_outlaw_unlocked)


func _safe_top_pad() -> int:
	var win_sz := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	if win_sz.y > 0 and safe.size.y > 0:
		var vp_h := get_viewport().get_visible_rect().size.y
		var px := float(safe.position.y) * (vp_h / float(win_sz.y))
		return maxi(int(px) + 8, 16)
	return 16


func _build_ui() -> void:
	var top_pad := _safe_top_pad()

	var thumb_guide := Control.new()
	thumb_guide.set_script(THUMB_GUIDE_SCRIPT)
	add_child(thumb_guide)

	# Full-screen subtle red flash on damage (ignore input).
	_damage_flash = ColorRect.new()
	_damage_flash.set_anchors_preset(Control.PRESET_FULL_RECT)
	_damage_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage_flash.color = Color(0.95, 0.12, 0.10, 0.0)
	add_child(_damage_flash)

	# Subtle cinematic vignette (drawn under everything else).
	var vignette := ColorRect.new()
	vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vmat := ShaderMaterial.new()
	vmat.shader = VIGNETTE_SHADER
	vignette.material = vmat
	add_child(vignette)
	move_child(vignette, 0)

	# Top-left: Score + Heat + State Pill + Combo
	var tl := VBoxContainer.new()
	tl.position = Vector2(20, top_pad)
	tl.add_theme_constant_override("separation", 2)
	add_child(tl)

	_score_label = _make_label("$0", 34, Color(0.984, 0.749, 0.141))
	tl.add_child(_score_label)

	_heat_label = _make_label("★☆☆☆☆", 20, Color(0.984, 0.749, 0.141))
	tl.add_child(_heat_label)

	_heat_state_label = _make_label("PATROL", 12, Color(0.97, 0.98, 0.99, 0.85))
	tl.add_child(_heat_state_label)

	_combo_label = _make_label("", 20, Color(0.4, 1.0, 0.55))
	tl.add_child(_combo_label)

	_combo_bar = ProgressBar.new()
	_combo_bar.min_value = 0.0
	_combo_bar.max_value = 3.0
	_combo_bar.value = 0.0
	_combo_bar.show_percentage = false
	_combo_bar.visible = false
	_combo_bar.custom_minimum_size = Vector2(140, 8)
	_combo_bar.add_theme_stylebox_override("background", _make_pill(Color(0.08, 0.10, 0.13, 0.72), 4))
	_combo_fill = _make_pill(Color(0.35, 1.0, 0.55), 4)
	_combo_bar.add_theme_stylebox_override("fill", _combo_fill)
	tl.add_child(_combo_bar)

	_drift_chain_label = _make_label("", 18, Color(0.35, 1.0, 0.65))
	_drift_chain_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_drift_chain_label.visible = false
	tl.add_child(_drift_chain_label)

	_zone_label = _make_label("", 14, Color(0.26, 1.0, 1.0))
	_zone_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_zone_label.visible = false
	tl.add_child(_zone_label)

	_zone_bar = ProgressBar.new()
	_zone_bar.min_value = 0.0
	_zone_bar.max_value = 1.0
	_zone_bar.value = 0.0
	_zone_bar.show_percentage = false
	_zone_bar.visible = false
	_zone_bar.custom_minimum_size = Vector2(140, 7)
	_zone_bar.add_theme_stylebox_override("background", _make_pill(Color(0.08, 0.10, 0.13, 0.72), 4))
	_zone_bar.add_theme_stylebox_override("fill", _make_pill(Color(0.26, 1.0, 1.0), 4))
	tl.add_child(_zone_bar)

	var minimap := Control.new()
	minimap.set_script(MINIMAP_SCRIPT)
	tl.add_child(minimap)

	# Top-right: Mute + CAM + Pause buttons + styled Health + Speed + FPS
	var top_right := VBoxContainer.new()
	top_right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	top_right.offset_left = -212
	top_right.offset_right = -18
	top_right.offset_top = top_pad
	top_right.add_theme_constant_override("separation", 6)
	add_child(top_right)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("separation", 6)
	top_right.add_child(btn_row)

	_mute_btn = Button.new()
	_mute_btn.text = "SFX"
	_mute_btn.custom_minimum_size = Vector2(46, 34)
	_mute_btn.focus_mode = Control.FOCUS_NONE
	_mute_btn.add_theme_font_size_override("font_size", 12)
	_mute_btn.add_theme_stylebox_override("normal", _make_pill(Color(0.0, 0.0, 0.0, 0.28), 8))
	_mute_btn.pressed.connect(_on_mute_pressed)
	btn_row.add_child(_mute_btn)

	var cam_btn := Button.new()
	cam_btn.text = "CAM"
	cam_btn.custom_minimum_size = Vector2(54, 34)
	cam_btn.focus_mode = Control.FOCUS_NONE
	cam_btn.add_theme_font_size_override("font_size", 12)
	cam_btn.add_theme_stylebox_override("normal", _make_pill(Color(0.0, 0.0, 0.0, 0.28), 8))
	cam_btn.pressed.connect(_on_cam_pressed)
	btn_row.add_child(cam_btn)

	var pause_btn := Button.new()
	pause_btn.text = "||"
	pause_btn.custom_minimum_size = Vector2(40, 34)
	pause_btn.focus_mode = Control.FOCUS_NONE
	pause_btn.add_theme_font_size_override("font_size", 12)
	pause_btn.add_theme_stylebox_override("normal", _make_pill(Color(0.0, 0.0, 0.0, 0.28), 8))
	pause_btn.pressed.connect(_toggle_pause)
	btn_row.add_child(pause_btn)

	# Slim edge-hugging segmented Health & Nitro bars (zero heavy frames)
	_health_bar = ProgressBar.new()
	_health_bar.min_value = 0
	_health_bar.max_value = max_health
	_health_bar.value = health
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(126, 7)
	_health_bar.add_theme_stylebox_override("background", _make_pill(Color(0.0, 0.0, 0.0, 0.45), 4))
	_health_fill = _make_pill(Color(0.20, 0.83, 0.60), 4)
	_health_bar.add_theme_stylebox_override("fill", _health_fill)
	top_right.add_child(_health_bar)

	_nitro_bar = ProgressBar.new()
	_nitro_bar.min_value = 0.0
	_nitro_bar.max_value = 1.0
	_nitro_bar.value = 0.5
	_nitro_bar.show_percentage = false
	_nitro_bar.custom_minimum_size = Vector2(126, 5)
	_nitro_bar.add_theme_stylebox_override("background", _make_pill(Color(0.0, 0.0, 0.0, 0.45), 3))
	_nitro_bar.add_theme_stylebox_override("fill", _make_pill(Color(0.133, 0.827, 0.933), 3))
	top_right.add_child(_nitro_bar)

	# Glowing Gear pill + Oversized Speed (48px+)
	var spd_row := HBoxContainer.new()
	spd_row.alignment = BoxContainer.ALIGNMENT_END
	spd_row.add_theme_constant_override("separation", 8)
	top_right.add_child(spd_row)

	var gear_panel := PanelContainer.new()
	_gear_pill = _make_pill(Color(0.133, 0.827, 0.933, 0.20), 6, Color(0.133, 0.827, 0.933, 0.70))
	_gear_pill.content_margin_left = 7
	_gear_pill.content_margin_right = 7
	_gear_pill.content_margin_top = 2
	_gear_pill.content_margin_bottom = 2
	gear_panel.add_theme_stylebox_override("panel", _gear_pill)
	_gear_label = _make_label("G1", 16, Color(0.133, 0.827, 0.933))
	gear_panel.add_child(_gear_label)
	spd_row.add_child(gear_panel)

	_speed_label = _make_label("0", 50, Color(0.973, 0.980, 0.988))
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	spd_row.add_child(_speed_label)

	var meta_row := HBoxContainer.new()
	meta_row.alignment = BoxContainer.ALIGNMENT_END
	meta_row.add_theme_constant_override("separation", 8)
	top_right.add_child(meta_row)

	_fps_label = _make_label("0 FPS", 13, Color(0.43, 0.91, 0.72))
	meta_row.add_child(_fps_label)
	meta_row.add_child(_make_label("KM/H", 12, Color(0.97, 0.98, 0.99, 0.75)))

	# Center floating popup
	_popup_label = _make_label("", 36, Color(1.0, 0.95, 0.3))
	_popup_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_popup_label.offset_left = -220
	_popup_label.offset_right = 220
	_popup_label.offset_top = top_pad + 86
	_popup_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_popup_label)

	# Non-blocking Mission / Outlaw Unlock toast banner
	_toast_label = _make_label("", 20, Color(0.35, 1.0, 0.65))
	_toast_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_label.offset_left = -280
	_toast_label.offset_right = 280
	_toast_label.offset_top = top_pad + 190
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_toast_label)

	# 5-second police capture countdown banner
	_bust_label = _make_label("", 32, Color(1.0, 0.2, 0.15))
	_bust_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_bust_label.offset_left = -220
	_bust_label.offset_right = 220
	_bust_label.offset_top = top_pad + 138
	_bust_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_bust_label)

	# Compact Pause Sheet (thumb-reachable buttons)
	_pause_panel = PanelContainer.new()
	_pause_panel.visible = false
	_pause_panel.set_anchors_preset(Control.PRESET_CENTER)
	_pause_panel.offset_left = -190
	_pause_panel.offset_right = 190
	_pause_panel.offset_top = -170
	_pause_panel.offset_bottom = 170
	var pp_style := _make_pill(Color(0.07, 0.09, 0.13, 0.94), 18, Color(0.88, 0.92, 0.98, 0.35))
	pp_style.content_margin_left = 22
	pp_style.content_margin_right = 22
	pp_style.content_margin_top = 18
	pp_style.content_margin_bottom = 18
	_pause_panel.add_theme_stylebox_override("panel", pp_style)
	add_child(_pause_panel)

	var pv := VBoxContainer.new()
	pv.alignment = BoxContainer.ALIGNMENT_CENTER
	pv.add_theme_constant_override("separation", 12)
	_pause_panel.add_child(pv)

	var p_title := _make_label("PAUSED", 32, Color.WHITE)
	p_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	pv.add_child(p_title)

	var res_btn := Button.new()
	res_btn.text = "RESUME"
	res_btn.custom_minimum_size = Vector2(0, 52)
	res_btn.focus_mode = Control.FOCUS_NONE
	res_btn.add_theme_stylebox_override("normal", _make_pill(Color(0.95, 0.56, 0.12), 12))
	res_btn.add_theme_font_size_override("font_size", 18)
	res_btn.pressed.connect(_toggle_pause)
	pv.add_child(res_btn)

	var p_retry := Button.new()
	p_retry.text = "RETRY"
	p_retry.custom_minimum_size = Vector2(0, 50)
	p_retry.focus_mode = Control.FOCUS_NONE
	p_retry.add_theme_stylebox_override("normal", _make_btn_style(Color(0.16, 0.20, 0.28, 0.95)))
	p_retry.add_theme_font_size_override("font_size", 18)
	p_retry.pressed.connect(_on_retry)
	pv.add_child(p_retry)

	var p_gar := Button.new()
	p_gar.text = "GARAGE"
	p_gar.custom_minimum_size = Vector2(0, 50)
	p_gar.focus_mode = Control.FOCUS_NONE
	p_gar.add_theme_stylebox_override("normal", _make_btn_style(Color(0.16, 0.20, 0.28, 0.95)))
	p_gar.add_theme_font_size_override("font_size", 18)
	p_gar.pressed.connect(_on_garage_pressed)
	pv.add_child(p_gar)

	_pause_mute_btn = Button.new()
	_pause_mute_btn.text = "SOUND: ON"
	_pause_mute_btn.custom_minimum_size = Vector2(0, 48)
	_pause_mute_btn.focus_mode = Control.FOCUS_NONE
	_pause_mute_btn.add_theme_stylebox_override("normal", _make_btn_style(Color(0.13, 0.16, 0.22, 0.95)))
	_pause_mute_btn.add_theme_font_size_override("font_size", 16)
	_pause_mute_btn.pressed.connect(_on_mute_pressed)
	pv.add_child(_pause_mute_btn)

	# BUSTED overlay (hidden until health hits 0 or 5s arrest)
	_busted_panel = PanelContainer.new()
	_busted_panel.visible = false
	_busted_panel.set_anchors_preset(Control.PRESET_CENTER)
	_busted_panel.offset_left = -212
	_busted_panel.offset_right = 212
	_busted_panel.offset_top = -175
	_busted_panel.offset_bottom = 175
	var bp_style := _make_pill(Color(0.07, 0.09, 0.13, 0.94), 18, Color(1.0, 0.28, 0.22, 0.70))
	bp_style.content_margin_left = 22
	bp_style.content_margin_right = 22
	bp_style.content_margin_top = 18
	bp_style.content_margin_bottom = 18
	_busted_panel.add_theme_stylebox_override("panel", bp_style)
	add_child(_busted_panel)

	var bv := VBoxContainer.new()
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.add_theme_constant_override("separation", 10)
	_busted_panel.add_child(bv)

	var busted_title := _make_label("BUSTED!", 42, Color(1.0, 0.25, 0.2))
	busted_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(busted_title)

	_busted_score = _make_label("$0", 22, Color(1.0, 0.9, 0.25))
	_busted_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(_busted_score)

	_busted_unlocks = _make_label("", 15, Color(0.35, 1.0, 0.62))
	_busted_unlocks.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_busted_unlocks.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_busted_unlocks.visible = false
	bv.add_child(_busted_unlocks)

	_goal_label = _make_label("", 14, Color(0.84, 0.89, 0.96))
	_goal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(_goal_label)

	_goal_bar = ProgressBar.new()
	_goal_bar.min_value = 0.0
	_goal_bar.max_value = 1.0
	_goal_bar.value = 0.0
	_goal_bar.show_percentage = false
	_goal_bar.custom_minimum_size = Vector2(0, 12)
	_goal_bar.add_theme_stylebox_override("background", _make_pill(Color(0.14, 0.17, 0.23), 6))
	_goal_bar.add_theme_stylebox_override("fill", _make_pill(Color(0.95, 0.62, 0.16), 6))
	bv.add_child(_goal_bar)

	var end_btns := HBoxContainer.new()
	end_btns.alignment = BoxContainer.ALIGNMENT_CENTER
	end_btns.add_theme_constant_override("separation", 12)
	bv.add_child(end_btns)

	var retry_btn := Button.new()
	retry_btn.text = "RETRY"
	retry_btn.custom_minimum_size = Vector2(160, 52)
	retry_btn.focus_mode = Control.FOCUS_NONE
	retry_btn.add_theme_stylebox_override("normal", _make_pill(Color(0.95, 0.56, 0.12), 12))
	retry_btn.add_theme_color_override("font_color", Color.WHITE)
	retry_btn.add_theme_font_size_override("font_size", 18)
	retry_btn.pressed.connect(_on_retry)
	end_btns.add_child(retry_btn)

	var garage_btn := Button.new()
	garage_btn.text = "GARAGE"
	garage_btn.custom_minimum_size = Vector2(160, 52)
	garage_btn.focus_mode = Control.FOCUS_NONE
	garage_btn.add_theme_stylebox_override("normal", _make_btn_style(Color(0.16, 0.20, 0.28, 0.95)))
	garage_btn.add_theme_color_override("font_color", Color.WHITE)
	garage_btn.add_theme_font_size_override("font_size", 18)
	garage_btn.pressed.connect(_on_garage_pressed)
	end_btns.add_child(garage_btn)


func _make_pill(bg: Color, radius: int, border: Color = Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	if border.a > 0.0:
		sb.border_width_left = 1
		sb.border_width_right = 1
		sb.border_width_top = 1
		sb.border_width_bottom = 1
		sb.border_color = border
	return sb


func _make_btn_style(bg: Color) -> StyleBoxFlat:
	return _make_pill(bg, 10, Color(0.88, 0.92, 0.98, 0.45))


func _make_label(txt: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.65))
	l.add_theme_constant_override("outline_size", 3)
	return l


func _process(delta: float) -> void:
	if _hitstop_end_ms > 0 and Time.get_ticks_msec() >= _hitstop_end_ms:
		_hitstop_end_ms = 0
		if not is_busted and not is_paused:
			Engine.time_scale = 1.0

	if _car and not is_busted and not is_paused:
		var spd := _car.linear_velocity.length()
		var kmh := int(round(spd * 3.6))
		var g: int = _car.current_gear if _car.get("current_gear") != null else 1
		_speed_label.text = str(kmh)
		if _gear_label:
			_gear_label.text = "G%d" % g
			var g_col := Color(0.91, 0.47, 0.98) if kmh > 180 else (Color(0.984, 0.749, 0.141) if kmh > 115 else Color(0.133, 0.827, 0.933))
			_gear_label.add_theme_color_override("font_color", g_col)
			if _gear_pill:
				_gear_pill.bg_color = Color(g_col.r, g_col.g, g_col.b, 0.22)
				_gear_pill.border_color = Color(g_col.r, g_col.g, g_col.b, 0.75)
		if _nitro_bar:
			var b_t := float(_car.get("_boost_timer")) if _car.get("_boost_timer") != null else 0.0
			_nitro_bar.value = clampf(b_t / 1.1, 0.0, 1.0) if b_t > 0.0 else clampf(spd / 48.0 * 0.65, 0.08, 0.65)

		# Lazy-resolve PoliceHeatManager (parent CityWorldBuilder creates it after child _ready).
		if not _heat_mgr:
			_heat_mgr = get_parent().get_node_or_null("PoliceHeatManager")
		# Update Heat state pill & evade countdown (only if police are enabled in this mode).
		if _heat_mgr and _heat_state_label:
			var s_lbl: String = _heat_mgr.call("get_state_label")
			var ev_rem: float = float(_heat_mgr.call("get_evade_remaining"))
			if ev_rem > 0.05:
				_heat_state_label.text = "EVADING %.1fs" % ev_rem
				_heat_state_label.add_theme_color_override("font_color", Color(0.35, 1.0, 0.58))
			else:
				_heat_state_label.text = s_lbl
				var sc := Color(0.76, 0.86, 0.98)
				if s_lbl == "ALERT":
					sc = Color(1.0, 0.85, 0.30)
				elif s_lbl == "PURSUIT" or s_lbl == "ROADBLOCK":
					sc = Color(1.0, 0.50, 0.18)
				elif s_lbl == "MANHUNT":
					sc = Color(1.0, 0.25, 0.22)
				_heat_state_label.add_theme_color_override("font_color", sc)
		elif _heat_state_label:
			# Drift Mode - show drift mode indicator
			_heat_state_label.text = "DRIFT MODE"
			_heat_state_label.add_theme_color_override("font_color", Color(0.35, 1.0, 0.65))

		# Near-miss detection on moving traffic cars (high-speed thrill reward!).
		if spd >= 14.0:
			var now_ms := Time.get_ticks_msec()
			for tc in get_tree().get_nodes_in_group("traffic"):
				if not (tc is Node3D):
					continue
				var tid := tc.get_instance_id()
				if now_ms < int(_near_miss_cd.get(tid, 0)):
					continue
				var d := _car.global_position.distance_to((tc as Node3D).global_position)
				if d > 2.3 and d < 5.4:
					_near_miss_cd[tid] = now_ms + 3000
					add_points(90, "NEAR MISS!", 0.14)
					MissionManager.on_near_miss()

		# 5-second BUSTED countdown ONLY during active pursuit (never while in PATROL/ALERT!).
		# Skip if police are disabled (e.g., Drift Mode).
		var enable_police: bool = true
		if PlayerGarage.active_mode:
			enable_police = PlayerGarage.active_mode.enable_police

		if _bust_grace > 0.0:
			_bust_grace -= delta
		var in_pursuit: bool = enable_police and _heat_mgr != null and int(_heat_mgr.get("state")) >= 2
		var caught := false
		if in_pursuit and _bust_grace <= 0.0 and spd < 10.5:
			var space := _car.get_world_3d().direct_space_state
			if space:
				var p_eye := _car.global_position + Vector3(0.0, 1.0, 0.0)
				for cop in get_tree().get_nodes_in_group("police"):
					if cop is CollisionObject3D and cop.global_position.distance_to(_car.global_position) < 12.0:
						var q := PhysicsRayQueryParameters3D.create(p_eye, cop.global_position + Vector3(0.0, 1.0, 0.0))
						q.exclude = [_car.get_rid(), (cop as CollisionObject3D).get_rid()]
						if space.intersect_ray(q).is_empty():
							caught = true
							break
		if caught:
			_bust_timer += delta
			var rem := maxf(5.0 - _bust_timer, 0.0)
			_bust_label.text = "BUSTED IN %.1fs" % rem
			_bust_label.modulate.a = 0.65 + 0.35 * sin(Time.get_ticks_msec() * 0.015)
			if _bust_timer >= 5.0:
				trigger_busted()
		elif _bust_timer > 0.0:
			_bust_timer = 0.0
			_bust_label.text = ""
			show_popup("ESCAPED!", Color(0.3, 1.0, 0.5))

	_fps_timer += delta
	if _fps_timer >= 0.25:
		_fps_timer = 0.0
		_fps_label.text = "%d FPS" % Engine.get_frames_per_second()

	if _damage_flash_alpha > 0.0:
		_damage_flash_alpha = maxf(_damage_flash_alpha - delta * 2.2, 0.0)
		_damage_flash.color.a = _damage_flash_alpha

	if combo_timer > 0.0 and not is_paused:
		combo_timer -= delta
		_combo_bar.visible = combo > 1
		_combo_bar.value = maxf(combo_timer, 0.0)
		if combo > 1 and combo_timer <= 1.0:
			var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.025)
			_combo_fill.bg_color = Color(1.0, 0.28 + 0.42 * pulse, 0.16)
			_combo_bar.modulate.a = 0.65 + 0.35 * pulse
		else:
			_combo_fill.bg_color = Color(0.35, 1.0, 0.55)
			_combo_bar.modulate.a = 1.0
		if combo_timer <= 0.0:
			combo = 1
			_combo_label.text = ""
			_combo_bar.visible = false

	if _popup_timer > 0.0:
		_popup_timer -= delta
		_popup_label.modulate.a = clampf(_popup_timer / 0.35, 0.0, 1.0)
		if _popup_timer <= 0.0:
			_popup_label.text = ""

	if _toast_timer > 0.0:
		_toast_timer -= delta
		_toast_label.modulate.a = clampf(_toast_timer / 0.45, 0.0, 1.0)
		if _toast_timer <= 0.0:
			_toast_label.text = ""


func add_points(points: int, label_text: String = "", shake: float = 0.0) -> void:
	if is_busted:
		return
	score += points * combo
	combo = mini(combo + 1, 5)
	combo_timer = 3.0
	var new_heat := 1
	for i in HEAT_THRESHOLDS.size():
		if score >= HEAT_THRESHOLDS[i]:
			new_heat = i + 1
	if new_heat > heat:
		heat = new_heat
		MissionManager.on_heat_changed(heat)
		show_popup("HEAT %d!" % heat, Color(1.0, 0.4, 0.15))
	elif label_text != "":
		show_popup("%s +%d" % [label_text, points * combo], Color(1.0, 0.95, 0.3))
	MissionManager.on_run_score(score)
	if shake > 0.0 and _cam_rig and _cam_rig.has_method("add_shake"):
		_cam_rig.add_shake(shake)
	if points >= 120 and not is_busted:
		Engine.time_scale = 0.25
		_hitstop_end_ms = Time.get_ticks_msec() + 45
	var audio := get_parent().get_node_or_null("AudioManager")
	if audio and audio.has_method("play_impact"):
		audio.play_impact(clampf(float(points) / 150.0, 0.4, 1.0))
	_refresh()


func register_jump(air_secs: float) -> void:
	var pts := 100 + int(clampf(air_secs, 0.45, 2.5) * 60.0)
	add_points(pts, "AIR TIME!", 0.22)


func register_police_evaded(evaded_heat: int) -> void:
	if is_busted:
		return
	var bonus := 150 * maxi(evaded_heat, 1)
	score += bonus
	MissionManager.on_run_score(score)
	MissionManager.on_chase_evaded(evaded_heat)
	var banked_now := _bank_pending_cash()
	if heat > 1:
		heat -= 1
	show_popup("ESCAPED! +$%d BANKED" % banked_now if banked_now > 0 else "ESCAPED! +%d" % bonus, Color(0.32, 1.0, 0.56))
	_refresh()


func _bank_pending_cash() -> int:
	var pending := score - _banked_cash
	if pending > 0:
		_banked_cash = score
		PlayerGarage.add_cash(pending)
		return pending
	return 0


func take_damage(amount: float) -> void:
	if is_busted:
		return
	var armor_m := 1.0
	if _car and _car.get("armor_damage_mult") != null:
		armor_m = float(_car.armor_damage_mult)
	health = maxf(health - amount * armor_m, 0.0)
	_health_bar.value = health
	_update_health_color()
	_damage_flash_alpha = 0.28
	if _cam_rig and _cam_rig.has_method("add_shake"):
		_cam_rig.add_shake(0.55)
	if health <= 0.0:
		trigger_busted()


func _cash_out_once() -> void:
	_bank_pending_cash()


func trigger_busted() -> void:
	if is_busted:
		return
	is_busted = true
	is_paused = false
	_pause_panel.visible = false
	Engine.time_scale = 1.0
	_hitstop_end_ms = 0
	_cash_out_once()
	if _bust_label:
		_bust_label.text = ""
	if score > best_score:
		best_score = score
		var cfg := ConfigFile.new()
		cfg.set_value("stats", "best_score", best_score)
		cfg.save(SAVE_PATH)
	_busted_score.text = "RUN $%d\nBANK $%d  •  BEST $%d" % [score, PlayerGarage.cash, best_score]

	# Show any exclusive Outlaw items unlocked during this run!
	if not MissionManager.run_unlocks.is_empty():
		var names: Array[String] = []
		for uid in MissionManager.run_unlocks:
			var it := CustomizationCatalog.get_item(uid)
			names.append(str(it.get("name", uid)))
		_busted_unlocks.text = "UNLOCKED: %s — Equip in Garage!" % ", ".join(names)
		_busted_unlocks.visible = true
	else:
		_busted_unlocks.visible = false

	# Nearest locked shop item progress bar
	var goal: Dictionary = MissionManager.get_nearest_locked_goal()
	if goal.is_empty():
		_goal_label.text = "All shop items unlocked!"
		_goal_bar.value = 1.0
	else:
		var rem := int(goal["remaining"])
		if rem <= 0:
			_goal_label.text = "READY TO BUY: %s!" % str(goal["name"])
		else:
			_goal_label.text = "Only $%d away from %s!" % [rem, str(goal["name"])]
		_goal_bar.value = float(goal["ratio"])

	_busted_panel.visible = true
	get_tree().paused = true


func show_popup(text: String, col: Color = Color(1.0, 0.95, 0.3)) -> void:
	if not _popup_label:
		return
	_popup_label.text = text
	_popup_label.add_theme_color_override("font_color", col)
	_popup_label.modulate.a = 1.0
	_popup_timer = 1.1


func show_toast(text: String, col: Color = Color(0.35, 1.0, 0.65)) -> void:
	if not _toast_label:
		return
	_toast_label.text = text
	_toast_label.add_theme_color_override("font_color", col)
	_toast_label.modulate.a = 1.0
	_toast_timer = 2.6


func update_drift_chain(chain_meters: float, multiplier: float) -> void:
	if not _drift_chain_label:
		return
	if chain_meters > 0.0:
		_drift_chain_label.visible = true
		_drift_chain_label.text = "DRIFT CHAIN: %.0fm  x%.1f" % [chain_meters, multiplier]
	else:
		_drift_chain_label.visible = false


func update_drift_zone(zone_name: String, progress_ratio: float) -> void:
	if not _zone_label:
		return
	var vis := progress_ratio > 0.0 and progress_ratio < 1.0
	_zone_label.visible = vis
	_zone_bar.visible = vis
	if vis:
		_zone_label.text = "%s  %d%%" % [zone_name, int(progress_ratio * 100)]
		_zone_bar.value = progress_ratio


func _on_mission_completed(title: String, reward: int) -> void:
	show_toast("MISSION DONE: %s  +$%d" % [title, reward], Color(1.0, 0.88, 0.28))


func _on_outlaw_unlocked(_item_id: String, item_name: String) -> void:
	show_toast("UNLOCKED: %s — Equip in Garage!" % item_name, Color(0.35, 1.0, 0.62))


func _toggle_pause() -> void:
	if is_busted:
		return
	is_paused = not is_paused
	_pause_panel.visible = is_paused
	get_tree().paused = is_paused
	if not is_paused:
		Engine.time_scale = 1.0


func _update_health_color() -> void:
	if not _health_fill:
		return
	var r := health / maxf(max_health, 1.0)
	if r > 0.6:
		_health_fill.bg_color = Color(0.24, 0.90, 0.38)
	elif r > 0.3:
		_health_fill.bg_color = Color(0.96, 0.72, 0.16)
	else:
		_health_fill.bg_color = Color(0.95, 0.22, 0.18)


func _refresh() -> void:
	_score_label.text = "$%d" % score
	_heat_label.text = "★".repeat(heat) + "☆".repeat(5 - heat)
	_combo_label.text = "x%d COMBO" % combo if combo > 1 else ""
	_combo_bar.visible = combo > 1 and combo_timer > 0.0
	_health_bar.value = health
	_update_health_color()


func _on_mute_pressed() -> void:
	var audio := get_parent().get_node_or_null("AudioManager")
	if audio and audio.has_method("toggle_mute"):
		var muted: bool = audio.toggle_mute()
		_mute_btn.text = "OFF" if muted else "SFX"
		if _pause_mute_btn:
			_pause_mute_btn.text = "SOUND: OFF" if muted else "SOUND: ON"


func _on_cam_pressed() -> void:
	if _cam_rig and _cam_rig.has_method("cycle_angle"):
		_cam_rig.cycle_angle()


func _on_retry() -> void:
	Engine.time_scale = 1.0
	_hitstop_end_ms = 0
	_cash_out_once()
	get_tree().paused = false
	retry_pressed.emit()
	get_tree().reload_current_scene()


func _on_garage_pressed() -> void:
	Engine.time_scale = 1.0
	_hitstop_end_ms = 0
	_cash_out_once()
	get_tree().paused = false
	get_tree().change_scene_to_file("res://scenes/GarageHub.tscn")
