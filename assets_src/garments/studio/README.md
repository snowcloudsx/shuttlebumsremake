# Loam Studio

Extract the entire project. Import project.godot in Godot 4.8 and press F5. It opens on the isolated white tee. The rider and seven clothing GLBs are separate. No plugins are required.

## Fitting and painting

- Isolate item hides the rider and frames a single garment. Drag the rotation and tilt sliders or scroll to zoom. Show anchor weights switches between the dye and the anchor map.
- Edit anchors pauses wind and returns to the bind pose. Blue means loose, red means locked to skinning. Light dots identify vertices at or above 98% pin strength. Click the surface to pin vertices around the contact. Right click to release. Use a smaller radius around seams. The spherical brush affects nearby layers within its radius. Turn the item over to check the other side.
- Undo reverses the most recent brush or reset operation for that item. Save weights locally stores a JSON array per garment in Godot's user data folder. It reloads on startup. Restore original weights and save to clear a change. Save before quitting. Files use surface and vertex order. Clear saved weights when changing topology.
- Outfit displays the rider. Combine a top, bottom and shoes, then test the riding pose and airflow. The tall boots are fitted to Ride Pants. Trail Pants are loose over the ankle and work best with Flat Shoes.

## Integration

Fit.gd is a standalone editor example. In the simulator reuse attach() and restore() with the existing rider Skeleton3D, update the resource paths, and leave the pose and physics to your own controller. Do not copy the demo's per-frame bone reset into gameplay. Clothing meshes use the same 16 joints and inverse bind matrices as the original rider. Each standalone garment GLB has a rest skeleton and no character geometry.

Fabric.gdshader uses vertex color alpha for continuous pin weights. Set air_speed in m/s from relative airflow and flow_local to the local downwind direction. Wind is procedural deformation. There is no collision solver, so check intersections under extreme movement. Footwear is rigid with zero wind response, even if its map is changed. The anchor brush edits surface weights, not the skeleton. It saves local overrides without rewriting GLBs.

## Blender

Open the separate Blender file. Garments start hidden and share a single armature. Toggle each object's eye for editing. Hide Body to isolate clothing. Each garment has an Anchor vertex group. To change the source weights, paint that group, select the garment in Object Mode and run Copy_Anchors.py from Blender's Scripting workspace. Export the selected mesh and armature with skinning and vertex colors enabled. Preserve bone names. Put compatible GLBs under Garments and list their stems in ITEMS and their matching slot array in Fit.gd. There is no arbitrary mod importer in this build.
