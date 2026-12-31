extends RigidBody3D

# User-provided raycast RigidBody3D drift controller adapted to our project:
# - Uses +Z forward (matching PorscheModel & CameraRig)
# - Reads exclusively from VirtualInput (one-thumb mobile + W/A/S/D + Space)
# - Preserves VisualPivot tilt, real Porsche taillights, gears, smoke, skid marks, sparks, HUD hooks.
@export_group("Suspension")
@export var rest_dist: float = 0.56
@export var spring_strength: float = 28000.0
@export var spring_damping: float = 2800.0
@export var wheel_radius: float = 0.35

@export_group("Engine & Braking")
@export var engine_power: float = 7600.0
@export var brake_power: float = 12000.0
@export var max_speed: float = 41.0 # m/s (~148 km/h)
@export var throttle_ramp_speed: float = 3.8 # Progressive launch smoothing

@export_group("Air Control (Drift Mode)")
@export var air_pitch_torque: float = 8.0 # Pitch torque while airborne (rad/s^2-ish)
@export var air_roll_torque: float = 6.0 # Roll torque while airborne

@export_group("Steering & Drift Assists")
@export var max_steer_angle: float = 34.0 # degrees
@export var steer_speed: float = 10.0
@export var counter_steer_assist: float = 0.30 # Active ONLY while drifting
@export var turn_yaw_assist: float = 1.45 # Target normal steering yaw rate (rad/s); calmer at high speed
@export var high_speed_grip_turn: float = 0.78 # How strongly velocity follows nose in normal turns (0..1)
@export var drift_angular_damping: float = 2.2 # Prevents uncontrollable spin-outs
@export var max_drift_yaw_rate: float = 2.75

@export_group("Tire Grip Curves")
@export var front_grip_curve: Curve # X: Slip ratio (0..1), Y: Grip multiplier (0..1)
@export var rear_grip_curve: Curve
@export var front_base_grip: float = 1.65
@export var rear_base_grip: float = 1.02
@export var handbrake_rear_grip: float = 0.18

@export_group("Visual Tilt")
@export var max_drift_roll_deg: float = 5.5
@export var max_accel_squat_deg: float = 0.0 # Zero rear-dropping squat so exhaust never clips
@export var max_brake_dive_deg: float = 2.4
@export var rear_clearance_min: float = 0.05 # Hard floor above road/grass surface (meters)
@export var debug_rear_clearance: bool = false

const GEAR_MAX_SPEEDS: Array[float] = [11.0, 19.0, 27.5, 36.0, 44.5, 52.0]
const MAX_SKID_MARKS: int = 480
const SKID_LIFETIME: float = 8.0

@onready var wheels: Array[RayCast3D] = [$WheelFL, $WheelFR, $WheelRL, $WheelRR]
@onready var visual_pivot: Node3D = $VisualPivot
var car_model: Node3D
var _pending_light_keys: Array = []

# Public state read by CameraRig, AudioManager, and GameHUD.
var current_steer_angle: float = 0.0
var is_drifting: bool = false
var is_grounded: bool = false
var drift_intensity: float = 0.0
var slip_angle_deg: float = 0.0
var current_gear: int = 1
var rpm_ratio: float = 0.25
var _boost_timer: float = 0.0

var _drift_hold_time: float = 0.0
var _drift_score_timer: float = 0.0
var _drift_m_accum: float = 0.0
var _air_time: float = 0.0
var _was_grounded: bool = true
var _drift_blend: float = 0.0
var _was_drifting: bool = false
var _last_wall_hit_age: float = 99.0
var _last_hit_pos: Vector3 = Vector3.ZERO
var _last_hit_normal_y: float = 1.0
var _has_wall_contact: bool = false
var _wheel_spin_pivots: Array[Node3D] = []
var _wheel_steer_pivots: Array[Node3D] = []
var _vis_roll: float = 0.0
var _smooth_throttle: float = 0.0
var _base_pivot_y: float = 0.0
var _rear_clear_ray: RayCast3D
var _clear_log_timer: float = 0.0
var _vis_pitch: float = 0.0
var _air_grace_timer: float = 0.0
var _landing_grip_factor: float = 1.0
var _hud: Node
var _smoke_l: GPUParticles3D
var _smoke_r: GPUParticles3D
var _boost_flame: GPUParticles3D
var _sparks: CPUParticles3D
var _spark_cooldown: float = 0.0
var _skid_mm: MultiMesh
var _skid_idx: int = 0
var _skid_ages: PackedFloat32Array = PackedFloat32Array()
var _skid_fade_timer: float = 0.0
var _prev_skid_l: Vector3 = Vector3.ZERO
var _prev_skid_r: Vector3 = Vector3.ZERO
var _has_prev_skid: bool = false
var _smoke_tex: Texture2D
var _rear_light_mats: Array[StandardMaterial3D] = []

# Additive hooks driven by CarVisualAssembler (defaults preserve exact current feel).
var preview_mode: bool = false
var engine_upgrade_mult: float = 1.0
var tire_upgrade_mult: float = 1.0
var boost_upgrade_mult: float = 1.0
var armor_damage_mult: float = 1.0
var active_mode_config: ModeConfig = null
var _pending_smoke_color: Color = Color(0.88, 0.88, 0.90)


