extends Node

# Real recorded MP3 audio manager (Android-safe bus unlock, audible levels, auto-loop).
const SFX_ENGINE := preload("res://assets/audio/engine_loop.mp3")
const SFX_BOOST := preload("res://assets/audio/engine_boost.mp3")
const SFX_SCREECH := preload("res://assets/audio/tire_screech.mp3")

var _player_node: RigidBody3D
var _player_ctrl: Node
var _engine_p: AudioStreamPlayer
var _screech_p: AudioStreamPlayer
var _boost_p: AudioStreamPlayer
var _impact_p: AudioStreamPlayer
var _impact_cooldown: float = 0.0
var is_muted: bool = false
var _smooth_pitch: float = 0.80
var _smooth_eng_vol: float = -6.0
var _smooth_scr_vol: float = -40.0


func _ready() -> void:
	# Ensure Master bus is unmuted and at full level on Android.
	AudioServer.set_bus_mute(0, false)
	AudioServer.set_bus_volume_db(0, 0.0)

	_player_ctrl = get_parent().get_node_or_null("PlayerCar")
	_player_node = get_parent().get_node_or_null("PlayerCar/PhysicsBall") as RigidBody3D
	if not _player_node:
		_player_node = _player_ctrl as RigidBody3D

	var eng_res := SFX_ENGINE.duplicate() as AudioStreamMP3
	if eng_res:
		eng_res.loop = true
	var scr_res := SFX_SCREECH.duplicate() as AudioStreamMP3
	if scr_res:
		scr_res.loop = true

	_engine_p = AudioStreamPlayer.new()
	_engine_p.bus = "Master"
	_engine_p.stream = eng_res
	_engine_p.volume_db = -6.0
	_engine_p.finished.connect(func(): _engine_p.play())
	add_child(_engine_p)
	_engine_p.play()

	_screech_p = AudioStreamPlayer.new()
	_screech_p.bus = "Master"
	_screech_p.stream = scr_res
	_screech_p.volume_db = -40.0
	_screech_p.finished.connect(func(): _screech_p.play())
	add_child(_screech_p)
	_screech_p.play()

	_boost_p = AudioStreamPlayer.new()
	_boost_p.bus = "Master"
	_boost_p.stream = SFX_BOOST
	_boost_p.volume_db = -2.5
	add_child(_boost_p)

	_impact_p = AudioStreamPlayer.new()
	_impact_p.bus = "Master"
	_impact_p.stream = _make_impact_wav()
	_impact_p.volume_db = -3.0
	add_child(_impact_p)


func _make_impact_wav() -> AudioStreamWAV:
	# Compact 0.22s mono 16-bit PCM crash thud + metallic crunch (zero external files).
	var rate := 22050
	var count := int(rate * 0.22)
	var data := PackedByteArray()
	data.resize(count * 2)
	var phase := 0.0
	var lp := 0.0
	for i in count:
		var t := float(i) / float(rate)
		var env_low := exp(-t * 22.0)
		var env_noise := exp(-t * 15.0)
		var freq := lerpf(135.0, 42.0, minf(t / 0.14, 1.0))
		phase += TAU * freq / float(rate)
		var thud := sin(phase) * env_low * 0.72
		var raw_n := randf_range(-1.0, 1.0)
		lp = lerpf(lp, raw_n, 0.35)
		var crunch := (lp * 0.55 + raw_n * 0.18) * env_noise
		var sample := int(clampf(thud + crunch, -1.0, 1.0) * 28000.0)
		data.encode_s16(i * 2, sample)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.data = data
	return wav


func toggle_mute() -> bool:
	is_muted = not is_muted
	AudioServer.set_bus_mute(0, is_muted)
	return is_muted


func play_impact(strength: float = 1.0) -> void:
	if is_muted or not _impact_p or _impact_cooldown > 0.0:
		return
	_impact_cooldown = 0.14
	var s := clampf(strength, 0.25, 1.0)
	_impact_p.volume_db = lerpf(-13.0, -2.0, s)
	_impact_p.pitch_scale = randf_range(0.84, 1.18)
	_impact_p.play()


func play_boost() -> void:
	if _boost_p:
		_boost_p.pitch_scale = randf_range(0.96, 1.06)
		_boost_p.play()


func _process(delta: float) -> void:
	if _impact_cooldown > 0.0:
		_impact_cooldown -= delta
	if not _player_node:
		return
	# Restart players if Android paused/stopped them on app focus.
	if _engine_p and not _engine_p.playing:
		_engine_p.play()
	if _screech_p and not _screech_p.playing:
		_screech_p.play()

	var speed := _player_node.linear_velocity.length()
	var spd_ratio := clampf(speed / 48.0, 0.0, 1.0)
	var rpm: float = _player_node.rpm_ratio if _player_node.get("rpm_ratio") != null else spd_ratio
	var gas := VirtualInput.throttle > 0.1

	# Deeper, throaty engine pitch range (0.48..0.96) so it sounds like a sports car, NOT a siren!
	var target_pitch := lerpf(0.48, 0.96, clampf(rpm * 0.55 + spd_ratio * 0.45, 0.0, 1.0))
	var target_eng_vol := lerpf(-8.0, -3.0, spd_ratio) if gas else lerpf(-14.0, -7.5, spd_ratio)
	_smooth_pitch = lerpf(_smooth_pitch, target_pitch, clampf(8.0 * delta, 0.0, 1.0))
	_smooth_eng_vol = lerpf(_smooth_eng_vol, target_eng_vol, clampf(8.0 * delta, 0.0, 1.0))
	_engine_p.pitch_scale = _smooth_pitch
	_engine_p.volume_db = _smooth_eng_vol

	# Mute tire screech completely when airborne!
	var ctrl: Node = _player_ctrl if _player_ctrl else _player_node
	var grounded: bool = ctrl.get("is_grounded") == true
	var d_int: float = ctrl.drift_intensity if ctrl.get("drift_intensity") != null else (0.75 if ctrl.get("is_drifting") == true else 0.0)
	var target_scr_vol := lerpf(-18.0, -5.0, d_int) if (grounded and d_int > 0.10 and speed > 5.0) else -45.0
	_smooth_scr_vol = lerpf(_smooth_scr_vol, target_scr_vol, clampf(12.0 * delta, 0.0, 1.0))
	_screech_p.volume_db = _smooth_scr_vol
	_screech_p.pitch_scale = lerpf(0.92, 1.15, d_int)
