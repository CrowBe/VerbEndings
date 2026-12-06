extends CharacterBody3D
## Third-person player controller for Verb Endings (Fall Guys-style blob).
##
## Movement: camera orbits via a yaw pivot (CameraRig) + pitched SpringArm3D;
## WASD is camera-relative and the presentation turns to face travel. The rig
## trails the body with frame-rate-independent smoothing, and Verb impulses and
## knockback ride on top of steered movement, decaying independently.
## Combat: a comical BIG FIST punch (left mouse) is the universal Impact —
## it destabilises residuals, affects Subjects in PVP rounds, and drives
## environment apparatus. Verb Expression (right mouse, 5s cooldown) fires the Verb's
## unique move and spends Stability.
## A loose "Tether Check" penalizes drifting too far from the chain partner.
##
## Network sessions use host simulation with explicit state snapshots. The
## owning client submits input intent; it never writes gameplay state.

## Fired when an external Impact reduces Stability to zero.
## NETWORK: replication boundary — server decides, then broadcasts.
signal destabilised(player: Node, source: Node)
signal critical_stability_changed(is_critical: bool)
signal material_absorbed(amount: float)
## NETWORK: replication boundary — broadcast so remote peers play the
## punch/Expression animation on their copy of this body.
signal hit_performed
signal verb_expressed(verb: Enums.VerbType)

const MATERIAL_SCENE: PackedScene = preload("res://scenes/Material.tscn")
const MOUSE_SENSITIVITY: float = 0.003
const CAMERA_PITCH_MIN: float = deg_to_rad(-75.0)
const CAMERA_PITCH_MAX: float = deg_to_rad(25.0)
const BLOB_TURN_SPEED: float = 10.0

const DEFAULT_CAMERA_PITCH: float = deg_to_rad(-16.0)
const DEFAULT_SPRING_LENGTH: float = 5.2
const DROP_SPRING_LENGTH: float = 11.0
const DEFAULT_FOV: float = 75.0
const DROP_FOV: float = 84.0
const BOOST_FOV: float = 81.0
const CAMERA_PIVOT_HEIGHT: float = 1.35
const CAMERA_FOLLOW_SPEED: float = 16.0
const CAMERA_VERTICAL_FOLLOW_SPEED: float = 10.0
const CAMERA_FOV_SPEED: float = 6.0
const DROP_FRAMING_RESTORE_TIME: float = 0.45
## Spring arm hit length below which the Subject fades and the pivot lifts.
const CAMERA_FADE_DISTANCE: float = 1.4
const CAMERA_FADE_MIN_DISTANCE: float = 0.55
const CAMERA_WALL_LIFT: float = 0.25
const CAMERA_TRAUMA_DECAY: float = 2.6
const CAMERA_SHAKE_OFFSET: float = 0.14
const BASIC_HIT_TRAUMA: float = 0.16
const BURN_TRAUMA: float = 0.32
const BURST_TRAUMA: float = 0.12
const IMPACT_TRAUMA: float = 0.26

const WALK_SPEED: float = 5.0
const JUMP_VELOCITY: float = 4.5
const GROUND_ACCEL: float = 42.0
const GROUND_DECEL: float = 34.0
const AIR_ACCEL: float = 32.0
## Air braking stays high enough that releasing forward during a Drop stops
## the Subject on its landing pad.
const AIR_DECEL: float = 16.0
const COYOTE_TIME: float = 0.12
const JUMP_BUFFER_TIME: float = 0.12
## Exponential decay rates for Verb impulses and knockback.
const IMPULSE_FLOOR_DECAY: float = 5.5
const IMPULSE_AIR_DECAY: float = 2.2
const IMPULSE_REST_SPEED: float = 0.05

## Distance from the paired partner beyond which the tether starts to strain.
const TETHER_RANGE: float = 15.0
## Movement speed multiplier while the tether is strained.
const TETHER_SPEED_PENALTY: float = 0.6
## chain_sync drain per second while out of range, and regen rate in range.
const CHAIN_SYNC_DRAIN_RATE: float = 0.25
const CHAIN_SYNC_REGEN_RATE: float = 0.10

const BASELINE_STABILITY: float = 100.0
const CRITICAL_STABILITY_MAX: float = 9.0
## Percentage of baseline Stability restored each second. This is balance
## data and may be overridden per Subject.
@export_range(0.0, 100.0, 0.1) var stabilisation_rate: float = 1.0
## Stability lost when this Subject's Partner is Eliminated during an
## Experiment. Severance Loss is balance data and cannot Destabilise.
@export_range(0.0, 100.0, 0.1) var severance_loss: float = 15.0
## Material shed by a Subject Impact is balance data. Destabilisation makes
## one additional shed roll because it is the strongest possible Impact.
@export_range(0.0, 100.0, 0.1) var material_shed_amount: float = 10.0
@export_range(0.0, 1.0, 0.01) var material_shed_probability: float = 0.35
@export_range(0.0, 1.0, 0.01) var destabilise_shed_probability: float = 1.0

## Basic hit: the big fist.
const HIT_COOLDOWN: float = 0.6
const HIT_IMPACT_STRENGTH: float = 10.0
const HIT_KNOCKBACK: float = 8.5
const HIT_KNOCKBACK_LIFT: float = 1.5
const PVP_HIT_KNOCKBACK: float = 9.0
const PVP_HIT_KNOCKBACK_LIFT: float = 1.6
const AREA_KNOCKBACK: float = 11.0
const AREA_KNOCKBACK_LIFT: float = 2.0
## Reach for driving environment apparatus with a punch.
const APPARATUS_REACH: float = 4.0