func _ready() -> void:
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0, -0.25, 0)
	contact_monitor = true
	max_contacts_reported = 2
	body_entered.connect(_on_body_entered)

	for w in wheels:
		w.add_exception(self)
		w.target_position = Vector3(0.0, -(rest_dist + 0.15), 0.0)

	_rear_clear_ray = RayCast3D.new()
	_rear_clear_ray.position = Vector3(0.0, 0.6, -2.25)
	_rear_clear_ray.target_position = Vector3(0.0, -1.2, 0.0)
	_rear_clear_ray.add_exception(self)
	add_child(_rear_clear_ray)

	_hud = get_parent().get_node_or_null("GameHUD")
	_smoke_l = _make_smoke(Vector3(0.83, 0.42, -1.28))
	_smoke_r = _make_smoke(Vector3(-0.82, 0.42, -1.28))
	set_smoke_color(_pending_smoke_color)
	_boost_flame = _make_boost_flame()
	_sparks = _make_sparks()
	_init_skid_pool()
	if visual_pivot:
		_base_pivot_y = visual_pivot.position.y
	if not car_model and visual_pivot:
		car_model = visual_pivot.get_node_or_null("ActiveCarModel") as Node3D
		if not car_model:
			car_model = visual_pivot.get_node_or_null("PorscheModel") as Node3D
	_find_real_taillights(car_model, _pending_light_keys)
	_setup_mobile_shadow_proxy()
	_setup_wheel_pivots(car_model)


func clear_wheel_pivots() -> void:
	for st in _wheel_steer_pivots:
		if is_instance_valid(st):
			st.free()
	for sp in _wheel_spin_pivots:
		if is_instance_valid(sp):
			var p := sp.get_parent()
			if p and is_instance_valid(p) and p != visual_pivot:
				p.free()
	_wheel_spin_pivots.clear()
	_wheel_steer_pivots.clear()
	_rear_light_mats.clear()


func on_car_model_swapped(new_model: Node3D, rear_light_keys: Array = []) -> void:
	car_model = new_model
	_pending_light_keys = rear_light_keys
	_rear_light_mats.clear()
	if not is_node_ready():
		return
	_find_real_taillights(new_model, rear_light_keys)
	_setup_wheel_pivots(new_model)


func _setup_wheel_pivots(target_model: Node3D = null) -> void:
	if not target_model:
		target_model = car_model
	if not visual_pivot or not target_model:
		return
	var wheel_meshes: Array[MeshInstance3D] = []
	_collect_wheel_meshes(target_model, wheel_meshes)
	if wheel_meshes.is_empty():
		return
	# Group FL/FR/RL/RR by tyre/rim center in VisualPivot-local space (X>0 left, Z>0 front).
	var buckets := {"FL": [], "FR": [], "RL": [], "RR": []}
	var centers := {}
	for mi in wheel_meshes:
		var aabb := mi.mesh.get_aabb()
		var xf_to_piv := visual_pivot.global_transform.affine_inverse() * mi.global_transform
		var local_bb := xf_to_piv * aabb
		# Split merged 4-wheel meshes (e.g. Audi R8 LMS) into FL/FR/RL/RR sub-meshes once.
		if local_bb.size.x > 1.2 and local_bb.size.z > 1.5:
			_split_merged_wheel_mesh(mi, xf_to_piv, buckets, centers)
			continue
		var local_c := local_bb.get_center()
		var key := ("F" if local_c.z >= 0.0 else "R") + ("L" if local_c.x >= 0.0 else "R")
		buckets[key].append(mi)
		var m0: Material = mi.get_active_material(0)
		if m0 is StandardMaterial3D and ("tyre" in m0.resource_name.to_lower() or "tire" in m0.resource_name.to_lower()):
			centers[key] = local_c
		elif not centers.has(key):
			centers[key] = local_c
	for k in ["FL", "FR", "RL", "RR"]:
		if (buckets[k] as Array).is_empty():
			return
	for key in ["FL", "FR", "RL", "RR"]:
		var list: Array = buckets[key]
		var steer_p := Node3D.new()
		steer_p.name = "WheelSteer_" + key
		steer_p.position = centers[key]
		visual_pivot.add_child(steer_p)
		var spin_p := Node3D.new()
		spin_p.name = "WheelSpin_" + key
		steer_p.add_child(spin_p)
		for mi: MeshInstance3D in list:
			mi.reparent(spin_p, true)
		_wheel_spin_pivots.append(spin_p)
		if key.begins_with("F"):
			_wheel_steer_pivots.append(steer_p)


