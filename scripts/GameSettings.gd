class_name GameSettings
extends Resource

# Central arcade handling profile inspired by classic Need for Speed: Most Wanted (2005)
# Porsche 911 GT-style tuning (original values — NOT copied from EA binary files).
# Edit any value here or in PlayerCar -> CarController -> Settings inside the Inspector.

@export_group("Engine & 6-Speed Gearbox")
@export var max_engine_force: float = 1620.0
@export var reverse_force: float = 650.0
@export var top_speed_ms: float = 52.0 # ~187 km/h arcade scale
## Top speed (m/s) for each of the 6 automatic gears (G1..G6).
@export var gear_max_speeds: Array[float] = [11.0, 19.0, 27.5, 36.0, 44.5, 52.0]
## Torque multiplier per gear (punches hard in G1-G3, smooth top end in G5-G6).
@export var gear_torque_mults: Array[float] = [1.38, 1.24, 1.12, 1.0, 0.88, 0.78]
@export var shift_dip_duration: float = 0.09
@export var boost_torque_mult: float = 1.55

@export_group("Braking & E-Brake")
@export var foot_brake_force: float = 52.0
@export var ebrake_entry_pulse: float = 1.8 # brief weight shift pulse on drift entry
@export var ebrake_entry_duration: float = 0.08
@export var aero_downforce: float = 14.0

@export_group("Steering Response")
@export var max_steer_low_speed: float = 0.42
@export var min_steer_high_speed: float = 0.13
@export var steer_falloff_speed: float = 32.0
@export var steer_in_speed: float = 8.5
@export var steer_return_speed: float = 15.0

@export_group("Grip & Drift (MW Controlled Slide)")
@export var auto_power_slide: bool = true
@export var min_drift_speed: float = 10.0
@export var auto_slide_speed: float = 19.0
@export var grip_front_slip: float = 4.3
@export var grip_rear_slip: float = 3.9
@export var drift_front_slip: float = 3.9
@export var drift_rear_slip_min: float = 1.28
@export var drift_rear_slip_max: float = 1.68
@export var grip_angular_damp: float = 2.2
@export var drift_angular_damp: float = 1.65
@export var drift_engine_mult: float = 1.25
@export var drift_entry_kick: float = 0.30
@export var target_slip_min_deg: float = 14.0
@export var target_slip_max_deg: float = 32.0
@export var max_drift_yaw_rate: float = 1.45
@export var arc_carve_force: float = 680.0
@export var recovery_duration: float = 0.30
@export var exit_boost_max: float = 0.55

@export_group("Visual Tilt")
@export var max_drift_roll_deg: float = 5.5
@export var max_accel_squat_deg: float = 2.6
@export var max_brake_dive_deg: float = 2.4
@export var squat_drop_y: float = 0.045
