class_name LaboratoryCladding
extends RefCounted
## One instanced cladding run per wall permits culling from the Test Floor.

const BAY := preload("res://assets/exports/kit/wall_service_bay.glb")
const BAY_WIDTH_M := 4.0


static func fit_wall(wall: EnvironmentKitPiece) -> void:
	# Only the uninterrupted full-height bays take the service module. The
	# observation window retains its clear sill and the opening above it.
	if wall.dimensions.y < 8.0:
		return
	var across_x := wall.dimensions.x > wall.dimensions.z
	var width := wall.dimensions.x if across_x else wall.dimensions.z
	var inward := Vector3.BACK * -signf(wall.position.z) if across_x \
			else Vector3.RIGHT * -signf(wall.position.x)
	var run := MultiMeshInstance3D.new()
	run.name = "ServiceCladding"
	run.position = inward * 0.5
	run.rotation.y = atan2(inward.x, inward.z)
	run.multimesh = MultiMesh.new()
	run.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	run.multimesh.mesh = EnvironmentKitPiece.model_mesh(BAY)
	run.multimesh.instance_count = roundi(width / BAY_WIDTH_M)
	for index in run.multimesh.instance_count:
		var x := (index + 0.5) * BAY_WIDTH_M - width * 0.5
		run.multimesh.set_instance_transform(index, Transform3D(Basis.IDENTITY, Vector3.RIGHT * x))
	# The structural wall supplies the shadow silhouette behind these shallow panels.
	run.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	run.transform = wall.transform * run.transform
	wall.get_parent().add_child(run, true)
