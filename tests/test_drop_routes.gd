extends Node
## Drives the camera-relative movement controller from each authored Drop socket.
## Each attempt gets a fresh Release velocity and a restabilised Subject.

const SEEDS := [20260812, 20260813, 20260814, 24680, 91427]

func _ready() -> void:
	var game := preload("res://scenes/core/Game.tscn").instantiate()
	add_child(game)
	game.open_local_lobby()
	var subject := game.local_player as CharacterBody3D
	var failures := 0
	var attempts := 0
	for round_type in ["PVE", "PVP", "ENVIRONMENT"]:
		# Applied Attrition scatters its physics apparatus independently per seed.
		for trial_seed: int in SEEDS if round_type == "ENVIRONMENT" else [SEEDS[0]]:
			seed(trial_seed)
			game.load_round(round_type)
			var compound := game.compound as Compound
			var lab := compound.get_laboratory(compound.active_laboratory_id)
			var pads := lab.get_node("LandingAreas")
			for index in Compound.SUBJECT_CAPACITY:
				var socket := compound.get_drop_socket_transform(compound.active_laboratory_id, index)
				subject.restabilise()
				game.laboratory_transit._place_subject(subject, socket)
				subject.frame_drop(pads)
				subject.velocity = Vector3.DOWN * LaboratoryTransit.DROP_INITIAL_SPEED
				attempts += 1
				if not await _steer_to_pad(subject, pads):
					failures += 1
					push_error("%s seed %d socket %d missed the pad" % [lab.name, trial_seed, index])
	print("Drop routes: %d of %d landed on a pad" % [attempts - failures, attempts])
	get_tree().quit(0 if failures == 0 else 1)


func _steer_to_pad(subject: CharacterBody3D, pads: Node) -> bool:
	var closest := pads.get_child(0) as Node3D
	for pad: Node3D in pads.get_children():
		if subject.global_position.distance_squared_to(pad.global_position) \
				< subject.global_position.distance_squared_to(closest.global_position):
			closest = pad
	Input.action_press("move_forward")
	for frame in 160:
		await get_tree().physics_frame
		var offset := closest.to_local(subject.global_position)
		var horizontal := maxf(absf(offset.x), absf(offset.z))
		if horizontal < 3.2:
			Input.action_release("move_forward")
		if frame > 2 and subject.is_on_floor():
			Input.action_release("move_forward")
			return horizontal <= 4.0 and absf(offset.y) < 0.4
	Input.action_release("move_forward")
	return false