## Verb Expression: deliberately low cooldown so Verbs stay the core loop.
const VERB_COOLDOWN: float = 5.0
## Base Expression Costs are balance data and can be overridden per Subject.
@export var expression_costs: Dictionary = {
	Enums.VerbType.BURN: 10.0,
	Enums.VerbType.SHIELD: 10.0,
	Enums.VerbType.GROW: 10.0,
	Enums.VerbType.STRETCH: 10.0,
	Enums.VerbType.ROLL: 10.0,
	Enums.VerbType.JUMP: 10.0,
	Enums.VerbType.BOUNCE: 10.0,
	Enums.VerbType.FREEZE: 10.0,
	Enums.VerbType.REWIND: 10.0,
}
## Overdrive changes exactly one value: Verb Expression cooldown.
const OVERDRIVE_COOLDOWN_MULTIPLIER: float = 0.5
## How long timed verb buffs (SHIELD/GROW/ROLL) last.
const BUFF_DURATION: float = 3.0
## Radius for area verb effects (BURN nova, FREEZE ring).
const VERB_AREA_RADIUS: float = 4.0
const BURN_NOVA_IMPACT_STRENGTH: float = 14.0
const FREEZE_SLOW_FACTOR: float = 0.45
const STRETCH_LUNGE_SPEED: float = 14.5
const STRETCH_HOP_VELOCITY: float = 1.8
## How long a STRETCH lunge widens the local camera.
const STRETCH_FOV_TIME: float = 0.5
const REWIND_SECONDS: float = 4.0
## Breadcrumbs older than this are never a REWIND destination.
const REWIND_HISTORY_SECONDS: float = REWIND_SECONDS + 0.5
const BREADCRUMB_INTERVAL: float = 0.08
## Covers REWIND_HISTORY_SECONDS at BREADCRUMB_INTERVAL with headroom.
const BREADCRUMB_CAPACITY: int = 64

## The verb this player wields. Set via set_character_identity() so the
## Character Identity name stays in lockstep with the verb.
## NETWORK: replication boundary — server-assigned, sync to all peers.
var assigned_verb: Enums.VerbType = Enums.VerbType.NONE

## Character Identity: display name derived from the verb (e.g. "Burn").
## Uniqueness is enforced by LobbyManager.select_verb().
## NETWORK: replication boundary — sync to all peers for nameplates.
var character_name: String = ""

## Only one Subject consumes keyboard and mouse input in local quick start.
## Network authority replaces this flag when multiplayer transport lands.
var accepts_local_input: bool = true

## Peer id of the chained partner. Deliberately untyped:
##   int  = partner's peer id (own id = Self-Chain)
##   -1   = not yet paired
##   null = Solo state (the Collapse dissolved every Pair)
## NETWORK: replication boundary — server-assigned, sync to all peers.
var paired_partner_id = -1

## How "in sync" this chain is, 0.0 (severed) to 1.0 (fully linked).
## NETWORK: replication boundary — server-computed, sync to all peers.
var chain_sync: float = 1.0

## True while a Self-Chain or the Collapse grants Overdrive.
## NETWORK: replication boundary — server-assigned, sync to all peers.
var is_overdrive: bool = false

## NETWORK: replication boundary — server-authoritative, sync to all peers.
var stability: float = BASELINE_STABILITY
## NETWORK: replication boundary — server-authoritative, sync to all peers.
var is_destabilised: bool = false
var is_critical_stability: bool = false

## SHIELD Expression: absorbs external Stability loss while true.
## NETWORK: replication boundary — server-authoritative, sync to peers.
var shield_active: bool = false

## Cached reference to the partner's body. Local-only; never replicated.
var _partner_body: Node3D = null

var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")

## Combat timers/buffs. Server-authoritative; cooldown remainder is synced
## only to the owning peer for its HUD.
var _hit_timer: float = 0.0
var _verb_timer: float = 0.0
var _buff_time_left: float = 0.0
var _speed_buff: float = 1.0
var _power_buff: float = 1.0
## BOUNCE Expression: landings re-launch while charges remain.
var _bounce_charges: int = 0
var _was_on_floor: bool = true
## Steered horizontal velocity and the separately decaying impulse from
## Verb lunges and knockback. Both stay on the X/Z plane.
var _move_velocity: Vector3 = Vector3.ZERO
var _impulse_velocity: Vector3 = Vector3.ZERO
var _coyote_timer: float = 0.0
var _jump_buffer_timer: float = 0.0

var _in_drop_framing := false
var _restore_drop_pitch := false
var _approach_pitch: float = DEFAULT_CAMERA_PITCH
var _camera_tween: Tween
var _pitch_tween: Tween
var _camera_trauma: float = 0.0
var _camera_fade_alpha: float = 1.0
var _stretch_fov_time: float = 0.0
var _tether_visible := false
var _shake_rng := RandomNumberGenerator.new()

## REWIND breadcrumb ring buffer, sampled every BREADCRUMB_INTERVAL.
var _breadcrumb_times := PackedFloat64Array()
var _breadcrumb_positions := PackedVector3Array()
var _breadcrumb_head: int = 0
var _breadcrumb_count: int = 0

@onready var camera_rig: Node3D = $CameraRig
@onready var spring_arm: SpringArm3D = $CameraRig/SpringArm3D
@onready var camera: Camera3D = $CameraRig/SpringArm3D/Camera3D
@onready var animation_adapter: AnimationAdapter = $AnimationAdapter
@onready var hit_box: Area3D = $Visual/HitBox


