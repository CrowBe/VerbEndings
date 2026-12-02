class_name SubjectDroplet
extends Node3D
## Owns the shared model's instance colour and blink. The coat and eye glass
## keep their authored materials across Verb claims.

const GEL := preload("res://assets/materials/subjects/droplet_gel.gdshader")

var _gel := ShaderMaterial.new()
var _verb: int = -1
var _shape_tween: Tween

@onready var _left_eye: Node3D = $Model/EyeL
@onready var _right_eye: Node3D = $Model/EyeR


func _ready() -> void:
	_gel.shader = GEL
	for child in $Model.get_children():
		if child is MeshInstance3D:
			var mesh: Mesh = child.mesh
			for surface in mesh.get_surface_count():
				if mesh.surface_get_material(surface).resource_name == "Substrate":
					child.set_surface_override_material(surface, _gel)
	# Offset the blink across the roster without consuming the Trial's seeded RNG.
	var delay := 2.0 + fmod(get_instance_id() * 0.173, 2.3)
	var blink := create_tween().set_loops()
	blink.tween_interval(delay)
	blink.tween_method(_blink, 1.0, 0.10, 0.065)
	blink.tween_method(_blink, 0.10, 1.0, 0.095)


func apply_colour(verb: Enums.VerbType, colour: Color) -> void:
	if _verb != verb:
		_verb = verb
		_gel.set_shader_parameter("substrate", colour)


func _blink(open: float) -> void:
	_left_eye.scale.y = open
	_right_eye.scale.y = open


func set_critical(critical: bool) -> void:
	if _shape_tween != null:
		_shape_tween.kill()
	_shape_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var shape := Vector3(1.09, 0.82, 1.06) if critical else Vector3.ONE
	_shape_tween.tween_property($Model, "scale", shape, 0.2)
