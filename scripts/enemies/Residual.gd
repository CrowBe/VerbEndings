class_name Residual
extends CharacterBody3D
## Basic PVE hostile that attacks in swarms. Chases the nearest stable
## Subject and bites on contact. PVERound stages every Residual behind a
## physical Adaptive Containment opening before it crosses onto the Test Floor.
##
## Residuals start without grammar. Survival develops one seeded Adverb,
## while Destabilising a Subject may grant that Subject's Verb. These are
## independent, capped states: neither can replace or grant the other.
##
## NETWORK: Residuals are server-owned. Spawns, evolutions, hits, and
## Destabilisations all originate server-side and broadcast via the RPC hooks
## below.

## NETWORK: replication boundary — broadcast; PVERound scores it.
signal residual_destabilised(residual: Residual, attacker_player_id: int)
signal facility_entry_completed(residual: Residual, opening_id: StringName)
## NETWORK: replication boundary — broadcast for evolution VFX/nameplate.
signal adverb_developed(residual: Residual, adverb: AdverbType)
signal verb_assumed(residual: Residual, verb: Enums.VerbType)

enum AdverbType {
	NONE,
	QUICKLY,
	VIOLENTLY,
	RELENTLESSLY,
}

const MATERIAL_SCENE: PackedScene = preload("res://scenes/Material.tscn")
const BASE_STABILITY: float = 20.0
const BASE_IMPACT_STRENGTH: float = 6.0
const BASE_SPEED: float = 3.0
const ATTACK_RANGE: float = 1.6
const ATTACK_COOLDOWN: float = 1.2
const FACILITY_ENTRY_SPEED: float = 4.5
const KNOCKBACK_DECAY: float = 7.0
const KNOCKBACK_REST_SPEED: float = 0.05

@export_range(0.0, 100.0, 0.1) var material_shed_amount: float = 10.0
@export_range(0.0, 1.0, 0.01) var material_shed_probability: float = 0.35
@export_range(0.0, 1.0, 0.01) var destabilise_shed_probability: float = 1.0
## Seeded survival window and Adverb magnitudes are balance data.
@export_range(0.0, 600.0, 1.0) var adverb_survival_time_min: float = 75.0
@export_range(0.0, 600.0, 1.0) var adverb_survival_time_max: float = 105.0
@export_range(0.1, 5.0, 0.05) var quickly_speed_multiplier: float = 1.45
@export_range(0.1, 5.0, 0.05) var quickly_action_speed_multiplier: float = 1.25
@export_range(0.1, 5.0, 0.05) var violently_speed_multiplier: float = 1.1
@export_range(0.1, 5.0, 0.05) var violently_impact_multiplier: float = 1.6
@export_range(0.1, 5.0, 0.05) var relentlessly_speed_multiplier: float = 1.2
@export_range(0.1, 5.0, 0.05) var relentlessly_action_speed_multiplier: float = 1.5

## Stat mutations applied when a residual takes on a verb.
const VERB_MUTATIONS: Dictionary = {
	Enums.VerbType.NONE: {"stability": 1.0, "impact": 1.0, "speed": 1.0},
	Enums.VerbType.BURN: {"stability": 1.0, "impact": 1.5, "speed": 1.1},
	Enums.VerbType.SHIELD: {"stability": 1.8, "impact": 0.9, "speed": 0.9},
	Enums.VerbType.GROW: {"stability": 1.6, "impact": 1.3, "speed": 0.8},
	Enums.VerbType.STRETCH: {"stability": 1.0, "impact": 1.2, "speed": 1.2},
	Enums.VerbType.ROLL: {"stability": 1.1, "impact": 1.1, "speed": 1.5},
	Enums.VerbType.JUMP: {"stability": 1.0, "impact": 1.1, "speed": 1.3},
	Enums.VerbType.BOUNCE: {"stability": 1.2, "impact": 1.0, "speed": 1.4},
	Enums.VerbType.FREEZE: {"stability": 1.3, "impact": 1.2, "speed": 1.0},
	Enums.VerbType.REWIND: {"stability": 1.4, "impact": 1.2, "speed": 1.1},
}

## Difficulty scale at spawn time (grows over the round).
## NETWORK: replication boundary — set at spawn, sync once.
var strength_multiplier: float = 1.0
## NETWORK: replication boundary — sync for Stability readouts.
var stability: float = BASE_STABILITY
## NETWORK: replication boundary — sync for verb glow/nameplate.
var verb: Enums.VerbType = Enums.VerbType.NONE
## NETWORK: replication boundary — sync for behavioural overlay/nameplate.
var adverb: AdverbType = AdverbType.NONE
var adverb_development_time: float = INF
## The authored physical opening used for this Residual's entry.
## NETWORK: replicated for presentation diagnostics; the host owns movement.
var entry_opening_id: StringName = &""
var entry_complete: bool = true