func _ready() -> void:
	# Menus and the lobby own the cursor until the Subject is in a Laboratory.
	if accepts_local_input and TrialCoordinator.current_phase in [
			TrialCoordinator.Phase.LABORATORY_ENTRY,
			TrialCoordinator.Phase.EXPERIMENT,
			TrialCoordinator.Phase.COLLAPSE]:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	camera.current = accepts_local_input
	spring_arm.collision_mask = 1 if camera.current else 0
	# The rig is top-level so orbiting the camera never twists the body.
	camera_rig.top_level = true
	# The sphere cast starts inside the capsule, so the body must not block it.
	spring_arm.add_excluded_object(get_rid())
	snap_camera_to_subject()
	_breadcrumb_times.resize(BREADCRUMB_CAPACITY)
	_breadcrumb_positions.resize(BREADCRUMB_CAPACITY)
	animation_adapter.apply_verb_treatment(assigned_verb)
	animation_adapter.update_locomotion(0.0, true)
	animation_adapter.basic_hit_impact.connect(_resolve_hit)
	critical_stability_changed.connect(animation_adapter.present_critical_stability)


func _unhandled_input(event: InputEvent) -> void:
	if not accepts_local_input:
		return
	# NETWORK: input handling must run only on the authority peer.
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		if event.relative.y != 0.0:
			_restore_drop_pitch = false
			if _pitch_tween != null:
				_pitch_tween.kill()
		camera_rig.rotate_y(-event.relative.x * MOUSE_SENSITIVITY)
		spring_arm.rotation.x = clampf(
				spring_arm.rotation.x - event.relative.y * MOUSE_SENSITIVITY,
				CAMERA_PITCH_MIN, CAMERA_PITCH_MAX)
	elif event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = (
			Input.MOUSE_MODE_VISIBLE
			if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
			else Input.MOUSE_MODE_CAPTURED
		)


func _camera_relative_input() -> Vector2:
	var stick := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var world_direction := camera_rig.global_basis * Vector3(stick.x, 0.0, stick.y)
	return Vector2(world_direction.x, world_direction.z)


func _process(delta: float) -> void:
	_update_camera(delta)
	_update_partner_tether()


## Places the camera pivot on the Subject without smoothing, for cuts such as
## Drop placement and REWIND.
func snap_camera_to_subject() -> void:
	camera_rig.global_position = global_position + Vector3.UP * CAMERA_PIVOT_HEIGHT


## Adds short-lived camera shake; trauma is squared into the offset.
func add_camera_trauma(amount: float) -> void:
	_camera_trauma = clampf(_camera_trauma + amount, 0.0, 1.0)


func _update_camera(delta: float) -> void:
	var active := camera.current
	var desired_mask: int = 1 if active else 0
	if spring_arm.collision_mask != desired_mask:
		spring_arm.collision_mask = desired_mask
	if not active:
		return
	var target := global_position + Vector3.UP * (CAMERA_PIVOT_HEIGHT + _camera_wall_lift())
	var pivot := camera_rig.global_position
	var horizontal_weight := 1.0 - exp(-CAMERA_FOLLOW_SPEED * delta)
	var vertical_speed := CAMERA_FOLLOW_SPEED if _was_on_floor \
			else CAMERA_VERTICAL_FOLLOW_SPEED
	var vertical_weight := 1.0 - exp(-vertical_speed * delta)
	pivot.x = lerpf(pivot.x, target.x, horizontal_weight)
	pivot.z = lerpf(pivot.z, target.z, horizontal_weight)
	pivot.y = lerpf(pivot.y, target.y, vertical_weight)
	camera_rig.global_position = pivot

	# The spring arm owns the camera transform, so shake uses the view
	# offsets. The rig's yaw stays untouched so steering remains exact.
	if _camera_trauma > 0.0:
		_camera_trauma = maxf(_camera_trauma - CAMERA_TRAUMA_DECAY * delta, 0.0)
		var shake := _camera_trauma * _camera_trauma * CAMERA_SHAKE_OFFSET
		camera.h_offset = _shake_rng.randf_range(-shake, shake)
		camera.v_offset = _shake_rng.randf_range(-shake, shake)

	_stretch_fov_time = maxf(_stretch_fov_time - delta, 0.0)
	if _camera_tween == null or not _camera_tween.is_running():
		camera.fov = lerpf(camera.fov, _target_fov(), 1.0 - exp(-CAMERA_FOV_SPEED * delta))


func _target_fov() -> float:
	if _in_drop_framing:
		return DROP_FOV
	if _speed_buff > 1.0 or _stretch_fov_time > 0.0:
		return BOOST_FOV
	return DEFAULT_FOV


## Fades the Subject as the camera is pushed into it and returns the pivot
## lift that keeps a wall-pressed camera above the body.
func _camera_wall_lift() -> float:
	var alpha := 1.0
	if accepts_local_input and camera.current:
		var hit_length := spring_arm.get_hit_length()
		if hit_length < CAMERA_FADE_DISTANCE:
			alpha = clampf((hit_length - CAMERA_FADE_MIN_DISTANCE)
					/ (CAMERA_FADE_DISTANCE - CAMERA_FADE_MIN_DISTANCE), 0.0, 1.0)
	if alpha != _camera_fade_alpha:
		_camera_fade_alpha = alpha
		if animation_adapter.has_method(&"set_camera_proximity_fade"):
			animation_adapter.call(&"set_camera_proximity_fade", alpha)
	return (1.0 - alpha) * CAMERA_WALL_LIFT


