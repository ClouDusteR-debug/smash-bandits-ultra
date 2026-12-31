extends RigidBody3D

# Lightweight smashable prop: awards points + camera shake once when hit by PlayerCar.
@export var points: int = 50
@export var shake_amount: float = 0.2
@export var label_text: String = "SMASH!"

var _smashed: bool = false


func _ready() -> void:
	contact_monitor = true
	max_contacts_reported = 2
	body_entered.connect(_on_body_entered)


func _on_body_entered(body: Node) -> void:
	if _smashed or body.name != "PlayerCar":
		return
	_smashed = true
	var hud := get_tree().current_scene.get_node_or_null("GameHUD")
	if hud and hud.has_method("add_points"):
		hud.add_points(points, label_text, shake_amount)
	MissionManager.on_prop_smashed()
	var hm := get_tree().current_scene.get_node_or_null("PoliceHeatManager")
	if hm and hm.has_method("notify_player_action"):
		hm.call("notify_player_action", true)
