# Shared Subject

## Anatomy and colour

A Subject originates as a Semantic Adaptation Droplet. The SHIELD, GROW and BOUNCE turnarounds establish the broad, low body, curled peak, two glossy oval eyes, short mitten arms and wide jelly feet. The neutral turnaround establishes the cream substrate before Verb Selection. The group dispensing reference establishes the scale of a Subject among its peers.

The substrate takes the selected Verb’s colour. The mouthless face, warm ivory laboratory coat, turned lapels, pocket welts and back collar stay consistent across the roster. Soft highlights on an opaque core suggest the depth of jelly under Laboratory lighting.

## Model and animation

The editable Blender model is `assets/source/subjects/shared_subject/droplet.blend`. Its metre-scale runtime export is `assets/exports/subjects/shared_subject/droplet.glb`. The Subject stands about 1.2 m tall and faces positive Z in Godot. The Player scene owns the capsule, hit area and camera.

The shoulders, eyes and feet have independent pivots. The walk alternates foot lifts and arm swings, the airborne pose spreads the arms, and the landing briefly compresses the body at floor level. Critical Stability widens the base. Destabilisation flattens the body until Restabilisation. Recall stretches the peak upwards.

Each accepted Expression pairs a body performance with a camera-facing flipbook in the Verb palette. The atlas keeps the action around the silhouette so nearby Subjects remain visible. The [animation contract](../../../VISUAL_ASSET_PIPELINE.md) lists the gameplay triggers and resource layout.