func _update_partner_tether() -> void:
	if not animation_adapter.has_method(&"update_partner_tether"):
		return
	var partner: Node3D = null
	# One Subject per Pair owns the tether visual so opposing beams never z-fight.
	if paired_partner_id is int and get_multiplayer_authority() < paired_partner_id \
			and not is_destabilised and _camera_fade_alpha >= 0.5:
		partner = _resolve_partner()
	if partner != null and partner != self and not partner.get(&"is_destabilised"):
		var is_strained: bool = global_position.distance_to(partner.global_position) \
				> TETHER_RANGE
		animation_adapter.call(&"update_partner_tether",
				partner.global_position + Vector3.UP * 0.42, true, is_strained,
				AnimationAdapter.VERB_COLOURS.get(assigned_verb, Color.WHITE))
		_tether_visible = true
	elif _tether_visible:
		animation_adapter.call(&"update_partner_tether",
				Vector3.ZERO, false, false, Color.WHITE)
		_tether_visible = false


## Pulls the camera wide and aims the rig at the closest landing pad, so
## holding forward steers straight onto it.
func frame_drop(landing_areas: Node3D) -> void:
	var closest: Node3D = null
	for area: Node3D in landing_areas.get_children():
		if closest == null or global_position.distance_squared_to(area.global_position) \
				< global_position.distance_squared_to(closest.global_position):
			closest = area
	if closest == null:
		return
	if _camera_tween != null:
		_camera_tween.kill()
	if _pitch_tween != null:
		_pitch_tween.kill()
	_in_drop_framing = true
	_approach_pitch = DEFAULT_CAMERA_PITCH
	_restore_drop_pitch = true
	snap_camera_to_subject()
	var offset := closest.global_position - camera_rig.global_position
	camera_rig.rotation.y = atan2(-offset.x, -offset.z)
	var horizontal := Vector2(offset.x, offset.z).length()
	spring_arm.rotation.x = clampf(atan2(offset.y, horizontal) + deg_to_rad(2.0),
			deg_to_rad(-46.0), deg_to_rad(-30.0))
	spring_arm.spring_length = DROP_SPRING_LENGTH
	camera.fov = DROP_FOV


## Eases the Drop overview back to the play camera. Runs on this Subject's
## landing and again when the Experiment starts; only the first has effect.
func finish_drop_framing() -> void:
	if not _in_drop_framing:
		return
	_in_drop_framing = false
	if _camera_tween != null:
		_camera_tween.kill()
	_camera_tween = create_tween().set_parallel() \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_camera_tween.tween_property(spring_arm, "spring_length",
			DEFAULT_SPRING_LENGTH, DROP_FRAMING_RESTORE_TIME)
	_camera_tween.tween_property(camera, "fov", DEFAULT_FOV, DROP_FRAMING_RESTORE_TIME)
	if _restore_drop_pitch:
		_restore_drop_pitch = false
		if _pitch_tween != null:
			_pitch_tween.kill()
		_pitch_tween = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_pitch_tween.tween_property(spring_arm, "rotation:x", _approach_pitch,
				DROP_FRAMING_RESTORE_TIME)


func _combat_input_active() -> bool:
	return accepts_local_input and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
			and TrialCoordinator.current_phase in [
				TrialCoordinator.Phase.EXPERIMENT, TrialCoordinator.Phase.COLLAPSE]


func _physics_process(delta: float) -> void:
	if NetworkSession.is_client():
		if accepts_local_input:
			NetworkSession.submit_movement(_camera_relative_input(),
					Input.is_action_just_pressed("jump"))
			if _combat_input_active() and Input.is_action_just_pressed("basic_hit"):
				NetworkSession.request_basic_hit()
			if _combat_input_active() and Input.is_action_just_pressed("verb_expression"):
				NetworkSession.request_verb_expression()
		return

	if is_destabilised:
		return

	_apply_stabilisation(delta)
	_tick_combat_timers(delta)
	_record_rewind_breadcrumb()

	var on_floor := is_on_floor()
	if not on_floor:
		velocity.y -= _gravity * delta
	_coyote_timer = COYOTE_TIME if on_floor else maxf(_coyote_timer - delta, 0.0)

	var network_jump: bool = NetworkSession.consume_jump_intent(
			get_multiplayer_authority()) if NetworkSession.is_host() else false
	if (accepts_local_input and Input.is_action_just_pressed("jump")) or network_jump:
		_jump_buffer_timer = JUMP_BUFFER_TIME
	else:
		_jump_buffer_timer = maxf(_jump_buffer_timer - delta, 0.0)
	if _jump_buffer_timer > 0.0 and _coyote_timer > 0.0:
		velocity.y = JUMP_VELOCITY
		_jump_buffer_timer = 0.0
		_coyote_timer = 0.0
		animation_adapter.play_jump_start()
	if _combat_input_active() and Input.is_action_just_pressed("basic_hit"):
		basic_hit()
	if _combat_input_active() and Input.is_action_just_pressed("verb_expression"):
		express_verb()

	var speed: float = WALK_SPEED * _speed_buff * _tether_check(delta)

	# Both local and remote intents are in world X/Z.
	var input_dir: Vector2 = Vector2.ZERO
	if accepts_local_input:
		input_dir = _camera_relative_input()
	elif NetworkSession.is_host():
		input_dir = NetworkSession.get_movement_intent(get_multiplayer_authority())
	var direction := Vector3(input_dir.x, 0.0, input_dir.y).normalized()

	var acceleration: float
	if direction:
		animation_adapter.face_direction(direction, BLOB_TURN_SPEED * delta)
		acceleration = GROUND_ACCEL if on_floor else AIR_ACCEL
	else:
		acceleration = GROUND_DECEL if on_floor else AIR_DECEL
	_move_velocity = _move_velocity.move_toward(direction * speed, acceleration * delta)
	velocity.x = _move_velocity.x + _impulse_velocity.x
	velocity.z = _move_velocity.z + _impulse_velocity.z

	move_and_slide()
	animation_adapter.update_locomotion(
			Vector2(velocity.x, velocity.z).length(), is_on_floor())
	_decay_impulse(delta)

	var landed := is_on_floor() and not _was_on_floor
	# BOUNCE: while charges remain, every landing re-launches the blob.
	if _bounce_charges > 0 and landed:
		velocity.y = JUMP_VELOCITY * 1.1
		_bounce_charges -= 1
		animation_adapter.play_jump_start()
	elif landed:
		animation_adapter.play_land()
	if landed and _in_drop_framing:
		finish_drop_framing()
	_was_on_floor = is_on_floor()


