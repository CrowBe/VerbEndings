class_name AnimationAdapter
extends Node
## Stable presentation boundary for actor visuals.
##
## Gameplay requests semantic clips through this adapter. A proxy visual may
## use the built-in procedural fallbacks; production visuals can provide an
## AnimationPlayer containing the same semantic clip names.

signal basic_hit_impact

const BURN_PULSE := preload("res://scenes/presentation/BurnPulse.tscn")
const MOVEMENT_DEAD_ZONE: float = 0.1
const BASIC_HIT_CLIP: StringName = &"basic_hit"

const VERB_COLOURS: Dictionary = {
	Enums.VerbType.BURN: Color("#ff6a3d"),
	Enums.VerbType.SHIELD: Color("#35bceb"),
	Enums.VerbType.GROW: Color("#66c95a"),
	Enums.VerbType.STRETCH: Color("#d45ac7"),
	Enums.VerbType.ROLL: Color("#4169d8"),
	Enums.VerbType.JUMP: Color("#f2c94c"),
	Enums.VerbType.BOUNCE: Color("#ff7db5"),
	Enums.VerbType.FREEZE: Color("#a8e8e8"),
	Enums.VerbType.REWIND: Color("#8067d8"),
}

@export var visual_root_path: NodePath = ^"Visual"
@export var animation_player_path: NodePath

var last_semantic_clip: StringName = &""
var _current_locomotion: StringName = &""
var _collapsed := false
var _basic_hit_attempt: int = 0
var _pending_basic_hit_attempts: Dictionary = {}

@onready var visual_root: Node3D = get_node_or_null(visual_root_path)
@onready var animation_player: AnimationPlayer = get_node_or_null(animation_player_path)
@onready var _droplet: SubjectDroplet = visual_root.get_node_or_null("SharedSubject") if visual_root else null
@onready var _expression_sprite: ExpressionSprite = visual_root.get_node_or_null("ExpressionSprite") if visual_root else null


func _ready() -> void:
	if _droplet != null:
		animation_player.animation_finished.connect(_finish_droplet_action)


func set_visual_visible(is_visible: bool) -> void:
	if visual_root != null:
		visual_root.visible = is_visible


func face_direction(direction: Vector3, turn_amount: float) -> void:
	if visual_root == null or direction.is_zero_approx():
		return
	var local_direction := visual_root.get_parent_node_3d().global_basis.inverse() * direction
	visual_root.rotation.y = lerp_angle(
			visual_root.rotation.y, atan2(local_direction.x, local_direction.z), turn_amount)


func get_facing_direction() -> Vector3:
	if visual_root == null:
		return Vector3.BACK
	return visual_root.global_transform.basis * Vector3.BACK


func update_locomotion(horizontal_speed: float, is_grounded: bool) -> void:
	var clip: StringName = &"move" if horizontal_speed > MOVEMENT_DEAD_ZONE else &"idle"
	if not is_grounded:
		if _droplet == null:
			return
		clip = &"airborne"
	if clip != _current_locomotion:
		_current_locomotion = clip
		if not _droplet_action_active() and not _collapsed:
			play_semantic(clip)
	if _droplet != null and animation_player.current_animation == &"move":
		animation_player.speed_scale = clampf(horizontal_speed / 5.0, 0.65, 1.55)


func _droplet_action_active() -> bool:
	return _droplet != null and animation_player.is_playing() \
			and animation_player.current_animation not in [&"idle", &"move", &"airborne"]


func _finish_droplet_action(_clip: StringName) -> void:
	if not _collapsed and _current_locomotion != &"":
		play_semantic(_current_locomotion)


func restore_locomotion() -> void:
	_collapsed = false
	if _droplet != null and animation_player.current_animation != &"recall":
		play_semantic(_current_locomotion)


func present_critical_stability(critical: bool) -> void:
	if _droplet != null:
		_droplet.set_critical(critical)


func play_jump_start() -> void:
	if _collapsed:
		return
	if not _droplet_action_active() or animation_player.current_animation == &"land":
		play_semantic(&"jump_start")


func play_land() -> void:
	if _collapsed:
		return
	if not _droplet_action_active() or animation_player.current_animation == &"jump_start":
		play_semantic(&"land")


func play_basic_hit() -> void:
	var attempt: int = _begin_basic_hit_attempt()
	if play_semantic(BASIC_HIT_CLIP):
		_schedule_production_basic_hit_fallback(attempt)
		return
	_play_proxy_basic_hit(attempt)


## Contact callback for a production basic_hit clip's call-method track.
## The track targets this adapter, never an imported visual descendant.
func basic_hit_contact() -> void:
	_resolve_basic_hit_impact(_basic_hit_attempt)


func play_verb_expression(verb_name: String) -> void:
	var key := StringName(verb_name.to_lower())
	play_semantic(StringName("verb_expression_%s" % key))
	if _expression_sprite != null:
		_expression_sprite.play_expression(key)


