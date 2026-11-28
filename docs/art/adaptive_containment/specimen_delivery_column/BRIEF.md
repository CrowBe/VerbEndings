# Specimen delivery column

## Player view

The column is the central landmark in Adaptive Containment. From a Drop socket, its crown and vertical ribs identify the apparatus and its orientation. From Subject height, the delivery side reads through the mouth silhouette and surrounding structure. The visible floor approach and the mouth take priority over small panel details. The turnaround supplies the shape language, including a reinforced crown, recessed chamber and guarded base. [Column reference sheet](references/specimen_delivery_column_wave4_sheet.png)

## Runtime fit

The apparatus occupies an 8 × 14 × 8 m envelope at the Laboratory origin. The separate specimen chute is centred at local Z = −5.5 m and rotated by half a turn. Align the service face to that chute. Use a floor-contact origin and preserve the existing opening, concealed staging point, threshold, Drop sockets and collision. The Godot scene owns creature passage and timing. The sheet includes several chamber states. A visible specimen or illuminated release cue requires a corresponding gameplay state. [Compound geometry](../../../../scripts/environment/Compound.gd)

## First proxy and acceptance

The editable metre-scale model has a segmented ceramic crown, an opaque blue-green pressure chamber, eight external ribs and a hatch on the chute side. The runtime GLB combines the parts into one mesh with five material slots. The Godot scene owns the cylindrical collision shape. [Blender source](../../../../assets/source/adaptive_containment/specimen_delivery_column/specimen_delivery_column.blend) · [Runtime scene](../../../../scenes/environment/SpecimenColumn.tscn)

Compare the greybox and proxy from the same Drop socket and the first controllable floor position. Use the same seed, viewport, camera and input sequence. At entry, a tester should be able to point to a reachable landing area. On the floor, a tester should recognise the delivery side before the first creature emerges. Check the Subject silhouette across the bright floor and the shaded base. Record triangles, material slots, draw calls and frame-time distribution for both versions on the same renderer. Keep the editable model, runtime GLB and Godot-owned collision separate. [Asset workflow](../../../VISUAL_ASSET_PIPELINE.md)
