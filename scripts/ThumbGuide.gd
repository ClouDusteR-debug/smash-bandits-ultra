extends Control

# Wide circular thumb pad:
# - Extended GAS area covers top all the way down through the DRIFT zone to the REV curve.
# - Shifted-down DRIFT area overlays the lower GAS zone (control both DRIFT & GAS together).
# - Bold red REV curve sits low at the bottom edge.
var _was_active: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	var active := VirtualInput.touch_active
	if active or _was_active:
		_was_active = active
		queue_redraw()


func _draw() -> void:
	if not VirtualInput.touch_active:
		return
	var origin: Vector2 = VirtualInput.touch_origin
	var pad_r: float = VirtualInput.PAD_RADIUS_PX
	var rev_r: float = VirtualInput.REV_RADIUS_PX
	var drift_y: float = VirtualInput.DRIFT_START_Y
	var rev_y: float = VirtualInput.REV_MIN_Y
	var diff: Vector2 = (VirtualInput.touch_current - origin).limit_length(pad_r)
	var font: Font = ThemeDB.fallback_font

	# Feather-light ghosted outlines (~20% opacity) that brighten on active drag.
	var active_boost := 1.0 if (VirtualInput.steer != 0.0 or VirtualInput.handbrake or VirtualInput.reverse_intent) else 0.65
	draw_arc(origin, pad_r, 0.0, TAU, 56, Color(1.0, 1.0, 1.0, 0.22 * active_boost), 1.6, true)

	# Subtle extended GAS halo (reaches down through DRIFT without hiding the car).
	var gas_center := origin + Vector2(0.0, 8.0)
	var gas_max_r := rev_r * 0.90
	draw_circle(gas_center, gas_max_r, Color(0.13, 0.83, 0.93, (0.02 + VirtualInput.throttle * 0.04) * active_boost))
	if VirtualInput.throttle > 0.02:
		var active_r := lerpf(24.0, gas_max_r, sqrt(VirtualInput.throttle))
		draw_arc(gas_center, active_r, 0.0, TAU, 48, Color(0.13, 0.83, 0.93, 0.28 * active_boost), 1.5, true)

	# Shifted-down DRIFT area overlapping the lower portion of GAS (ghosted amber band).
	var d_half_w := sqrt(maxf(rev_r * rev_r - drift_y * drift_y, 0.0)) * 0.92
	var d_h := maxf(rev_y - drift_y + 4.0, 20.0)
	var drift_poly := PackedVector2Array([
		origin + Vector2(-d_half_w, drift_y),
		origin + Vector2(d_half_w, drift_y),
		origin + Vector2(d_half_w * 0.72, drift_y + d_h),
		origin + Vector2(-d_half_w * 0.72, drift_y + d_h),
	])
	var drift_engaged := VirtualInput.handbrake and absf(VirtualInput.steer) >= 0.30
	draw_colored_polygon(drift_poly, Color(0.98, 0.75, 0.14, 0.22 if drift_engaged else 0.05))
	draw_line(origin + Vector2(-d_half_w, drift_y), origin + Vector2(d_half_w, drift_y), Color(0.98, 0.75, 0.14, 0.65 if drift_engaged else 0.26), 1.8 if drift_engaged else 1.4, true)

	# Subtle center reference cross-tick.
	draw_arc(origin, 14.0, 0.0, TAU, 20, Color(1.0, 1.0, 1.0, 0.20), 1.2, true)

	# Lowered RED circular REV curve right below the DRIFT/GAS area.
	var rev_ang := asin(clampf(rev_y / rev_r, 0.0, 1.0))
	draw_arc(origin, rev_r, rev_ang, PI - rev_ang, 40, Color(1.0, 0.22, 0.22, 0.85 if VirtualInput.reverse_intent else 0.45), 3.2, true)

	if font:
		draw_string(font, origin + Vector2(-20.0, -rev_r * 0.76), "GAS", HORIZONTAL_ALIGNMENT_CENTER, 40.0, 12, Color(0.65, 0.95, 1.0, 0.55))
		draw_string(font, origin + Vector2(-42.0, drift_y + 24.0), "DRIFT + GAS", HORIZONTAL_ALIGNMENT_CENTER, 84.0, 11, Color(0.98, 0.80, 0.42, 0.62))
		draw_string(font, origin + Vector2(-20.0, rev_r + 17.0), "REV", HORIZONTAL_ALIGNMENT_CENTER, 40.0, 12, Color(1.0, 0.42, 0.40, 0.70))

	# Thumb knob reflects active zone (cyan=grip, amber=pull-back+steer drift, red=rev).
	var knob_col := Color(0.13, 0.83, 0.93, 0.78)
	if VirtualInput.reverse_intent:
		knob_col = Color(1.0, 0.22, 0.22, 0.90)
	elif drift_engaged:
		knob_col = Color(0.98, 0.75, 0.14, 0.92)
	draw_circle(origin + diff, 22.0, knob_col)
	draw_arc(origin + diff, 22.0, 0.0, TAU, 28, Color(1.0, 1.0, 1.0, 0.65), 2.0, true)