func _split_merged_wheel_mesh(mi: MeshInstance3D, xf_to_piv: Transform3D, buckets: Dictionary, centers: Dictionary) -> void:
	var src := mi.mesh
	var mat: Material = mi.get_active_material(0)
	var arr := src.surface_get_arrays(0)
	if arr.is_empty():
		return
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var idxs: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
	if verts.is_empty():
		return
	var has_norm := norms.size() == verts.size()
	var has_uv := uvs.size() == verts.size()
	var sts := {}
	for k in ["FL", "FR", "RL", "RR"]:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		sts[k] = st
	var counts := {"FL": 0, "FR": 0, "RL": 0, "RR": 0}
	var sum_pos := {"FL": Vector3.ZERO, "FR": Vector3.ZERO, "RL": Vector3.ZERO, "RR": Vector3.ZERO}
	var tri_n := int(float(idxs.size()) / 3.0) if not idxs.is_empty() else int(float(verts.size()) / 3.0)
	for ti in tri_n:
		var i0 := idxs[ti * 3] if not idxs.is_empty() else ti * 3
		var i1 := idxs[ti * 3 + 1] if not idxs.is_empty() else ti * 3 + 1
		var i2 := idxs[ti * 3 + 2] if not idxs.is_empty() else ti * 3 + 2
		var c := xf_to_piv * ((verts[i0] + verts[i1] + verts[i2]) / 3.0)
		var key := ("F" if c.z >= 0.0 else "R") + ("L" if c.x >= 0.0 else "R")
		var st: SurfaceTool = sts[key]
		for vi in [i0, i1, i2]:
			if has_norm:
				st.set_normal(norms[vi])
			if has_uv:
				st.set_uv(uvs[vi])
			st.add_vertex(verts[vi])
		counts[key] += 1
		sum_pos[key] += c
	mi.visible = false
	for k in ["FL", "FR", "RL", "RR"]:
		if counts[k] == 0:
			continue
		var sub_mi := MeshInstance3D.new()
		sub_mi.mesh = (sts[k] as SurfaceTool).commit()
		if mat:
			sub_mi.set_surface_override_material(0, mat)
		sub_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.get_parent().add_child(sub_mi)
		sub_mi.transform = mi.transform
		buckets[k].append(sub_mi)
		var avg_c: Vector3 = sum_pos[k] / float(counts[k])
		if mat is StandardMaterial3D and ("tire" in mat.resource_name.to_lower() or "tread" in mat.resource_name.to_lower()):
			centers[k] = avg_c
		elif not centers.has(k):
			centers[k] = avg_c


func _collect_wheel_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	if node is MeshInstance3D and node.mesh and node.mesh.get_surface_count() > 0:
		var mat: Material = node.get_active_material(0)
		if mat is StandardMaterial3D:
			var mn := mat.resource_name.to_lower()
			var nn := node.name.to_lower()
			if "steering_wheel" in nn:
				return
			var is_wheel := mn.begins_with("mi_tyre_flex") or mn.begins_with("ext_rim") or ("wheel1a" in mn) or ("outer_rim" in mn) or ("inner_rim" in mn) or ("chrome_rim" in mn) or ("wheel_black" in mn) or (mn in ["tire", "tread", "sidewall"]) or ("audi_90_wheel" in mn) or ("tire_goodyear" in mn) or ("tread_slick" in mn) or ("wheel" in nn)
			if is_wheel:
				out.append(node)
	for ch in node.get_children():
		_collect_wheel_meshes(ch, out)


func _setup_mobile_shadow_proxy() -> void:
	if not visual_pivot:
		return
	var proxy := MeshInstance3D.new()
	proxy.name = "ShadowProxy"
	var bm := BoxMesh.new()
	bm.size = Vector3(1.56, 0.76, 3.90)
	proxy.mesh = bm
	proxy.position = Vector3(0.0, 0.54, 0.0)
	proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	visual_pivot.add_child(proxy)
	# Soft ground AO contact shadow so the chassis never looks floating on sunlit asphalt.
	var ao := MeshInstance3D.new()
	ao.name = "ContactAO"
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.45, 5.1)
	var ao_mat := StandardMaterial3D.new()
	ao_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ao_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ao_mat.albedo_color = Color(0.02, 0.03, 0.05, 0.72)
	ao_mat.albedo_texture = _get_smoke_texture()
	ao_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	pm.material = ao_mat
	ao.mesh = pm
	ao.position = Vector3(0.0, 0.04, 0.0)
	ao.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual_pivot.add_child(ao)


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if preview_mode:
		return
	_has_wall_contact = false
	var count := state.get_contact_count()
	for i in count:
		var ny := absf(state.get_contact_local_normal(i).y)
		if ny <= 0.65:
			_last_hit_pos = state.get_contact_collider_position(i)
			_last_hit_normal_y = ny
			_has_wall_contact = true
			if linear_velocity.length() > 3.0:
				_last_wall_hit_age = 0.0
			return
	if count > 0:
		_last_hit_normal_y = absf(state.get_contact_local_normal(0).y)


func apply_garage_stats(eng_m: float, tire_m: float, boost_m: float, armor_m: float, mode_cfg: ModeConfig = null) -> void:
	engine_upgrade_mult = eng_m
	tire_upgrade_mult = tire_m
	boost_upgrade_mult = boost_m
	armor_damage_mult = armor_m
	active_mode_config = mode_cfg


func set_smoke_color(col: Color) -> void:
	_pending_smoke_color = col
	var ramp := Gradient.new()
	ramp.set_color(0, Color(col.r, col.g, col.b, 0.0))
	ramp.add_point(0.14, Color(col.r, col.g, col.b, 0.52))
	ramp.add_point(0.65, Color(col.r, col.g, col.b, 0.24))
	ramp.set_color(ramp.get_point_count() - 1, Color(col.r, col.g, col.b, 0.0))
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	for s in [_smoke_l, _smoke_r]:
		if s and s.process_material is ParticleProcessMaterial:
			(s.process_material as ParticleProcessMaterial).color_ramp = ramp_tex


func set_preview_mode(enabled: bool) -> void:
	preview_mode = enabled
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	freeze = enabled
	set_physics_process(not enabled)
	if _smoke_l:
		_smoke_l.emitting = false
	if _smoke_r:
		_smoke_r.emitting = false
	if _sparks:
		_sparks.emitting = false
	if _boost_flame:
		_boost_flame.emitting = false
	var cam_rig := get_node_or_null("CameraRig") as SpringArm3D
	if cam_rig:
		cam_rig.set_physics_process(not enabled)
		cam_rig.set_process_unhandled_key_input(not enabled)
		var cam := cam_rig.get_node_or_null("Camera3D") as Camera3D
		if cam:
			cam.current = not enabled