func _decay_impulse(delta: float) -> void:
	var rate := IMPULSE_FLOOR_DECAY if is_on_floor() else IMPULSE_AIR_DECAY
	_impulse_velocity *= exp(-rate * delta)
	if _impulse_velocity.length() < IMPULSE_REST_SPEED:
		_impulse_velocity = Vector3.ZERO


## Adds a decaying shove to this Subject. SHIELD and Destabilisation ignore it.
func apply_knockback(impulse: Vector3) -> void:
	if is_destabilised or shield_active:
		return
	_impulse_velocity += Vector3(impulse.x, 0.0, impulse.z)
	if impulse.y > 0.0:
		velocity.y = maxf(velocity.y, impulse.y)


## Drops all carried momentum, for placements outside normal movement.
func clear_motion() -> void:
	velocity = Vector3.ZERO
	_move_velocity = Vector3.ZERO
	_impulse_velocity = Vector3.ZERO


## This Subject's replicated gameplay state. The owning peer's remaining Verb
## Expression cooldown travels with it for that peer's HUD.
## NETWORK: host-authored, applied verbatim by every client.
func snapshot() -> Dictionary:
	return {
		"player_id": get_multiplayer_authority(),
		"transform": global_transform,
		"velocity": velocity,
		"grounded": is_on_floor(),
		"facing": animation_adapter.get_facing_direction(),
		"stability": stability,
		"verb_cooldown": _verb_timer,
		"destabilised": is_destabilised,
		"partner_id": paired_partner_id,
		"chain_sync": chain_sync,
		"overdrive": is_overdrive,
		"shield_active": shield_active,
		"grow_active": _power_buff > 1.0,
		"roll_active": _speed_buff > 1.0,
	}


func apply_replicated_state(state: Dictionary) -> void:
	global_transform = state.get("transform", global_transform)
	velocity = state.get("velocity", velocity)
	var travel := Vector3(velocity.x, 0.0, velocity.z)
	animation_adapter.face_direction(state.get("facing", travel), 1.0)
	var grounded: bool = state.get("grounded", is_zero_approx(velocity.y))
	animation_adapter.update_locomotion(travel.length(), grounded)
	if grounded and not _was_on_floor:
		animation_adapter.play_land()
	elif not grounded and _was_on_floor and velocity.y > 0:
		animation_adapter.play_jump_start()
	if grounded and not _was_on_floor and _in_drop_framing:
		finish_drop_framing()
	_was_on_floor = grounded
	_set_stability(state.get("stability", stability))
	_verb_timer = state.get("verb_cooldown", 0.0)
	var collapsed: bool = state.get("destabilised", is_destabilised)
	if collapsed != is_destabilised:
		if collapsed:
			animation_adapter.play_destabilise()
		else:
			animation_adapter.restore_locomotion()
	is_destabilised = collapsed
	var next_partner_id = state.get("partner_id", paired_partner_id)
	if next_partner_id != paired_partner_id:
		paired_partner_id = next_partner_id
		_partner_body = null
	chain_sync = state.get("chain_sync", chain_sync)
	is_overdrive = state.get("overdrive", is_overdrive)
	var buffs_changed := false
	var shielded: bool = state.get("shield_active", shield_active)
	if shielded != shield_active:
		shield_active = shielded
		buffs_changed = true
	var next_power: float = 2.0 if state.get("grow_active", _power_buff > 1.0) else 1.0
	if next_power != _power_buff:
		_power_buff = next_power
		buffs_changed = true
	var next_speed: float = 1.8 if state.get("roll_active", _speed_buff > 1.0) else 1.0
	if next_speed != _speed_buff:
		_speed_buff = next_speed
		buffs_changed = true
	if buffs_changed:
		_sync_buff_visuals()


## Assigns this player's verb and the matching Character Identity name.
## Call through LobbyManager.select_verb() so uniqueness holds.
## NETWORK: replication boundary — server assigns, then broadcasts.
func set_character_identity(verb: Enums.VerbType) -> void:
	assigned_verb = verb
	character_name = Enums.verb_name(verb).capitalize()
	if is_node_ready():
		animation_adapter.apply_verb_treatment(verb)


## Enables canonical Overdrive without changing movement, Stability, cost,
## or Verb Effect strength. Self-Chains pass their own id; the Collapse
## passes null after dissolving all Pairs.
func enter_overdrive(partner_id = null) -> void:
	paired_partner_id = partner_id
	is_overdrive = true
	chain_sync = 1.0
	_partner_body = null