var _attack_timer: float = 0.0
var _survival_time: float = 0.0
var _rng := RandomNumberGenerator.new()
## Movement slow from a player's FREEZE activation (1.0 = full speed).
## NETWORK: replication boundary — sync for a frost-tint shader later.
var _slow_factor: float = 1.0
var _slow_timer: float = 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _entry_target: Vector3 = Vector3.ZERO
var _entry_reveal_delay: float = 0.0
var _lure_target: Vector3 = Vector3.ZERO
var _lure_time_remaining: float = 0.0
## Horizontal shove from Subject Impacts, layered over chase movement.
var _knockback_velocity: Vector3 = Vector3.ZERO

static var _cached_roster_bodies: Array[Node] = []
static var _cached_roster_frame: int = -1


## Configure at spawn, before add_child.
@onready var animation_adapter: AnimationAdapter = $AnimationAdapter


func setup(p_strength_multiplier: float, grammar_seed: int = 0) -> void:
	strength_multiplier = p_strength_multiplier
	stability = BASE_STABILITY * strength_multiplier
	_rng.seed = grammar_seed
	var lower := minf(adverb_survival_time_min, adverb_survival_time_max)
	var upper := maxf(adverb_survival_time_min, adverb_survival_time_max)
	adverb_development_time = _rng.randf_range(lower, upper)


func _physics_process(delta: float) -> void:
	if not NetworkSession.can_simulate():
		return
	# NETWORK: AI runs on the server only; clients interpolate transforms.
	_survival_time += delta
	if adverb == AdverbType.NONE and _survival_time >= adverb_development_time:
		develop_adverb()
	if not is_on_floor():
		velocity.y -= _gravity * delta
	_attack_timer = maxf(_attack_timer - delta, 0.0)
	if _slow_timer > 0.0:
		_slow_timer -= delta
		if _slow_timer <= 0.0:
			_slow_factor = 1.0
			_present_frost_tint()
	_lure_time_remaining = maxf(_lure_time_remaining - delta, 0.0)

	if not entry_complete:
		_advance_facility_entry(delta)
		return

	_knockback_velocity *= exp(-KNOCKBACK_DECAY * delta)
	if _knockback_velocity.length() < KNOCKBACK_REST_SPEED:
		_knockback_velocity = Vector3.ZERO

	var target: Node3D = null
	var target_position: Vector3
	var is_lured: bool = _lure_time_remaining > 0.0
	if is_lured:
		target_position = _lure_target
	else:
		target = _nearest_stable_player()
		if target == null:
			velocity.x = _knockback_velocity.x
			velocity.z = _knockback_velocity.z
			move_and_slide()
			animation_adapter.update_locomotion(0.0, is_on_floor())
			return
		target_position = target.global_position

	var to_target: Vector3 = target_position - global_position
	to_target.y = 0.0
	animation_adapter.face_direction(to_target, minf(1.0, 12.0 * delta))
	var distance: float = to_target.length()
	if distance > ATTACK_RANGE:
		var chase: Vector3 = to_target.normalized() * get_speed()
		velocity.x = chase.x
		velocity.z = chase.z
	elif not is_lured:
		velocity.x = 0.0
		velocity.z = 0.0
		if _attack_timer == 0.0:
			_attack_timer = ATTACK_COOLDOWN / _adverb_action_speed()
			animation_adapter.play_basic_hit()
			target.apply_impact(get_impact_strength(), self)
	else:
		velocity.x = 0.0
		velocity.z = 0.0
	velocity.x += _knockback_velocity.x
	velocity.z += _knockback_velocity.z
	move_and_slide()
	animation_adapter.update_locomotion(
			Vector2(velocity.x, velocity.z).length(), is_on_floor())


## Shoves this Residual; the horizontal part decays over a fraction of a
## second. Residuals still crossing their entry opening ignore it.
## NETWORK: server-side only; positions replicate through the transform.
func apply_knockback(impulse: Vector3) -> void:
	if not entry_complete:
		return
	_knockback_velocity += Vector3(impulse.x, 0.0, impulse.z)
	if impulse.y > 0.0:
		velocity.y = maxf(velocity.y, impulse.y)


## Begins concealed behind an authored opening, then becomes visible while
## crossing its threshold. There is deliberately no generic spawn-effect path.
func begin_facility_entry(
	opening_id: StringName,
	staging_position: Vector3,
	threshold_position: Vector3,
	reveal_delay: float = 0.15,
) -> void:
	entry_opening_id = opening_id
	entry_complete = false
	_entry_target = threshold_position
	_entry_reveal_delay = maxf(reveal_delay, 0.0)
	global_position = staging_position
	velocity = Vector3.ZERO
	visible = false


func lure_to(target_position: Vector3, duration: float) -> void:
	_lure_target = target_position
	_lure_time_remaining = maxf(duration, 0.0)


func is_lured() -> bool:
	return _lure_time_remaining > 0.0


