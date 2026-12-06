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

const FROST_COLOUR := Color("#a8e8e8")
const BOOST_COLOUR := Color("#2f5bd8")
const HIT_FLASH_COLOUR := Color("#fff0c8")
const TETHER_STRAIN_AMBER := Color("#ffb347")
const TETHER_STRAIN_CORAL := Color("#ff6f61")
const TETHER_MIN_LENGTH: float = 0.5
const TETHER_MAX_LENGTH: float = 24.0
const TETHER_ANCHOR_HEIGHT: float = 0.42
const TETHER_ENDPOINT_TRIM: float = 0.48
const EFFECT_LIFT: float = 0.12
const BURN_PULSE_START_RADIUS: float = 0.25

## Effect meshes and flat colours are shared by every adapter; per-effect
## fades use GeometryInstance3D.transparency so the meshes stay immutable.
static var _effect_ring_mesh: TorusMesh
static var _effect_spark_mesh: SphereMesh
static var _tether_mesh: CylinderMesh
static var _shield_mesh: SphereMesh
static var _effect_materials: Dictionary = {}

@export var visual_root_path: NodePath = ^"Visual"
@export var animation_player_path: NodePath

var last_semantic_clip: StringName = &""
var _current_locomotion: StringName = &""
var _collapsed := false
var _basic_hit_attempt: int = 0
var _pending_basic_hit_attempts: Dictionary = {}
var _shield_bubble: MeshInstance3D
var _boost_ring: MeshInstance3D
var _frost_ring: MeshInstance3D
var _tether: MeshInstance3D
var _tether_material: StandardMaterial3D
var _proximity_alpha: float = 1.0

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
	if _expression_sprite != null and _proximity_alpha >= 0.2:
		_expression_sprite.modulate.a = _proximity_alpha
		_expression_sprite.play_expression(key)