## Restores the normal cooldown at Round/Pair lifecycle boundaries.
func exit_overdrive(partner_id = -1) -> void:
	paired_partner_id = partner_id
	is_overdrive = false
	chain_sync = 1.0
	_partner_body = null


## Applies external Stability loss. Subject-on-Subject Impacts are ignored
## outside Competitive Stress Experiments. Expression spend uses a separate
## path and can never Destabilise a Subject.
func apply_impact(
	amount: float,
	source: Node = null,
	allow_material_shed: bool = true,
) -> void:
	if is_destabilised or shield_active:
		return
	if source != null and source.is_in_group("players") \
			and not RoundManager.is_pvp_enabled():
		return
	var previous_stability: float = stability
	_set_stability(maxf(stability - amount, 0.0))
	if allow_material_shed and stability < previous_stability:
		if animation_adapter.has_method(&"play_hit_flash"):
			animation_adapter.call(&"play_hit_flash")
		add_camera_trauma(IMPACT_TRAUMA)
	if allow_material_shed:
		_shed_material(material_shed_probability)
	if stability == 0.0:
		is_destabilised = true
		animation_adapter.play_destabilise()
		if allow_material_shed:
			_shed_material(destabilise_shed_probability)
		destabilised.emit(self, source)


## Protocol hazards use the external Stability Loss path without creating
## Impact-shed Material.
func apply_hazard_stability_loss(amount: float, source: Node = null) -> void:
	apply_impact(amount, source, false)


## Restabilises a Subject during normal Experiment Recall.
## NETWORK: replication boundary — server-side, at round transitions.
func restabilise() -> void:
	is_destabilised = false
	animation_adapter.restore_locomotion()
	_set_stability(BASELINE_STABILITY)
	_clear_buffs()
	_move_velocity = Vector3.ZERO
	_impulse_velocity = Vector3.ZERO
	_coyote_timer = 0.0
	_jump_buffer_timer = 0.0
	_camera_trauma = 0.0
	camera.h_offset = 0.0
	camera.v_offset = 0.0


## Applies the canonical non-Destabilising cost of losing a Partner.
## VerbChainManager calls this once while it removes the active Chain.
func apply_severance_loss() -> void:
	_set_stability(maxf(stability - maxf(severance_loss, 0.0), 1.0))


## Absorbs Material while this Subject is active and below baseline.
## Returns whether any Material was consumed.
func absorb_material(amount: float) -> bool:
	if is_destabilised or stability >= BASELINE_STABILITY or amount <= 0.0:
		return false
	var restored_amount: float = minf(amount, BASELINE_STABILITY - stability)
	_set_stability(stability + restored_amount)
	material_absorbed.emit(restored_amount)
	return true


## Applies the universal, always-on Restabilisation as a percentage of
## baseline per second. Destabilised Subjects recover only through Recall.
func _apply_stabilisation(delta: float) -> void:
	if is_destabilised or stability >= BASELINE_STABILITY:
		return
	var recovery: float = BASELINE_STABILITY * maxf(stabilisation_rate, 0.0) \
			* 0.01 * delta
	_set_stability(stability + recovery)


## --- Basic hit: the BIG FIST -------------------------------------------

## Comical punch: an oversized fist pops out of the blob, the Impact lands
## at full extension, then it snaps back in. One move drives everything —
## residuals take hits, Subjects take PVP-gated Stability loss, and the nearest
## environment apparatus within reach gets a Verb-scaled interaction.
## NETWORK: replication boundary — authority requests, server resolves
## the hit, hit_performed replicates the animation to remote peers.
func basic_hit() -> void:
	if _hit_timer > 0.0 or is_destabilised:
		return
	_hit_timer = HIT_COOLDOWN
	hit_performed.emit()
	animation_adapter.play_basic_hit()
	if NetworkSession.is_host():
		NetworkSession.broadcast_basic_hit(get_multiplayer_authority())


## Impact/interaction resolution, fired by the animation at full extension.
func _resolve_hit() -> void:
	if is_destabilised:
		return
	var facing: Vector3 = animation_adapter.get_facing_direction()
	var connected := false
	for body: Node3D in hit_box.get_overlapping_bodies():
		if body == self:
			continue
		var push: Vector3 = _push_direction(body, facing)
		if body.is_in_group("residuals"):
			if body.has_method(&"apply_knockback"):
				body.apply_knockback(push * HIT_KNOCKBACK * _power_buff
						+ Vector3.UP * HIT_KNOCKBACK_LIFT)
			body.take_hit(HIT_IMPACT_STRENGTH * _power_buff, get_multiplayer_authority())
			connected = true
		elif body.is_in_group("players"):
			if RoundManager.is_pvp_enabled():
				body.apply_knockback(push * PVP_HIT_KNOCKBACK * _power_buff
						+ Vector3.UP * PVP_HIT_KNOCKBACK_LIFT)
				connected = true
			body.apply_impact(HIT_IMPACT_STRENGTH * _power_buff, self)
		elif body.has_method("take_hit"):
			body.take_hit(HIT_IMPACT_STRENGTH * _power_buff, self)
			connected = true
	var unit: Node3D = _nearest_apparatus()
	if unit != null:
		unit.call("interact", assigned_verb, facing)
		connected = true
	if connected:
		add_camera_trauma(BASIC_HIT_TRAUMA)