func show_burn_pulse(origin: Vector3, radius: float) -> void:
	if visual_root == null or not visual_root.is_visible_in_tree():
		return
	var pulse := BURN_PULSE.instantiate() as MeshInstance3D
	visual_root.add_child(pulse)
	pulse.global_position = origin + Vector3.UP * 0.15
	pulse.scale = Vector3(0.25, 1.0, 0.25)
	var tween := pulse.create_tween()
	tween.tween_property(pulse, "scale", Vector3(radius, 1.0, radius), 0.28) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(pulse, "transparency", 1.0, 0.18)
	tween.tween_callback(pulse.queue_free)


func play_stability_loss() -> void:
	if not _collapsed and (not _droplet_action_active() \
			or animation_player.current_animation in [&"land", &"jump_start"]):
		play_semantic(&"stability_loss")


func play_destabilise() -> void:
	_collapsed = true
	play_semantic(&"destabilise")


func play_semantic(clip: StringName) -> bool:
	last_semantic_clip = clip
	return _play_animation_player_clip(clip)


func apply_verb_treatment(verb: Enums.VerbType) -> void:
	if visual_root == null:
		return
	if _droplet != null:
		_droplet.apply_colour(verb, VERB_COLOURS.get(verb, Color("#f2dfbd")))
		return
	var treatment_mesh: MeshInstance3D = visual_root.get_node_or_null("VerbTreatment")
	if treatment_mesh == null:
		return
	if verb == Enums.VerbType.NONE:
		treatment_mesh.hide()
		return
	var treatment := StandardMaterial3D.new()
	treatment.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	treatment.albedo_color = VERB_COLOURS.get(verb, Color.WHITE) * Color(1, 1, 1, 0.38)
	treatment.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	treatment_mesh.material_override = treatment
	treatment_mesh.visible = true


func apply_adverb_treatment(adverb: int) -> void:
	if visual_root == null:
		return
	var overlay_mesh: MeshInstance3D = visual_root.get_node_or_null("AdverbOverlay")
	if overlay_mesh == null:
		return
	if adverb == 0:
		overlay_mesh.hide()
		return
	var overlay := StandardMaterial3D.new()
	overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	overlay.albedo_color = {
		1: Color(0.95, 0.95, 0.95, 0.7),
		2: Color(0.15, 0.15, 0.15, 0.8),
		3: Color(0.55, 0.55, 0.55, 0.75),
	}.get(adverb, Color.TRANSPARENT)
	overlay_mesh.material_override = overlay
	overlay_mesh.visible = true


func _play_animation_player_clip(clip: StringName) -> bool:
	if animation_player == null or not animation_player.has_animation(clip):
		return false
	if _droplet != null:
		animation_player.speed_scale = 1.0
		animation_player.play(clip, 0.055)
	else:
		animation_player.play(clip)
	return true


func _begin_basic_hit_attempt() -> int:
	_basic_hit_attempt += 1
	_pending_basic_hit_attempts[_basic_hit_attempt] = true
	return _basic_hit_attempt


func _resolve_basic_hit_impact(attempt: int) -> void:
	if not _pending_basic_hit_attempts.has(attempt):
		return
	_pending_basic_hit_attempts.erase(attempt)
	basic_hit_impact.emit()


func _schedule_production_basic_hit_fallback(attempt: int) -> void:
	var animation: Animation = animation_player.get_animation(BASIC_HIT_CLIP)
	# An Expression may interrupt the punch. Preserve the authored contact
	# time even when its method track can no longer advance to that frame.
	var contact_time := animation.length
	var root := animation_player.get_node(animation_player.root_node)
	var track := animation.find_track(root.get_path_to(self), Animation.TYPE_METHOD)
	if track >= 0:
		for key in animation.track_get_key_count(track):
			if animation.method_track_get_name(track, key) == &"basic_hit_contact":
				contact_time = animation.track_get_key_time(track, key)
				break
	var tween: Tween = create_tween()
	tween.tween_interval(contact_time)
	tween.tween_callback(func() -> void: _resolve_basic_hit_impact(attempt))


func _play_proxy_basic_hit(attempt: int) -> void:
	if visual_root == null:
		_resolve_basic_hit_impact(attempt)
		return
	var fist_pivot: Node3D = visual_root.get_node_or_null("FistPivot")
	var fist_mesh: MeshInstance3D = visual_root.get_node_or_null("FistPivot/FistMesh")
	if fist_pivot == null or fist_mesh == null:
		_resolve_basic_hit_impact(attempt)
		return
	fist_mesh.visible = true
	fist_mesh.scale = Vector3.ONE * 0.2
	fist_pivot.position.z = 0.3
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(fist_mesh, "scale", Vector3.ONE * 1.6, 0.12) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(fist_pivot, "position:z", 1.2, 0.12) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.set_parallel(false)
	tween.tween_callback(func() -> void: _resolve_basic_hit_impact(attempt))
	tween.tween_interval(0.08)
	tween.set_parallel(true)
	tween.tween_property(fist_mesh, "scale", Vector3.ONE * 0.2, 0.15)
	tween.tween_property(fist_pivot, "position:z", 0.3, 0.15)
	tween.set_parallel(false)
	tween.tween_callback(func() -> void: fist_mesh.visible = false)