func show_burn_pulse(origin: Vector3, radius: float) -> void:
	if not _can_show_effects():
		return
	var pulse := BURN_PULSE.instantiate() as MeshInstance3D
	pulse.name = "BurnPulse"
	visual_root.add_child(pulse)
	pulse.global_position = origin + Vector3.UP * 0.14
	pulse.scale = Vector3(BURN_PULSE_START_RADIUS, 1.0, BURN_PULSE_START_RADIUS)
	pulse.transparency = 0.12
	var tween := pulse.create_tween().set_parallel(true)
	tween.tween_method(_shape_ring.bind(pulse, BURN_PULSE_START_RADIUS, radius, 0.32),
			0.0, 1.0, 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(pulse, "transparency", 1.0, 0.32) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(pulse.queue_free)
	_spawn_burn_embers(origin)


func _spawn_burn_embers(origin: Vector3) -> void:
	var phase_offset: float = (Time.get_ticks_msec() % 997) * 0.0063
	for index: int in 6:
		var ember := MeshInstance3D.new()
		ember.mesh = _spark_mesh()
		ember.material_override = _effect_material(VERB_COLOURS[Enums.VerbType.BURN])
		ember.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ember.top_level = true
		visual_root.add_child(ember)
		var angle: float = TAU * index / 6.0 + phase_offset
		var radial: float = 0.55 + (index % 2) * 0.45
		var start := origin + Vector3(cos(angle) * radial, 0.25, sin(angle) * radial)
		ember.global_position = start
		ember.scale = Vector3.ONE * 0.85
		var tween := ember.create_tween().set_parallel(true)
		tween.tween_property(ember, "global_position",
				start + Vector3(cos(angle) * 0.45, 0.9, sin(angle) * 0.45), 0.34) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(ember, "scale", Vector3.ONE * 0.15, 0.34)
		tween.tween_property(ember, "transparency", 1.0, 0.34)
		tween.chain().tween_callback(ember.queue_free)


## World-space read of a Verb Expression. Every Verb has a ring in its own
## colour; motion Verbs add a directional pulse.
func show_verb_world_effect(verb: Enums.VerbType, origin: Vector3,
		direction: Vector3, radius: float = 4.0) -> void:
	if verb == Enums.VerbType.NONE or not _can_show_effects():
		return
	match verb:
		Enums.VerbType.BURN:
			show_burn_pulse(origin, radius)
		Enums.VerbType.FREEZE:
			_spawn_effect_ring(FROST_COLOUR, origin, 0.3, radius, 0.32)
			_spawn_effect_ring(Color.WHITE.lerp(FROST_COLOUR, 0.4), origin,
					0.2, radius * 0.55, 0.18)
		Enums.VerbType.REWIND:
			_spawn_effect_ring(VERB_COLOURS[verb], origin, radius * 0.6, 0.25, 0.3)
		_:
			var colour: Color = VERB_COLOURS.get(verb, Color.WHITE)
			_spawn_effect_ring(colour, origin, 0.3, radius, 0.3)
			var flat := Vector3(direction.x, 0.0, direction.z)
			if verb in [Enums.VerbType.STRETCH, Enums.VerbType.ROLL] \
					and not flat.is_zero_approx():
				_spawn_directional_pulse(colour, origin, flat.normalized() * radius)
			elif verb == Enums.VerbType.JUMP:
				_spawn_directional_pulse(colour, origin, Vector3.UP * 1.6)
			elif verb == Enums.VerbType.BOUNCE:
				_spawn_effect_ring(colour, origin, 0.2, radius * 0.6, 0.3, 0.12)


func set_shield_visual(active: bool) -> void:
	if visual_root == null:
		return
	if active and _shield_bubble == null:
		if _shield_mesh == null:
			_shield_mesh = SphereMesh.new()
			_shield_mesh.radius = 0.85
			_shield_mesh.height = 1.7
			_shield_mesh.radial_segments = 24
			_shield_mesh.rings = 12
			var glass := StandardMaterial3D.new()
			glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			glass.albedo_color = Color(VERB_COLOURS[Enums.VerbType.SHIELD], 0.26)
			_shield_mesh.material = glass
		_shield_bubble = _make_attached_visual("ShieldBubble", _shield_mesh,
				Vector3.UP * TETHER_ANCHOR_HEIGHT)
	if _shield_bubble != null:
		_shield_bubble.visible = active


func set_grow_visual(active: bool) -> void:
	if _droplet != null:
		_droplet.set_grow_active(active)


func set_speed_boost_visual(active: bool) -> void:
	if visual_root == null:
		return
	if active and _boost_ring == null:
		_boost_ring = _make_attached_visual("SpeedBoostRing", _ring_mesh(),
				Vector3.UP * 0.06)
		_boost_ring.material_override = _effect_material(BOOST_COLOUR)
		_boost_ring.scale = Vector3(0.95, 1.0, 0.95)
	if _boost_ring != null:
		_boost_ring.visible = active


## Slowed Residuals wear a frost band, independent of their Verb Treatment
## and Adverb overlay.
func set_frost_tint(active: bool) -> void:
	if visual_root == null:
		return
	if active and _frost_ring == null:
		_frost_ring = _make_attached_visual("FrostTint", _ring_mesh(),
				Vector3.UP * 0.45)
		_frost_ring.material_override = _effect_material(FROST_COLOUR)
		_frost_ring.transparency = 0.35
		_frost_ring.scale = Vector3(0.75, 2.2, 0.75)
	if _frost_ring != null:
		_frost_ring.visible = active


func play_hit_flash() -> void:
	if _droplet != null:
		_droplet.play_hit_flash()
	if not _can_show_effects():
		return
	var centre: Vector3 = visual_root.global_position + Vector3.UP * TETHER_ANCHOR_HEIGHT
	for index: int in 3:
		var spark := MeshInstance3D.new()
		spark.mesh = _spark_mesh()
		spark.material_override = _effect_material(HIT_FLASH_COLOUR)
		spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		spark.top_level = true
		visual_root.add_child(spark)
		spark.global_position = centre
		# Vary the burst without consuming the Trial's seeded RNG.
		var angle: float = TAU * index / 3.0 + (Time.get_ticks_msec() % 997) * 0.0063
		var outward := Vector3(cos(angle), 0.35, sin(angle)) * 0.7
		var tween := spark.create_tween().set_parallel(true)
		tween.tween_property(spark, "global_position", centre + outward, 0.2) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(spark, "scale", Vector3.ONE * 0.2, 0.2)
		tween.chain().tween_callback(spark.queue_free)


func set_camera_proximity_fade(alpha: float) -> void:
	_proximity_alpha = clampf(alpha, 0.0, 1.0)
	if _droplet != null:
		_droplet.set_camera_proximity_fade(_proximity_alpha)
	if _expression_sprite != null:
		_expression_sprite.modulate.a = _proximity_alpha
		if _proximity_alpha < 0.2:
			_expression_sprite.hide()
	if _shield_bubble != null:
		_shield_bubble.transparency = 1.0 - _proximity_alpha
	if _boost_ring != null:
		_boost_ring.transparency = 1.0 - _proximity_alpha
	if _tether != null and _proximity_alpha < 0.5:
		_tether.visible = false


## Thin line to the Verb Chain partner. Strain pulses between safety amber
## and coral; the tether hides when inactive, coincident, faded, or out of range.
func update_partner_tether(partner_world_pos: Vector3, is_active: bool,
		is_strained: bool, verb_colour: Color) -> void:
	if visual_root == null:
		return
	var start: Vector3 = visual_root.global_position + Vector3.UP * TETHER_ANCHOR_HEIGHT
	var span: Vector3 = partner_world_pos - start
	var length: float = span.length()
	var trimmed_length: float = length - TETHER_ENDPOINT_TRIM * 2.0
	var shown: bool = is_active and length >= TETHER_MIN_LENGTH \
			and trimmed_length >= 0.15 and length <= TETHER_MAX_LENGTH \
			and _proximity_alpha >= 0.5
	if not shown:
		if _tether != null:
			_tether.visible = false
		return
	if _tether == null:
		_tether_material = StandardMaterial3D.new()
		_tether_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_tether_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_tether = MeshInstance3D.new()
		_tether.name = "PartnerTether"
		if _tether_mesh == null:
			_tether_mesh = CylinderMesh.new()
			_tether_mesh.top_radius = 0.022
			_tether_mesh.bottom_radius = 0.022
			_tether_mesh.height = 1.0
			_tether_mesh.radial_segments = 6
			_tether_mesh.rings = 1
		_tether.mesh = _tether_mesh
		_tether.material_override = _tether_material
		_tether.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tether.top_level = true
		visual_root.add_child(_tether)
	var colour: Color = verb_colour
	var alpha: float = 0.58
	if is_strained:
		var pulse: float = 0.5 + 0.5 * sin(Time.get_ticks_msec() / 90.0)
		colour = TETHER_STRAIN_AMBER.lerp(TETHER_STRAIN_CORAL, pulse)
		alpha = 0.85
	colour.a = alpha
	_tether_material.albedo_color = colour
	var axis: Vector3 = span / length
	var side: Vector3 = Vector3.FORWARD if absf(axis.dot(Vector3.FORWARD)) < 0.95 \
			else Vector3.RIGHT
	var x_axis: Vector3 = axis.cross(side).normalized()
	_tether.global_transform = Transform3D(
			Basis(x_axis, axis * trimmed_length, x_axis.cross(axis)),
			start + span * 0.5)
	_tether.visible = true


func _can_show_effects() -> bool:
	return visual_root != null and visual_root.is_visible_in_tree()


func _spawn_effect_ring(colour: Color, origin: Vector3, from_radius: float,
		to_radius: float, duration: float, delay: float = 0.0) -> void:
	var ring := MeshInstance3D.new()
	ring.mesh = _ring_mesh()
	ring.material_override = _effect_material(colour)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.top_level = true
	visual_root.add_child(ring)
	ring.global_position = origin + Vector3.UP * EFFECT_LIFT
	ring.scale = Vector3(from_radius, 1.0, from_radius)
	ring.visible = is_zero_approx(delay)
	var tween := ring.create_tween()
	if delay > 0.0:
		tween.tween_interval(delay)
		tween.tween_callback(ring.show)
	tween.tween_method(_shape_ring.bind(ring, from_radius, to_radius, 0.8),
			0.0, 1.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(ring, "transparency", 1.0, 0.16)
	tween.tween_callback(ring.queue_free)


## Expands a ring across the floor while its band briefly thickens.
func _shape_ring(t: float, ring: Node3D, from_radius: float,
		to_radius: float, swell: float) -> void:
	var reach: float = lerpf(from_radius, to_radius, t)
	ring.scale = Vector3(reach, 1.0 + swell * sin(t * PI), reach)


func _spawn_directional_pulse(colour: Color, origin: Vector3, travel: Vector3) -> void:
	var pulse := MeshInstance3D.new()
	pulse.mesh = _ring_mesh()
	pulse.material_override = _effect_material(colour)
	pulse.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pulse.top_level = true
	visual_root.add_child(pulse)
	var start: Vector3 = origin + Vector3.UP * (EFFECT_LIFT + 0.4)
	# Face the ring along its travel so it reads as a shock front.
	var forward: Vector3 = travel.normalized()
	var up: Vector3 = Vector3.UP if absf(forward.dot(Vector3.UP)) < 0.95 else Vector3.BACK
	var basis := Basis.looking_at(forward, up) * Basis(Vector3.RIGHT, PI * 0.5) \
			* Basis.from_scale(Vector3.ONE * 0.55)
	pulse.global_transform = Transform3D(basis, start)
	var tween := pulse.create_tween().set_parallel(true)
	tween.tween_property(pulse, "global_position", start + travel, 0.26) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(pulse, "transparency", 1.0, 0.26) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.chain().tween_callback(pulse.queue_free)


func _make_attached_visual(node_name: StringName, mesh: Mesh,
		local_position: Vector3) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.position = local_position
	visual_root.add_child(instance)
	return instance


static func _ring_mesh() -> TorusMesh:
	if _effect_ring_mesh == null:
		_effect_ring_mesh = TorusMesh.new()
		_effect_ring_mesh.inner_radius = 0.82
		_effect_ring_mesh.outer_radius = 1.0
		_effect_ring_mesh.rings = 48
		_effect_ring_mesh.ring_segments = 8
	return _effect_ring_mesh


static func _spark_mesh() -> SphereMesh:
	if _effect_spark_mesh == null:
		_effect_spark_mesh = SphereMesh.new()
		_effect_spark_mesh.radius = 0.09
		_effect_spark_mesh.height = 0.18
		_effect_spark_mesh.radial_segments = 8
		_effect_spark_mesh.rings = 4
	return _effect_spark_mesh


static func _effect_material(colour: Color) -> StandardMaterial3D:
	if not _effect_materials.has(colour):
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = colour
		_effect_materials[colour] = material
	return _effect_materials[colour]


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
