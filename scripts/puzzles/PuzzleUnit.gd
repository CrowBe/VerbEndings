class_name PuzzleUnit
extends Node3D
## Base class for Applied Attrition's reusable physics apparatus.
##
## Each unit is a self-contained obstacle or traversal tool. Progress runs
## 0..1 only to drive its physical threshold; it never awards points or ends
## the Experiment.
##
## ANY verb adds value: every VerbType has an assist profile that scales the
## force of that player's interactions, so no verb is dead weight at any
## unit. Subclasses build their own greybox physics bodies in _ready() via
## the helpers below and override _apply_interaction().
##
## NETWORK: Physics simulation is server-authoritative; apparatus state is
## broadcast through the progress signal.

## NETWORK: replication boundary — broadcast for per-unit progress bars.
signal progress_changed(unit: PuzzleUnit, progress: float)

## Verb assist profiles: interaction force multiplier + flavor text.
## Every verb is at least 1.0, so any pair composition can clear any unit —
## some verbs just clear certain units faster.
const VERB_ASSISTS: Dictionary = {
	Enums.VerbType.NONE: {"power": 1.0, "assist": "bare hands"},
	Enums.VerbType.BURN: {"power": 1.35, "assist": "thermal jets add thrust"},
	Enums.VerbType.SHIELD: {"power": 1.2, "assist": "braced push, zero recoil"},
	Enums.VerbType.GROW: {"power": 1.5, "assist": "raw mass advantage"},
	Enums.VerbType.STRETCH: {"power": 1.3, "assist": "long-reach leverage"},
	Enums.VerbType.ROLL: {"power": 1.45, "assist": "momentum transfer"},
	Enums.VerbType.JUMP: {"power": 1.25, "assist": "drop-impact stomps"},
	Enums.VerbType.BOUNCE: {"power": 1.4, "assist": "restitution doubling"},
	Enums.VerbType.FREEZE: {"power": 1.2, "assist": "friction control"},
	Enums.VerbType.REWIND: {"power": 1.3, "assist": "undo a bad shove"},
}

## Moving masses own the saturated safety colour so cause and transfer read
## at a glance; fixed frames stay equipment grey. Shared across every unit.
const MOVING_MASS_MATERIAL: StandardMaterial3D = preload(
		"res://resources/materials/apparatus_moving_mass.tres")
const FIXED_FRAME_MATERIAL: StandardMaterial3D = preload(
		"res://resources/materials/apparatus_fixed_frame.tres")
const SPHERE_RADIAL_SEGMENTS: int = 20
const SPHERE_RINGS: int = 10
const MARKING_COLOUR := Color("#2b3238")
const PROGRESS_START_COLOUR := Color("#f2a93b")
const PROGRESS_ACTIVE_COLOUR := Color("#4fc9e0")
const PROGRESS_DONE_COLOUR := Color("#69c779")

## Procedural meshes are shared by size and material so repeated apparatus
## reuse one mesh RID per shape instead of building a copy per body.
static var _shared_box_meshes: Dictionary = {}
static var _shared_sphere_meshes: Dictionary = {}
static var _shared_marking_materials: Dictionary = {}

@export var unit_name: String = "Puzzle Unit"

## NETWORK: replication boundary — sync both to all peers.
var is_completed: bool = false
var progress: float = 0.0

## Group registration lives in _enter_tree (not _ready) so subclasses can
## override _ready without needing a super() call. Player._nearest_apparatus
## finds units through this group.
func _enter_tree() -> void:
	add_to_group("environment_apparatus")


func _exit_tree() -> void:
	_detach_procedural_meshes(self)


## A Subject interacts with the unit (shove, stomp, spin — the subclass
## decides). `direction` is the Subject's aim; ZERO lets the subclass pick a
## sensible default (usually "toward the goal"). Network clients reach this
## only through a host-resolved basic Impact, which validates contact first.
func interact(verb: Enums.VerbType, direction: Vector3 = Vector3.ZERO) -> void:
	if is_completed:
		return
	_apply_interaction(get_verb_power(verb), direction)


func get_verb_power(verb: Enums.VerbType) -> float:
	return VERB_ASSISTS.get(verb, {"power": 1.0}).power


## Subclass hook: turn one verb-scaled interaction into physics.
func _apply_interaction(_power: float, _direction: Vector3) -> void:
	pass


## Subclasses report progress through here; crossing 1.0 completes the unit.
func _set_progress(value: float) -> void:
	if is_completed:
		return
	progress = clampf(value, 0.0, 1.0)
	progress_changed.emit(self, progress)
	if progress >= 1.0:
		is_completed = true