func _physics_process(delta: float) -> void:
	if preview_mode:
		return
	if _spark_cooldown > 0.0:
		_spark_cooldown -= delta
	if _boost_timer > 0.0:
		_boost_timer -= delta
	_last_wall_hit_age += delta

	var raw_throttle: float = VirtualInput.throttle - VirtualInput.brake
	var ramp_rate := throttle_ramp_speed if raw_throttle > _smooth_throttle else 10.0
	_smooth_throttle = lerpf(_smooth_throttle, raw_throttle, clampf(ramp_rate * delta, 0.0, 1.0))
	var throttle_input: float = _smooth_throttle
	var steer_input: float = VirtualInput.steer
	var handbrake: bool = VirtualInput.handbrake
	var rev_intent: bool = VirtualInput.reverse_intent

	_handle_steering(steer_input, delta)

	var h_fwd := Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
	var h_vel := Vector3(linear_velocity.x, 0.0, linear_velocity.z)
	var forward_speed := h_vel.dot(h_fwd)
	var lateral_speed := h_vel.dot(global_basis.x)
	var speed := h_vel.length()

	# Honor red-arc reverse immediately (outside the circular pad area, never blocks inside the pad!).
	var do_reverse := rev_intent
	var effective_hb := handbrake and not do_reverse

	if speed > 3.0:
		slip_angle_deg = rad_to_deg(h_fwd.signed_angle_to(h_vel.normalized(), Vector3.UP))
	else:
		slip_angle_deg = 0.0
	var abs_slip := absf(slip_angle_deg)

	# 6-speed automatic gear display & RPM ratio for AudioManager/GameHUD.
	var new_gear := 1
	for i in GEAR_MAX_SPEEDS.size():
		if speed > GEAR_MAX_SPEEDS[i] - 0.5 and i < GEAR_MAX_SPEEDS.size() - 1:
			new_gear = i + 2
	current_gear = new_gear
	var lo := 0.0 if current_gear == 1 else GEAR_MAX_SPEEDS[current_gear - 2]
	var hi := GEAR_MAX_SPEEDS[current_gear - 1]
	rpm_ratio = clampf((speed - lo) / maxf(hi - lo, 1.0), 0.18, 1.0)

	# Drift state with hysteresis (turning hard at speed stays in drift instead of reversing!).
	var handbrake_slide := effective_hb and absf(forward_speed) > 5.0 and absf(steer_input) > 0.06
	if _was_drifting:
		is_drifting = not do_reverse and absf(forward_speed) > 3.5 and (handbrake_slide or absf(lateral_speed) > 2.2)
	else:
		is_drifting = not do_reverse and ((absf(lateral_speed) > 4.0 and absf(forward_speed) > 5.0) or handbrake_slide)
	_drift_blend = lerpf(_drift_blend, 1.0 if is_drifting else 0.0, clampf(7.5 * delta, 0.0, 1.0))
	drift_intensity = lerpf(drift_intensity, clampf(abs_slip / 35.0, 0.35 if handbrake_slide else 0.25, 1.0) if is_drifting else 0.0, clampf(9.0 * delta, 0.0, 1.0))

	if is_drifting:
		_drift_hold_time += delta
		_drift_score_timer += delta
		if _drift_score_timer >= 0.55 and abs_slip >= 12.0 and _hud:
			_drift_score_timer = 0.0
			_hud.add_points(50, "DRIFT!", 0.0)
	else:
		_drift_hold_time = 0.0
		_drift_score_timer = 0.0
	_was_drifting = is_drifting
	_boost_timer = 0.0

	var effective_max_speed := max_speed * lerpf(1.0, engine_upgrade_mult, 0.45)
	var grounded_count := 0
	for i in range(wheels.size()):
		if _process_wheel(wheels[i], i < 2, throttle_input, steer_input, effective_hb, do_reverse, forward_speed, effective_max_speed, delta):
			grounded_count += 1

	# Accurate ground detection with grace buffer
	var is_touching := grounded_count > 0
	if is_touching:
		_air_grace_timer = 0.08
	else:
		_air_grace_timer = maxf(_air_grace_timer - delta, 0.0)

	var grounded := _air_grace_timer > 0.0
	is_grounded = grounded

	# Identical clean airborne physics across all modes: no steering, sideways pulling, or artificial air roll.
	if not grounded:
		_air_time += delta
		_landing_grip_factor = 0.0
		drift_intensity = lerpf(drift_intensity, 0.0, clampf(16.0 * delta, 0.0, 1.0))

		# Airborne stability: STRONG yaw damping to prevent UFO-like cursor steering mid-air.
		# Pitch/roll damped gently for natural flight; yaw killed aggressively.
		var local_av := global_basis.inverse() * angular_velocity
		local_av.y = lerpf(local_av.y, 0.0, clampf(12.0 * delta, 0.0, 1.0))  # kill yaw fast
		local_av.x = lerpf(local_av.x, 0.0, clampf(3.0 * delta, 0.0, 1.0))   # gentle pitch damp
		local_av.z = lerpf(local_av.z, 0.0, clampf(3.0 * delta, 0.0, 1.0))   # gentle roll damp
		angular_velocity = global_basis * local_av
	else:
		if not _was_grounded and _air_time >= 0.45:
			if _hud and _hud.has_method("register_jump"):
				_hud.register_jump(_air_time)
			MissionManager.on_jump()
		_air_time = 0.0
		# Smoothly ramp grip back up on landing over ~0.15s
		_landing_grip_factor = minf(_landing_grip_factor + delta / 0.15, 1.0)
	_was_grounded = grounded

	if is_drifting and grounded and speed > 4.0:
		_drift_m_accum += speed * delta
		if _drift_m_accum >= 2.0:
			MissionManager.on_drift_meters(_drift_m_accum)
			_drift_m_accum = 0.0

	# Smoothly blended normal steering vs speed-scaled drift/donut yaw (zero abrupt cliff).
	if grounded:
		var grip_w := (1.0 - _drift_blend) * _landing_grip_factor
		if grip_w > 0.05 and (speed > 0.8 or absf(throttle_input) > 0.1) and absf(steer_input) > 0.01:
			var spd_ratio := clampf(speed / max_speed, 0.0, 1.0)
			var dir_sign := -1.0 if (forward_speed < -0.5 or (forward_speed <= 0.5 and throttle_input < -0.1)) else 1.0
			var target_yaw := steer_input * dir_sign * lerpf(turn_yaw_assist * 1.35, turn_yaw_assist * 0.62, spd_ratio)
			angular_velocity.y = lerpf(angular_velocity.y, target_yaw, clampf(9.0 * grip_w * delta, 0.0, 1.0))
			if speed > 1.5:
				var turn_delta := angular_velocity.y * delta * high_speed_grip_turn * grip_w
				var bent := h_vel.rotated(Vector3.UP, turn_delta)
				linear_velocity.x = bent.x
				linear_velocity.z = bent.z

		if _drift_blend > 0.05:
			if effective_hb and absf(steer_input) > 0.06:
				# Easing off GAS (or slowing down) tightens the drift curve sharply around hairpins!
				var spd_t := clampf(speed / 38.0, 0.0, 1.0)
				var base_yaw := lerpf(2.35, 1.65, spd_t)
				var gas_tighten := lerpf(1.42, 0.86, clampf(VirtualInput.throttle, 0.0, 1.0))
				var drift_yaw := steer_input * (1.0 if forward_speed >= 0.0 else -1.0) * base_yaw * gas_tighten
				angular_velocity.y = lerpf(angular_velocity.y, drift_yaw, clampf(7.2 * _drift_blend * delta, 0.0, 1.0))
			else:
				angular_velocity.y = lerp(angular_velocity.y, 0.0, clampf(drift_angular_damping * _drift_blend * delta, 0.0, 1.0))
			# Soft hero slip cap (46-54 deg): resist looping backwards while keeping deeper slides alive.
			if abs_slip > 46.0 and forward_speed > 6.0:
				var over := clampf((abs_slip - 46.0) / 14.0, 0.0, 1.0)
				angular_velocity.y = lerpf(angular_velocity.y, signf(slip_angle_deg) * 0.6, clampf(over * 6.0 * delta, 0.0, 1.0))
			angular_velocity.y = clampf(angular_velocity.y, -max_drift_yaw_rate, max_drift_yaw_rate)

	# Spin all 4 visual wheels & steer front wheel pivots (if extracted from PorscheModel).
	var spin_step := (forward_speed / maxf(wheel_radius, 0.1)) * delta
	for sp in _wheel_spin_pivots:
		sp.rotation.x += spin_step
	for st in _wheel_steer_pivots:
		st.rotation.y = current_steer_angle

	# Soft billboard smoke & continuous fading skid marks tied directly to real drifting.
	var show_fx := is_drifting and grounded and _air_time == 0.0
	_smoke_l.emitting = show_fx
	_smoke_r.emitting = show_fx
	if _boost_flame:
		_boost_flame.emitting = _boost_timer > 0.0 and grounded and _air_time == 0.0
	if show_fx:
		var wl := Vector3(wheels[2].global_position.x, 0.038, wheels[2].global_position.z)
		var wr := Vector3(wheels[3].global_position.x, 0.038, wheels[3].global_position.z)
		if not _has_prev_skid:
			_prev_skid_l = wl
			_prev_skid_r = wr
			_has_prev_skid = true
		else:
			var dl := wl.distance_to(_prev_skid_l)
			if dl >= 0.45 and dl < 4.5:
				_stamp_skid_seg(_prev_skid_l, wl)
				_prev_skid_l = wl
			elif dl >= 4.5:
				_prev_skid_l = wl
			var dr := wr.distance_to(_prev_skid_r)
			if dr >= 0.45 and dr < 4.5:
				_stamp_skid_seg(_prev_skid_r, wr)
				_prev_skid_r = wr
			elif dr >= 4.5:
				_prev_skid_r = wr
	else:
		_has_prev_skid = false

	# Fade aged skid segments at 10 Hz (negligible CPU cost, single MultiMesh draw call).
	_skid_fade_timer += delta
	if _skid_fade_timer >= 0.1:
		var step_dt := _skid_fade_timer
		_skid_fade_timer = 0.0
		for i in MAX_SKID_MARKS:
			var age := _skid_ages[i]
			if age > 0.0:
				age = maxf(age - step_dt, 0.0)
				_skid_ages[i] = age
				var a := clampf(age / SKID_LIFETIME, 0.0, 1.0) * 0.54
				_skid_mm.set_instance_color(i, Color(0.05, 0.05, 0.06, a))

	# Real Porsche curved rear taillights glow on brake or drift.
	var glow := 5.5 if (VirtualInput.brake > 0.0 or is_drifting) else 0.55
	for rm in _rear_light_mats:
		rm.emission_energy_multiplier = glow

	# Visual-only body roll & clamped squat on VisualPivot (lifts slightly so rear bumper never clips).
	var roll_drive := clampf(lateral_speed / 12.0, -1.0, 1.0)
	var goal_roll := deg_to_rad(-roll_drive * max_drift_roll_deg) if (is_drifting and grounded) else deg_to_rad(-steer_input * clampf(speed / max_speed, 0.0, 1.0) * 2.2)
	var goal_pitch := 0.0
	if VirtualInput.brake > 0.0 and not is_drifting and forward_speed > 2.0 and grounded:
		goal_pitch = deg_to_rad(max_brake_dive_deg)
	elif throttle_input > 0.0 and speed < 24.0 and grounded:
		goal_pitch = deg_to_rad(-max_accel_squat_deg)
	_vis_roll = lerpf(_vis_roll, goal_roll, clampf(9.0 * delta, 0.0, 1.0))
	_vis_pitch = lerpf(_vis_pitch, goal_pitch, clampf(8.0 * delta, 0.0, 1.0))
	if visual_pivot:
		visual_pivot.rotation = Vector3(_vis_pitch, 0.0, _vis_roll)
		var target_y := _base_pivot_y + absf(sin(_vis_pitch)) * 2.3
		# Hard rear-axle & rear-bumper ground-clearance floor (prevents high-speed/grass sink).
		var max_ground_y := -999.0
		if wheels[2].is_colliding():
			max_ground_y = maxf(max_ground_y, wheels[2].get_collision_point().y)
		if wheels[3].is_colliding():
			max_ground_y = maxf(max_ground_y, wheels[3].get_collision_point().y)
		if _rear_clear_ray and _rear_clear_ray.is_colliding():
			max_ground_y = maxf(max_ground_y, _rear_clear_ray.get_collision_point().y)
		if max_ground_y > -500.0 and grounded:
			var min_world_y := max_ground_y + rear_clearance_min
			var local_floor := min_world_y - global_position.y
			target_y = maxf(target_y, local_floor)
			if debug_rear_clearance:
				_clear_log_timer += delta
				if _clear_log_timer >= 0.5:
					_clear_log_timer = 0.0
					print("rear_clearance=", snappedf((global_position.y + target_y) - max_ground_y, 0.001), "m spd=", int(speed * 3.6), "km/h")
		visual_pivot.position.y = target_y