func _advance_facility_entry(delta: float) -> void:
	if _entry_reveal_delay > 0.0:
		_entry_reveal_delay = maxf(_entry_reveal_delay - delta, 0.0)
		if _entry_reveal_delay > 0.0:
			return
		visible = true
	var to_threshold: Vector3 = _entry_target - global_position
	to_threshold.y = 0.0
	if to_threshold.length() <= 0.2:
		global_position.x = _entry_target.x
		global_position.z = _entry_target.z
		velocity.x = 0.0
		velocity.z = 0.0
		entry_complete = true
		facility_entry_completed.emit(self, entry_opening_id)
		return
	animation_adapter.face_direction(to_threshold, 1.0)
	var entry_velocity: Vector3 = to_threshold.normalized() * FACILITY_ENTRY_SPEED
	velocity.x = entry_velocity.x
	velocity.z = entry_velocity.z
	move_and_slide()
	animation_adapter.update_locomotion(
			Vector2(velocity.x, velocity.z).length(), is_on_floor())


## Stability Loss from a player's verb attack.
## NETWORK: replication boundary — server applies, then broadcasts.
func take_hit(amount: float, attacker_player_id: int) -> void:
	if stability <= 0.0:
		return
	stability -= amount
	if animation_adapter.has_method(&"play_hit_flash"):
		animation_adapter.call(&"play_hit_flash")
	_shed_material(material_shed_probability)
	if stability <= 0.0:
		animation_adapter.play_destabilise()
		_shed_material(destabilise_shed_probability)
		residual_destabilised.emit(self, attacker_player_id)
		queue_free()


## FREEZE control effect: multiply speed down for a duration. Stacking
## applications keep the strongest slow and refresh the timer.
## NETWORK: replication boundary — server applies, broadcast for VFX.
func apply_slow(factor: float, duration: float) -> void:
	var previous_factor: float = _slow_factor
	_slow_factor = minf(_slow_factor, factor)
	_slow_timer = maxf(_slow_timer, duration)
	if _slow_factor != previous_factor:
		_present_frost_tint()


func _present_frost_tint() -> void:
	if animation_adapter.has_method(&"set_frost_tint"):
		animation_adapter.call(&"set_frost_tint", _slow_factor < 1.0)


## Select exactly one Adverb from this Residual's seeded stream.
func develop_adverb() -> void:
	if adverb != AdverbType.NONE:
		return
	var candidates: Array[AdverbType] = [
		AdverbType.QUICKLY,
		AdverbType.VIOLENTLY,
		AdverbType.RELENTLESSLY,
	]
	adverb = candidates[_rng.randi_range(0, candidates.size() - 1)]
	animation_adapter.apply_adverb_treatment(adverb)
	adverb_developed.emit(self, adverb)


## Assumption only occurs on a Subject's Destabilisation and never replaces
## an already assumed Verb.
## NETWORK: replication boundary — server-side, from PVERound's
## Destabilisation hook.
func assume_verb(victim_verb: Enums.VerbType) -> void:
	if victim_verb == Enums.VerbType.NONE or verb != Enums.VerbType.NONE:
		return
	_take_on_verb(victim_verb)


func get_impact_strength() -> float:
	return BASE_IMPACT_STRENGTH * strength_multiplier * _mutation().impact \
			* _adverb_impact()


func get_speed() -> float:
	return BASE_SPEED * strength_multiplier * _mutation().speed \
			* _adverb_speed() * _slow_factor


func _take_on_verb(new_verb: Enums.VerbType) -> void:
	verb = new_verb
	# The stability mutation applies to the remaining pool; it is not a
	# full Restabilisation.
	stability *= _mutation().stability
	animation_adapter.apply_verb_treatment(verb)
	animation_adapter.play_verb_expression(Enums.verb_name(verb))
	verb_assumed.emit(self, verb)


func _mutation() -> Dictionary:
	return VERB_MUTATIONS.get(verb, VERB_MUTATIONS[Enums.VerbType.NONE])


func _adverb_speed() -> float:
	match adverb:
		AdverbType.QUICKLY:
			return quickly_speed_multiplier
		AdverbType.VIOLENTLY:
			return violently_speed_multiplier
		AdverbType.RELENTLESSLY:
			return relentlessly_speed_multiplier
	return 1.0


func _adverb_impact() -> float:
	return violently_impact_multiplier if adverb == AdverbType.VIOLENTLY else 1.0


func _adverb_action_speed() -> float:
	match adverb:
		AdverbType.QUICKLY:
			return quickly_action_speed_multiplier
		AdverbType.RELENTLESSLY:
			return relentlessly_action_speed_multiplier
	return 1.0


func _nearest_stable_player() -> Node3D:
	var tick: int = Engine.get_physics_frames()
	if _cached_roster_frame != tick:
		_cached_roster_frame = tick
		_cached_roster_bodies = SubjectRoster.bodies()
	var best: Node3D = null
	var best_distance: float = INF
	for body: Node in _cached_roster_bodies:
		if not is_instance_valid(body) or body.is_destabilised:
			continue
		var distance: float = global_position.distance_squared_to(body.global_position)
		if distance < best_distance:
			best_distance = distance
			best = body
	return best


func _shed_material(probability: float) -> void:
	if material_shed_amount <= 0.0 or randf() > clampf(probability, 0.0, 1.0):
		return
	var material_resource: MaterialResource = MATERIAL_SCENE.instantiate()
	material_resource.absorb_amount = material_shed_amount
	get_parent().add_child(material_resource)
	material_resource.global_position = global_position