## --- Greybox body builders ---------------------------------------------
## Shared placeholder construction so every unit is playable with zero art.

func _make_box_rigid(size: Vector3, mass: float, local_pos: Vector3) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.mass = mass
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.mesh = _shared_box_mesh(size, MOVING_MASS_MATERIAL)
	body.add_child(mesh)
	body.position = local_pos
	add_child(body)
	return body


func _make_sphere_rigid(radius: float, mass: float, local_pos: Vector3) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.mass = mass
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = radius
	shape.shape = sphere
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.mesh = _shared_sphere_mesh(radius, MOVING_MASS_MATERIAL)
	body.add_child(mesh)
	body.position = local_pos
	add_child(body)
	return body


func _make_static_box(size: Vector3, local_pos: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	mesh.mesh = _shared_box_mesh(size, FIXED_FRAME_MATERIAL)
	body.add_child(mesh)
	body.position = local_pos
	add_child(body)
	return body


func _make_area_box(size: Vector3, local_pos: Vector3) -> Area3D:
	var area := Area3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	area.add_child(shape)
	area.position = local_pos
	add_child(area)
	return area


## --- Collision-free visuals ---------------------------------------------
## Floor markings, plates and basins read the goal without casting shadows.

func _make_visual_box(size: Vector3, local_pos: Vector3,
		material: Material = FIXED_FRAME_MATERIAL, parent: Node3D = null) -> MeshInstance3D:
	return _add_visual(_shared_box_mesh(size, material), local_pos, parent)


func _make_visual_cylinder(radius: float, height: float, local_pos: Vector3,
		material: Material = FIXED_FRAME_MATERIAL, parent: Node3D = null) -> MeshInstance3D:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = height
	cylinder.radial_segments = SPHERE_RADIAL_SEGMENTS
	cylinder.rings = 1
	cylinder.material = material
	return _add_visual(cylinder, local_pos, parent)


func _make_visual_torus(inner_radius: float, outer_radius: float, local_pos: Vector3,
		material: Material = FIXED_FRAME_MATERIAL, parent: Node3D = null) -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = inner_radius
	torus.outer_radius = outer_radius
	torus.rings = 40
	torus.ring_segments = 8
	torus.material = material
	return _add_visual(torus, local_pos, parent)


## A shared flat colour that lifts goal markings out of the floor finish.
## Per-unit live colours belong in material_override so shared meshes never
## retain a unit's own material.
static func _make_marking_material(colour: Color,
		emission_energy: float = 0.0) -> StandardMaterial3D:
	var key: Array = [colour, emission_energy]
	if not _shared_marking_materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = colour
		material.roughness = 0.6
		if emission_energy > 0.0:
			material.emission_enabled = true
			material.emission = colour
			material.emission_energy_multiplier = emission_energy
		_shared_marking_materials[key] = material
	return _shared_marking_materials[key]


## Amber at rest, cyan in progress, validation green at the threshold.
func _progress_colour(value: float) -> Color:
	if value >= 1.0:
		return PROGRESS_DONE_COLOUR
	if value <= 0.0:
		return PROGRESS_START_COLOUR
	return PROGRESS_ACTIVE_COLOUR.lerp(PROGRESS_DONE_COLOUR, value * value)


func _add_visual(mesh: Mesh, local_pos: Vector3, parent: Node3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.position = local_pos
	(parent if parent != null else self).add_child(instance)
	return instance


static func _shared_box_mesh(size: Vector3, material: Material) -> BoxMesh:
	var key: Array = [size, material]
	if not _shared_box_meshes.has(key):
		var box_mesh := BoxMesh.new()
		box_mesh.size = size
		box_mesh.material = material
		_shared_box_meshes[key] = box_mesh
	return _shared_box_meshes[key]


static func _shared_sphere_mesh(radius: float, material: Material) -> SphereMesh:
	var key: Array = [radius, material]
	if not _shared_sphere_meshes.has(key):
		var sphere_mesh := SphereMesh.new()
		sphere_mesh.radius = radius
		sphere_mesh.height = radius * 2.0
		sphere_mesh.radial_segments = SPHERE_RADIAL_SEGMENTS
		sphere_mesh.rings = SPHERE_RINGS
		sphere_mesh.material = material
		_shared_sphere_meshes[key] = sphere_mesh
	return _shared_sphere_meshes[key]


func _detach_procedural_meshes(node: Node) -> void:
	for child: Node in node.get_children():
		if child is MeshInstance3D:
			child.mesh = null
		_detach_procedural_meshes(child)