func _handle_steering(steer_input: float, delta: float) -> void:
	var target_angle := deg_to_rad(steer_input * max_steer_angle)

	# Counter-steer assist ONLY during active drift so it never fights normal A/D steering!
	if is_drifting and linear_velocity.length() > 4.0 and counter_steer_assist > 0.0:
		var local_vel := global_basis.inverse() * linear_velocity
		var drift_angle := atan2(local_vel.x, absf(local_vel.z))
		target_angle += drift_angle * counter_steer_assist

	target_angle = clampf(target_angle, -deg_to_rad(max_steer_angle), deg_to_rad(max_steer_angle))
	current_steer_angle = lerp(current_steer_angle, target_angle, clampf(steer_speed * delta, 0.0, 1.0))

	# Rotate front wheel raycasts.
	wheels[0].rotation.y = current_steer_angle
	wheels[1].rotation.y = current_steer_angle


func _process_wheel(wheel: RayCast3D, is_front: bool, throttle: float, steer_input: float, handbrake: bool, rev_intent: bool, forward_speed: float, effective_max_speed: float, delta: float) -> bool:
	if not wheel.is_colliding():
		return false

	var hit_point := wheel.get_collision_point()
	var hit_normal := wheel.get_collision_normal()
	var force_offset := hit_point - global_position

	# 1. SUSPENSION FORCE (Hooke's Law + Damping, slightly stiffer rear to prevent squat clipping).
	var current_dist := wheel.global_position.distance_to(hit_point)
	var compression := clampf((rest_dist - current_dist) / rest_dist, 0.0, 1.0)
	var point_vel := _get_point_velocity(hit_point)
	var spring_vel := point_vel.dot(wheel.global_basis.y)
	var eff_spring := spring_strength * (1.18 if not is_front else 1.0)
	var suspension_force := maxf((compression * eff_spring) - (spring_vel * spring_damping), 0.0)

	apply_force(hit_normal * suspension_force, force_offset)

	# Update visual wheel mesh position if attached as first child.
	if wheel.get_child_count() > 0:
		var mesh := wheel.get_child(0) as Node3D
		mesh.position.y = -(current_dist - wheel_radius)

	# 2. LATERAL TIRE FRICTION (Slip Curve Lookup, +Z forward axis).
	var wheel_right := wheel.global_basis.x
	var wheel_forward := wheel.global_basis.z

	var lat_vel := point_vel.dot(wheel_right)
	var long_vel := point_vel.dot(wheel_forward)
	var total_speed := Vector2(lat_vel, long_vel).length()

	var slip_ratio := 0.0
	if total_speed > 0.5:
		slip_ratio = clampf(absf(lat_vel) / total_speed, 0.0, 1.0)

	var grip_factor := (front_base_grip if is_front else rear_base_grip) * tire_upgrade_mult * (active_mode_config.drift_grip_multiplier if active_mode_config else 1.0)
	var active_curve := front_grip_curve if is_front else rear_grip_curve
	if active_curve:
		grip_factor = active_curve.sample(slip_ratio) * grip_factor

	# Reduce rear lateral grip when handbrake is pulled to initiate drift.
	if not is_front and handbrake:
		grip_factor *= handbrake_rear_grip

	var max_lat_force := suspension_force * grip_factor
	var desired_lat_accel := -lat_vel / maxf(delta, 0.0001)
	var lat_force := clampf(desired_lat_accel * (mass * 0.25), -max_lat_force, max_lat_force)

	apply_force(wheel_right * lat_force, force_offset)

	# 3. LONGITUDINAL DRIVE, LIVE DRIFT+GAS CONTROL & LOW RED-ARC REVERSE.
	var eff_engine := engine_power * engine_upgrade_mult * (active_mode_config.engine_force_multiplier if active_mode_config else 1.0)
	var drive_offset := Vector3(force_offset.x, force_offset.y * 0.55, force_offset.z)
	if not is_front:
		if rev_intent:
			# Past the red circular arc: immediate brake -> smooth capped reverse.
			if forward_speed > 2.0:
				apply_force(wheel_forward * (-brake_power * 1.15), drive_offset)
			elif forward_speed > -18.0:
				apply_force(wheel_forward * (-eff_engine * 0.82), drive_offset)
		elif handbrake and absf(steer_input) > 0.06 and forward_speed > 2.5:
			# Simultaneous DRIFT + GAS: live throttle powers wide slides; easing off GAS slows & curls tighter!
			var live_gas := clampf(VirtualInput.throttle, 0.0, 1.0)
			if live_gas > 0.05 and forward_speed < effective_max_speed:
				apply_force(wheel_forward * (eff_engine * lerpf(0.18, 1.12, live_gas)), drive_offset)
			var ease_scrub := (1.0 - live_gas) * 0.16
			if ease_scrub > 0.01:
				apply_force(wheel_forward * (-signf(long_vel) * brake_power * ease_scrub), drive_offset)
		elif handbrake and absf(steer_input) <= 0.06 and forward_speed > 2.5:
			# Straight down inside lower zone: gentle-to-firm slowdown proportional to eased GAS.
			var hb_pct := 0.10 + 0.55 * (1.0 - clampf(VirtualInput.throttle, 0.0, 1.0))
			apply_force(wheel_forward * (-signf(long_vel) * brake_power * hb_pct), drive_offset)
		elif throttle > 0.0 and forward_speed < effective_max_speed:
			apply_force(wheel_forward * (throttle * eff_engine), drive_offset)
		elif throttle < 0.0 and forward_speed > 0.5:
			# Keyboard S gentle brake fallback before reverse.
			apply_force(wheel_forward * (throttle * brake_power * 0.50), drive_offset)

	return true


