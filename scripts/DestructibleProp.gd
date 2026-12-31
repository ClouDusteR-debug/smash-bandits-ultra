extends Node3D
class_name DestructibleProp

# Swap-on-Impact Destructible Prop System
# Optimized for mobile: Static/Area3D idle state, converts to RigidBody3D debris on hit.

@export_group("Prop Settings")
@export var points: int = 100
@export var label_text: String = "SMASH!"
@export var shake_amount: float = 0.15
@export var min_impact_speed_kmh: float = 15.0

@export_group("Visuals & Debris")
@export var static_mesh: MeshInstance3D
@export var debris_scene: PackedScene # Optional explicit debris prefab
@export var particle_effect: GPUParticles3D

@export_group("Audio")
@export var smash_sound_pitch: float = 1.0

var _is_smashed: bool = false
@onready var _area: Area3D = $Area3D

func _ready() -> void:
	if _area:
		_area.body_entered.connect(_on_body_entered)
	if not static_mesh and has_node("StaticMesh"):
		static_mesh = $StaticMesh as MeshInstance3D

func _on_body_entered(body: Node) -> void:
	if _is_smashed:
		return

	# Check if it's the player car
	var player_car: RigidBody3D = null
	if body.name == "PlayerCar" and body is RigidBody3D:
		player_car = body as RigidBody3D
	elif body.get_parent() and body.get_parent().name == "PlayerCar" and body.get_parent() is RigidBody3D:
		player_car = body.get_parent() as RigidBody3D

	if not player_car:
		return

	# Check speed
	var speed_kmh := player_car.linear_velocity.length() * 3.6
	if speed_kmh < min_impact_speed_kmh:
		return

	smash(player_car.linear_velocity)

func smash(impact_velocity: Vector3) -> void:
	_is_smashed = true

	# 1. Trigger HUD Rewards
	var hud := get_tree().current_scene.get_node_or_null("GameHUD")
	if hud and hud.has_method("add_points"):
		hud.add_points(points, label_text, shake_amount)

	# 2. Trigger Heat / Mission updates
	if MissionManager.has_method("on_prop_smashed"):
		MissionManager.on_prop_smashed()

	var heat_mgr := get_tree().current_scene.get_node_or_null("PoliceHeatManager")
	if heat_mgr and heat_mgr.has_method("notify_player_action"):
		heat_mgr.call("notify_player_action", true)

	# 3. Audio
	var audio := get_tree().current_scene.get_node_or_null("AudioManager")
	if audio and audio.has_method("play_impact"):
		audio.play_impact(clampf(impact_velocity.length() / 30.0, 0.5, 1.2))

	# 4. Hide Static Mesh
	if static_mesh:
		static_mesh.visible = false

	# 5. Disable Collision
	if _area:
		_area.monitoring = false
		_area.monitorable = false

	# 6. Particle Burst
	if particle_effect:
		particle_effect.reparent(get_tree().current_scene)
		particle_effect.emitting = true
		get_tree().create_timer(2.0).timeout.connect(particle_effect.queue_free)

	# 7. Spawn Debris
	_spawn_debris(impact_velocity)

	# 8. Clean up root prop after delay
	get_tree().create_timer(4.0).timeout.connect(queue_free)

func _spawn_debris(impact_velocity: Vector3) -> void:
	var debris_node: Node3D = null

	if debris_scene:
		debris_node = debris_scene.instantiate() as Node3D
	elif static_mesh:
		# Fallback: create a quick dynamic duplicate of the static mesh
		var rb := RigidBody3D.new()
		rb.mass = 5.0
		var mesh_dup := static_mesh.duplicate() as MeshInstance3D
		mesh_dup.visible = true
		rb.add_child(mesh_dup)

		# Add basic box collision
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(1.0, 1.0, 1.0) # generic size
		col.shape = box
		rb.add_child(col)

		debris_node = rb

	if debris_node:
		get_tree().current_scene.add_child(debris_node)
		debris_node.global_transform = global_transform

		if debris_node is RigidBody3D:
			var rb := debris_node as RigidBody3D
			# Impulse based on impact + upward toss
			var force := impact_velocity * 1.2 + Vector3(0, randf_range(2.0, 5.0), 0)
			rb.apply_central_impulse(force)
			rb.apply_torque_impulse(Vector3(randf_range(-5, 5), randf_range(-5, 5), randf_range(-5, 5)))

		# Auto cleanup debris
		get_tree().create_timer(3.5).timeout.connect(debris_node.queue_free)