## Horizontal direction from this Subject to `body`, or `fallback` when they
## overlap.
func _push_direction(body: Node3D, fallback: Vector3) -> Vector3:
	var away := body.global_position - global_position
	away.y = 0.0
	if away.length_squared() < 0.0001:
		away = Vector3(fallback.x, 0.0, fallback.z)
	return away.normalized()


## --- Verb Expression ---------------------------------------------------

## Fires this Subject's Verb move (5s cooldown). Effects are deliberately
## mixed — some Impacts, some buffs, some reposition — and each has its own
## body motion and sprite animation.
## NETWORK: replication boundary — authority requests, server validates
## cooldown and resolves; verb_expressed replicates the animation.
func express_verb() -> void:
	if _verb_timer > 0.0 or is_destabilised:
		return
	if assigned_verb == Enums.VerbType.NONE:
		return
	_spend_expression_cost()
	_verb_timer = get_verb_cooldown()
	present_expression(assigned_verb, global_position)
	if NetworkSession.is_host():
		NetworkSession.broadcast_expression(get_multiplayer_authority(), assigned_verb, global_position)

	match assigned_verb:
		Enums.VerbType.BURN:
			# Damaging: flame nova around the blob.
			_area_hit(BURN_NOVA_IMPACT_STRENGTH)
		Enums.VerbType.SHIELD:
			# Brief immunity to external Stability loss.
			shield_active = true
			_buff_time_left = BUFF_DURATION
			_sync_buff_visuals()
		Enums.VerbType.GROW:
			# Not damaging: bulk up — punches hit twice as hard (apparatus
			# shoves already get GROW's top-tier static assist).
			_power_buff = 2.0
			_buff_time_left = BUFF_DURATION
			_sync_buff_visuals()
		Enums.VerbType.STRETCH:
			# Not damaging: elastic lunge along facing with a small hop. The
			# impulse decays on its own so steering cannot cancel it.
			var facing: Vector3 = animation_adapter.get_facing_direction()
			var lunge := Vector3(facing.x, 0.0, facing.z)
			if not lunge.is_zero_approx():
				_impulse_velocity += lunge.normalized() * STRETCH_LUNGE_SPEED
			velocity.y = maxf(velocity.y, STRETCH_HOP_VELOCITY)
		Enums.VerbType.ROLL:
			# Not damaging: momentum burst — sustained speed buff.
			_speed_buff = 1.8
			_buff_time_left = BUFF_DURATION
			_sync_buff_visuals()
		Enums.VerbType.JUMP:
			# Not damaging: super leap.
			velocity.y = JUMP_VELOCITY * 2.2
		Enums.VerbType.BOUNCE:
			# Not damaging: the next three landings re-launch the blob.
			_bounce_charges = 3
		Enums.VerbType.FREEZE:
			# Control: frost ring slows every residual in the radius.
			for residual: Node in get_tree().get_nodes_in_group("residuals"):
				if _in_verb_radius(residual):
					residual.apply_slow(FREEZE_SLOW_FACTOR, BUFF_DURATION)
		Enums.VerbType.REWIND:
			# Not damaging: snap back to where you were 4 seconds ago.
			_teleport_to_breadcrumb()


func present_expression(verb: Enums.VerbType, origin: Vector3) -> void:
	verb_expressed.emit(verb)
	animation_adapter.play_verb_expression(Enums.verb_name(verb))
	if animation_adapter.has_method(&"show_verb_world_effect"):
		animation_adapter.call(&"show_verb_world_effect", verb, origin,
				animation_adapter.get_facing_direction(), VERB_AREA_RADIUS)
	elif verb == Enums.VerbType.BURN:
		animation_adapter.show_burn_pulse(origin, VERB_AREA_RADIUS)
	match verb:
		Enums.VerbType.BURN:
			add_camera_trauma(BURN_TRAUMA)
		Enums.VerbType.STRETCH:
			add_camera_trauma(BURST_TRAUMA)
			_stretch_fov_time = STRETCH_FOV_TIME
		Enums.VerbType.JUMP:
			add_camera_trauma(BURST_TRAUMA)


## Impact every residual (and player, PVP-gated) inside the verb radius,
## shoving each one radially away.
func _area_hit(impact_strength: float) -> void:
	var facing: Vector3 = animation_adapter.get_facing_direction()
	for residual: Node in get_tree().get_nodes_in_group("residuals"):
		if _in_verb_radius(residual):
			if residual.has_method(&"apply_knockback"):
				residual.apply_knockback(_push_direction(residual, facing) * AREA_KNOCKBACK
						+ Vector3.UP * AREA_KNOCKBACK_LIFT)
			residual.take_hit(impact_strength, get_multiplayer_authority())
	for body: Node in SubjectRoster.bodies():
		if body != self and _in_verb_radius(body):
			if RoundManager.is_pvp_enabled():
				body.apply_knockback(_push_direction(body, facing) * AREA_KNOCKBACK
						+ Vector3.UP * AREA_KNOCKBACK_LIFT)
			body.apply_impact(impact_strength, self)
	for receiver: Node in get_tree().get_nodes_in_group("impact_receivers"):
		if receiver is Node3D and _in_verb_radius(receiver) \
				and receiver.has_method("take_hit"):
			receiver.take_hit(impact_strength, self)


func get_expression_cost() -> float:
	return maxf(float(expression_costs.get(assigned_verb, 0.0)), 0.0)


func _spend_expression_cost() -> void:
	_set_stability(maxf(stability - get_expression_cost(), 1.0))