func _get_point_velocity(point: Vector3) -> Vector3:
	return linear_velocity + angular_velocity.cross(point - global_position)


func _find_real_taillights(node: Node, extra_keys: Array = []) -> void:
	if not node:
		return
	if node is MeshInstance3D and node.mesh:
		# Disable real-time shadows on high-poly car submeshes (12-tri ShadowProxy handles it).
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for si in node.mesh.get_surface_count():
			var mat: Material = node.get_active_material(si)
			if mat is StandardMaterial3D:
				var mname := mat.resource_name.to_lower()
				var is_tail := ("emissive_light_rear" in mname) or ("glass_emissive_rear" in mname)
				if not is_tail:
					for k in extra_keys:
						if str(k).to_lower() == mname:
							is_tail = true
							break
				if is_tail:
					var dup := mat.duplicate() as StandardMaterial3D
					dup.emission_enabled = true
					dup.emission = Color(1.0, 0.06, 0.04)
					dup.emission_energy_multiplier = 0.5
					node.set_surface_override_material(si, dup)
					_rear_light_mats.append(dup)
				elif "ext_windows" in mname:
					# Opaque glossy tint hides removed interior meshes cleanly.
					var glass := StandardMaterial3D.new()
					glass.albedo_color = Color(0.05, 0.07, 0.11, 1.0)
					glass.roughness = 0.08
					glass.metallic = 0.45
					node.set_surface_override_material(si, glass)
	for ch in node.get_children():
		_find_real_taillights(ch, extra_keys)


