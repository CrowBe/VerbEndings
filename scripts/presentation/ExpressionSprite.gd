class_name ExpressionSprite
extends AnimatedSprite3D
## Camera-facing accent around a Subject. Each named animation is a row of cels.


func _ready() -> void:
	animation_finished.connect(hide)


func play_expression(verb: StringName) -> void:
	if sprite_frames.has_animation(verb):
		show()
		play(verb)
		set_frame_and_progress(0, 0.0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		# Godot 4.3 frees the raw sprite mesh ahead of its instance binding.
		# A queued redraw can still run after tree_exiting during a Trial restart.
		set_base(RID())
