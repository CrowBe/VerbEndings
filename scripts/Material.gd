class_name MaterialResource
extends Area3D
## Material shed by an Impact or dispensed by the Semantic Engine.
## A live Subject absorbs it on contact to Restabilise, capped at baseline.

const BOB_HEIGHT: float = 0.12
const BOB_SPEED: float = 2.4
const SPIN_SPEED: float = 1.6

@export_range(0.0, 100.0, 0.1) var absorb_amount: float = 10.0

var _bob_phase: float = 0.0

@onready var _mesh: Node3D = get_node_or_null("MaterialMesh")


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	# Offset pickups so a cluster never bobs in lockstep.
	_bob_phase = fmod(get_instance_id() * 0.37, TAU)


## Only the mesh hovers and spins; the pickup's Area3D stays where it was placed.
func _process(delta: float) -> void:
	if _mesh == null:
		return
	_bob_phase = fmod(_bob_phase + BOB_SPEED * delta, TAU)
	_mesh.position.y = sin(_bob_phase) * BOB_HEIGHT
	_mesh.rotate_y(SPIN_SPEED * delta)


func _on_body_entered(body: Node) -> void:
	if is_queued_for_deletion():
		return
	if body.has_method("absorb_material") and body.absorb_material(absorb_amount):
		queue_free()