func _get_smoke_texture() -> Texture2D:
	if _smoke_tex:
		return _smoke_tex
	# Soft 128x128 cloud-modulated radial alpha texture (computed once, cached).
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 42
	noise.frequency = 0.045
	noise.fractal_octaves = 3
	var half := float(sz) * 0.5
	for y in sz:
		for x in sz:
			var dx := (float(x) + 0.5 - half) / half
			var dy := (float(y) + 0.5 - half) / half
			var r := sqrt(dx * dx + dy * dy)
			var falloff := pow(clampf(1.0 - r, 0.0, 1.0), 1.65)
			var n := 0.65 + 0.35 * noise.get_noise_2d(float(x), float(y))
			var a := clampf(falloff * n * 0.72, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_smoke_tex = ImageTexture.create_from_image(img)
	return _smoke_tex


func _make_smoke(local_pos: Vector3) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.position = local_pos
	p.emitting = false
	p.amount = 28
	p.lifetime = 0.90
	p.local_coords = false

	var proc := ParticleProcessMaterial.new()
	proc.direction = Vector3(0.0, 0.85, -0.35)
	proc.spread = 38.0
	proc.initial_velocity_min = 0.6
	proc.initial_velocity_max = 1.6
	proc.gravity = Vector3(0.0, 1.1, 0.0)
	proc.damping_min = 0.8
	proc.damping_max = 1.5
	proc.angle_min = -180.0
	proc.angle_max = 180.0
	proc.scale_min = 0.95
	proc.scale_max = 1.55
	var sc_curve := Curve.new()
	sc_curve.add_point(Vector2(0.0, 0.55))
	sc_curve.add_point(Vector2(0.35, 1.55))
	sc_curve.add_point(Vector2(1.0, 2.75))
	var sc_tex := CurveTexture.new()
	sc_tex.curve = sc_curve
	proc.scale_curve = sc_tex
	p.process_material = proc

	var q := QuadMesh.new()
	q.size = Vector2(1.35, 1.35)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = _get_smoke_texture()
	q.material = mat
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


func _make_boost_flame() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.position = Vector3(0.0, 0.24, -2.18)
	p.emitting = false
	p.amount = 16
	p.lifetime = 0.12
	p.local_coords = true

	var proc := ParticleProcessMaterial.new()
	proc.direction = Vector3(0.0, 0.0, -1.0)
	proc.spread = 8.0
	proc.initial_velocity_min = 5.5
	proc.initial_velocity_max = 8.5
	proc.gravity = Vector3.ZERO
	proc.scale_min = 0.8
	proc.scale_max = 1.2
	var sc_curve := Curve.new()
	sc_curve.add_point(Vector2(0.0, 1.0))
	sc_curve.add_point(Vector2(1.0, 0.05))
	var sc_tex := CurveTexture.new()
	sc_tex.curve = sc_curve
	proc.scale_curve = sc_tex
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.55, 0.90, 1.0, 0.95))
	ramp.add_point(0.45, Color(1.0, 0.58, 0.15, 0.75))
	ramp.set_color(ramp.get_point_count() - 1, Color(1.0, 0.25, 0.05, 0.0))
	var ramp_tex := GradientTexture1D.new()
	ramp_tex.gradient = ramp
	proc.color_ramp = ramp_tex
	p.process_material = proc

	var q := QuadMesh.new()
	q.size = Vector2(0.18, 0.18)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = _get_smoke_texture()
	q.material = mat
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