func _set_stability(value: float) -> void:
	var previous_stability: float = stability
	stability = clampf(value, 0.0, BASELINE_STABILITY)
	# Continuous atmospheric exposure gives a periodic flinch. Discrete Impacts
	# read immediately, while the gait stays visible between smaller losses.
	if previous_stability - stability >= 1.0 or ceili(stability / 10.0) < ceili(previous_stability / 10.0):
		animation_adapter.play_stability_loss()
	var was_critical := is_critical_stability
	is_critical_stability = stability >= 1.0 and stability <= CRITICAL_STABILITY_MAX
	if is_critical_stability != was_critical:
		critical_stability_changed.emit(is_critical_stability)


func _shed_material(probability: float) -> void:
	if material_shed_amount <= 0.0 or randf() > clampf(probability, 0.0, 1.0):
		return
	var material_resource: MaterialResource = MATERIAL_SCENE.instantiate()
	material_resource.absorb_amount = material_shed_amount
	get_parent().add_child(material_resource)
	material_resource.global_position = global_position


func _in_verb_radius(body: Node3D) -> bool:
	return global_position.distance_to(body.global_position) <= VERB_AREA_RADIUS


func _tick_combat_timers(delta: float) -> void:
	_hit_timer = maxf(_hit_timer - delta, 0.0)
	_verb_timer = maxf(_verb_timer - delta, 0.0)
	if _buff_time_left > 0.0:
		_buff_time_left -= delta
		if _buff_time_left <= 0.0:
			_clear_buffs()


func _clear_buffs() -> void:
	_buff_time_left = 0.0
	shield_active = false
	_speed_buff = 1.0
	_power_buff = 1.0
	_bounce_charges = 0
	_sync_buff_visuals()


func _sync_buff_visuals() -> void:
	_present_buff_visual(&"set_shield_visual", shield_active)
	_present_buff_visual(&"set_grow_visual", _power_buff > 1.0)
	_present_buff_visual(&"set_speed_boost_visual", _speed_buff > 1.0)


func _present_buff_visual(method: StringName, active: bool) -> void:
	if animation_adapter != null and animation_adapter.has_method(method):
		animation_adapter.call(method, active)


## Remaining verb cooldown for the HUD (0 = ready).
func get_verb_cooldown_remaining() -> float:
	return _verb_timer


func get_verb_cooldown() -> float:
	return VERB_COOLDOWN * (
			OVERDRIVE_COOLDOWN_MULTIPLIER if is_overdrive else 1.0)


func _record_rewind_breadcrumb() -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	if _breadcrumb_count > 0:
		var newest: int = (_breadcrumb_head - 1 + BREADCRUMB_CAPACITY) % BREADCRUMB_CAPACITY
		if now - _breadcrumb_times[newest] < BREADCRUMB_INTERVAL:
			return
	_breadcrumb_times[_breadcrumb_head] = now
	_breadcrumb_positions[_breadcrumb_head] = global_position
	_breadcrumb_head = (_breadcrumb_head + 1) % BREADCRUMB_CAPACITY
	_breadcrumb_count = mini(_breadcrumb_count + 1, BREADCRUMB_CAPACITY)


## Returns to the latest breadcrumb at least REWIND_SECONDS old, or the
## oldest fresh one when the history is shorter.
func _teleport_to_breadcrumb() -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	var target_time: float = now - REWIND_SECONDS
	var destination: int = -1
	var oldest: int = _breadcrumb_head - _breadcrumb_count + BREADCRUMB_CAPACITY
	for step: int in _breadcrumb_count:
		var index: int = (oldest + step) % BREADCRUMB_CAPACITY
		var sample_time: float = _breadcrumb_times[index]
		if now - sample_time > REWIND_HISTORY_SECONDS:
			continue
		if destination != -1 and sample_time > target_time:
			break
		destination = index
	if destination == -1:
		return
	global_position = _breadcrumb_positions[destination]
	clear_motion()
	snap_camera_to_subject()


func _nearest_apparatus() -> Node3D:
	var best: Node3D = null
	var best_distance: float = INF
	for unit: Node in get_tree().get_nodes_in_group("environment_apparatus"):
		if not unit is Node3D or not unit.has_method("interact"):
			continue
		var apparatus := unit as Node3D
		var distance: float = global_position.distance_to(apparatus.global_position)
		if distance <= APPARATUS_REACH and distance < best_distance:
			best_distance = distance
			best = apparatus
	return best


## --- Tether ------------------------------------------------------------

## Loose Tether Check: while more than TETHER_RANGE meters from the paired
## partner, drain chain_sync and dampen movement speed. Within range,
## chain_sync slowly recovers. Returns the speed multiplier for this frame.
## Collapse participants and Self-Chained players never strain.
func _tether_check(delta: float) -> float:
	if paired_partner_id == null:
		return 1.0
	var partner: Node3D = _resolve_partner()
	if partner == null or partner == self:
		return 1.0

	var distance: float = global_position.distance_to(partner.global_position)
	if distance > TETHER_RANGE:
		chain_sync = maxf(chain_sync - CHAIN_SYNC_DRAIN_RATE * delta, 0.0)
		return TETHER_SPEED_PENALTY
	chain_sync = minf(chain_sync + CHAIN_SYNC_REGEN_RATE * delta, 1.0)
	return 1.0


func _resolve_partner() -> Node3D:
	if paired_partner_id == null or paired_partner_id == -1:
		return null
	if paired_partner_id == get_multiplayer_authority():
		return self  # Self-Chain
	if _partner_body == null or not is_instance_valid(_partner_body):
		_partner_body = SubjectRoster.body_of(paired_partner_id) as Node3D
	return _partner_body
