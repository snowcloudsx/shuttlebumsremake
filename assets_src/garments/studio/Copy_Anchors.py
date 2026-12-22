"""In Blender, select one garment and run after painting its Anchor group."""
import bpy
obj = bpy.context.active_object
if obj is None or obj.type != 'MESH' or 'Anchor' not in obj.vertex_groups:
    raise ValueError("Select a garment with an Anchor vertex group.")
if obj.mode != 'OBJECT':
    bpy.ops.object.mode_set(mode='OBJECT')
mesh = obj.data
color = mesh.color_attributes[0] if mesh.color_attributes else mesh.color_attributes.new(name='Color',type='FLOAT_COLOR',domain='POINT')
group = obj.vertex_groups['Anchor']
for k, entry in enumerate(color.data):
    vertex = mesh.vertices[k if color.domain == 'POINT' else mesh.loops[k].vertex_index]
    pin = next((g.weight for g in vertex.groups if g.group == group.index), 0.0)
    entry.color = (1,1,1,pin)
mesh.update()
print('Updated vertex alpha on',obj.name)
