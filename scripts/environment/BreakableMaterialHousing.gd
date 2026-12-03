class_name BreakableMaterialHousing
extends StaticBody3D
## A floor reserve that cracks under Impact and ejects Material towards the breaker.

signal housing_broken(housing: BreakableMaterialHousing, material_amount: float)

const MATERIAL_SCENE: PackedScene = preload("res://scenes/Material.tscn")

@export_range(1.0, 1000.0, 1.0) var durability: float = 20.0
@export_range(0.0, 100.0, 0.1) var contained_material: float = 25.0

@onready var release_socket: Marker3D = $ReleaseSocket

var remaining_durability: float
var is_broken: bool:
	get:
		return remaining_durability <= 0.0
var _released_material: MaterialResource


func _ready() -> void:
	remaining_durability = durability


func take_hit(amount: float, source = null) -> void:
	if not NetworkSession.can_simulate() or is_broken or amount <= 0.0:
		return
	remaining_durability = maxf(remaining_durability - amount, 0.0)
	_show_damage()
	if is_broken:
		var outlet := release_socket.position
		if source is Node3D:
			var approach := to_local((source as Node3D).global_position)
			approach.y = 0.0
			if not approach.is_zero_approx():
				outlet = approach.normalized() * Vector2(outlet.x, outlet.z).length()
				outlet.y = release_socket.position.y
		_eject_material(outlet)
		housing_broken.emit(self, contained_material)


func _show_damage() -> void:
	$CollisionShape3D.set_deferred("disabled", is_broken)
	$Visual/Shell.visible = not is_broken
	$Visual/Reserve.visible = not is_broken
	# The enamel shoes lean out to expose the same luminous gel as the pickup.
	var opening := (1.0 - remaining_durability / durability) * deg_to_rad(28.0)
	for panel: Node3D in $Visual/Shell.get_children():
		panel.rotation.x = opening


func _eject_material(outlet: Vector3) -> void:
	_released_material = MATERIAL_SCENE.instantiate()
	_released_material.absorb_amount = contained_material
	_released_material.position = outlet
	# Only the host awards absorption. The client displays the same loose pickup.
	_released_material.monitoring = NetworkSession.can_simulate()
	add_child(_released_material)


func snapshot() -> Dictionary:
	var outlet = null
	if is_instance_valid(_released_material) and not _released_material.is_queued_for_deletion():
		outlet = _released_material.position
	return {"durability": remaining_durability, "outlet": outlet}


func apply_replicated_state(state: Dictionary) -> void:
	var strength: float = state["durability"]
	# A reliable lifecycle update can arrive after a newer actor snapshot.
	# This single-use reserve can only lose durability and release one pickup.
	if strength > remaining_durability or (is_broken and not is_instance_valid(_released_material)):
		return
	if not is_equal_approx(remaining_durability, strength):
		remaining_durability = strength
		_show_damage()
	var outlet = state["outlet"]
	if outlet is Vector3 and not is_instance_valid(_released_material):
		_eject_material(outlet)
	elif outlet == null and is_instance_valid(_released_material):
		_released_material.queue_free()
		_released_material = null
