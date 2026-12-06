class_name CounterweightPlate
extends PuzzleUnit
## Counterweight Plate — shove loose crates onto the pressure plate until
## their combined resting mass crosses the target. Verb flavor: GROW-scaled
## shoves move the heaviest crates solo; lighter verbs ferry small crates.

const CRATE_COUNT: int = 5
const CRATE_SIZE: Vector3 = Vector3(0.8, 0.8, 0.8)
const CRATE_MASS: float = 20.0
const TARGET_MASS: float = 60.0
const SHOVE_IMPULSE: float = 60.0
const CRATE_SCATTER_RADIUS: float = 4.0
const PLATE_SIZE: Vector3 = Vector3(2.6, 0.08, 2.6)
const FRAME_WIDTH: float = 0.18
const INDICATOR_INSET: float = 0.32

var _plate: Area3D
var _crates: Array[RigidBody3D] = []
var _crates_on_plate: Array[RigidBody3D] = []
var _indicator := StandardMaterial3D.new()


func _ready() -> void:
	unit_name = "Counterweight Plate"
	_plate = _make_area_box(Vector3(2.5, 1.0, 2.5), Vector3(0.0, 0.5, 0.0))
	_plate.body_entered.connect(_on_plate_body_entered)
	_plate.body_exited.connect(_on_plate_body_exited)
	_build_plate_visual()
	progress_changed.connect(_on_progress_changed)
	for i: int in CRATE_COUNT:
		var angle: float = TAU * i / CRATE_COUNT
		var pos := Vector3(
				cos(angle) * CRATE_SCATTER_RADIUS, CRATE_SIZE.y,
				sin(angle) * CRATE_SCATTER_RADIUS)
		_crates.append(_make_box_rigid(CRATE_SIZE, CRATE_MASS, pos))


func _physics_process(_delta: float) -> void:
	pass


func _on_plate_body_entered(body: Node3D) -> void:
	var crate := body as RigidBody3D
	if crate == null or crate not in _crates or crate in _crates_on_plate:
		return
	_crates_on_plate.append(crate)
	_recompute_plate_progress()


func _on_plate_body_exited(body: Node3D) -> void:
	var crate := body as RigidBody3D
	if crate == null or crate not in _crates_on_plate:
		return
	_crates_on_plate.erase(crate)
	_recompute_plate_progress()


func _recompute_plate_progress() -> void:
	if is_completed:
		return
	var mass_on_plate: float = 0.0
	for index: int in range(_crates_on_plate.size() - 1, -1, -1):
		var crate: RigidBody3D = _crates_on_plate[index]
		if not is_instance_valid(crate):
			_crates_on_plate.remove_at(index)
			continue
		mass_on_plate += crate.mass
	_set_progress(mass_on_plate / TARGET_MASS)


## Recessed pressure plate in a raised frame, with an inset strip that
## glows from amber through cyan to validation green as the load builds.
func _build_plate_visual() -> void:
	_make_visual_box(PLATE_SIZE, Vector3.ZERO, _make_marking_material(MARKING_COLOUR))
	var frame_material := FIXED_FRAME_MATERIAL
	var span: float = PLATE_SIZE.x + FRAME_WIDTH * 2.0
	var edge: float = (PLATE_SIZE.x + FRAME_WIDTH) * 0.5
	for side: float in [-1.0, 1.0]:
		_make_visual_box(Vector3(span, 0.1, FRAME_WIDTH),
				Vector3(0.0, 0.03, side * edge), frame_material)
		_make_visual_box(Vector3(FRAME_WIDTH, 0.1, PLATE_SIZE.z),
				Vector3(side * edge, 0.03, 0.0), frame_material)
	_indicator.emission_enabled = true
	_indicator.roughness = 0.4
	var inner: float = PLATE_SIZE.x - INDICATOR_INSET * 2.0
	var strip_edge: float = inner * 0.5
	for side: float in [-1.0, 1.0]:
		for strip: MeshInstance3D in [
			_make_visual_box(Vector3(inner, 0.02, 0.1), Vector3(0.0, 0.045, side * strip_edge)),
			_make_visual_box(Vector3(0.1, 0.02, inner), Vector3(side * strip_edge, 0.045, 0.0)),
		]:
			strip.material_override = _indicator
	_on_progress_changed(self, progress)


func _on_progress_changed(_unit: PuzzleUnit, value: float) -> void:
	var colour: Color = _progress_colour(value)
	_indicator.albedo_color = colour
	_indicator.emission = colour
	_indicator.emission_energy_multiplier = lerpf(0.6, 1.8, value)


## A shove sends the crate nearest the player's aim toward the plate.
func _apply_interaction(power: float, direction: Vector3) -> void:
	var crate: RigidBody3D = _nearest_unplaced_crate()
	if crate == null:
		return
	var shove: Vector3 = direction
	if shove == Vector3.ZERO:
		shove = (_plate.global_position - crate.global_position).normalized()
	crate.apply_central_impulse(shove * SHOVE_IMPULSE * power)


func _nearest_unplaced_crate() -> RigidBody3D:
	var best: RigidBody3D = null
	var best_distance: float = INF
	for crate: RigidBody3D in _crates:
		if crate in _crates_on_plate:
			continue
		var distance: float = crate.global_position.distance_to(_plate.global_position)
		if distance < best_distance:
			best_distance = distance
			best = crate
	return best
