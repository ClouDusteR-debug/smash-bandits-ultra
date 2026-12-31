class_name ModeConfig
extends Resource

# Shared mode tuning profile so Police Chase, Drift, Racing, Car Fight, and Car Football
# can all reuse the exact same PlayerCar.tscn with zero duplicate car scenes.
@export var mode_id: String = "police_chase"
@export var display_name: String = "Police Chase"
@export var drift_grip_multiplier: float = 1.0
@export var engine_force_multiplier: float = 1.0
@export var ram_damage_multiplier: float = 1.0
@export var allow_jump_flip: bool = false
@export var enable_police: bool = true