func _make_sparks() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = 18
	p.lifetime = 0.35
	p.local_coords = false
	p.top_level = true
	p.direction = Vector3(0.0, 1.0, 0.0)
	p.spread = 70.0
	p.initial_velocity_min = 6.0
	p.initial_velocity_max = 14.0
	p.gravity = Vector3(0.0, -24.0, 0.0)
	var bm := BoxMesh.new()
	bm.size = Vector3(0.09, 0.09, 0.32)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.78, 0.22)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.65, 0.15)
	mat.emission_energy_multiplier = 3.5
	bm.material = mat
	p.mesh = bm
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p


func _on_body_entered(body: Node) -> void:
	if body.name == "Ground" or body.name == "Floor":
		return
	if not _has_wall_contact or _last_hit_normal_y > 0.65:
		return
	_last_wall_hit_age = 0.0
	if _spark_cooldown > 0.0 or linear_velocity.length() < 5.0:
		return
	_spark_cooldown = 0.18
	if _sparks:
		_sparks.global_position = _last_hit_pos
		_sparks.restart()
		_sparks.emitting = true
	var audio := get_parent().get_node_or_null("AudioManager")
	if audio and audio.has_method("play_impact"):
		audio.play_impact(clampf(linear_velocity.length() / 22.0, 0.25, 1.0))


func _init_skid_pool() -> void:
	_skid_mm = MultiMesh.new()
	_skid_mm.transform_format = MultiMesh.TRANSFORM_3D
	_skid_mm.use_colors = true
	var q := PlaneMesh.new()
	q.size = Vector2(0.34, 1.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.WHITE
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.92
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	q.material = mat
	_skid_mm.mesh = q
	_skid_mm.instance_count = MAX_SKID_MARKS
	_skid_ages.resize(MAX_SKID_MARKS)
	var hidden := Transform3D(Basis.IDENTITY, Vector3(0.0, -50.0, 0.0))
	for i in MAX_SKID_MARKS:
		_skid_mm.set_instance_transform(i, hidden)
		_skid_mm.set_instance_color(i, Color(0.05, 0.05, 0.06, 0.0))
		_skid_ages[i] = 0.0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "SkidMarks"
	mmi.multimesh = _skid_mm
	mmi.top_level = true
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.global_transform = Transform3D.IDENTITY
	add_child(mmi)


func _stamp_skid_seg(a: Vector3, b: Vector3) -> void:
	var diff := b - a
	var seg_len := diff.length()
	if seg_len < 0.05:
		return
	var mid := (a + b) * 0.5
	var yaw := atan2(diff.x, diff.z)
	var bas := Basis.from_euler(Vector3(0.0, yaw, 0.0)).scaled_local(Vector3(1.0, 1.0, seg_len + 0.01))
	_skid_mm.set_instance_transform(_skid_idx, Transform3D(bas, mid))
	_skid_mm.set_instance_color(_skid_idx, Color(0.05, 0.05, 0.06, 0.54))
	_skid_ages[_skid_idx] = SKID_LIFETIME
	_skid_idx = (_skid_idx + 1) % MAX_SKID_MARKS
