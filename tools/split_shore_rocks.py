import bpy, sys
from mathutils import Vector
from pathlib import Path
src, dest, offset = sys.argv[sys.argv.index("--")+1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
objects = [o for o in bpy.context.scene.objects if o.type=="MESH"]
if len(objects)==1:
    bpy.context.view_layer.objects.active=objects[0]
    objects[0].select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.separate(type="LOOSE")
    bpy.ops.object.mode_set(mode="OBJECT")
    objects=[o for o in bpy.context.scene.objects if o.type=="MESH"]
objects=sorted(objects,key=lambda o:len(o.data.polygons),reverse=True)[:6]
for i,o in enumerate(objects,1):
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active=o
    matrix=o.matrix_world.copy()
    o.parent=None
    o.matrix_world=matrix
    bpy.ops.object.transform_apply(location=False,rotation=True,scale=True)
    bpy.ops.object.origin_set(type="ORIGIN_GEOMETRY",center="BOUNDS")
    o.location=(0,0,0)
    width=max(o.dimensions.x,o.dimensions.y,.001)
    o.scale=(1.6/width,)*3
    bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    low=min(v.co.z for v in o.data.vertices)
    for v in o.data.vertices: v.co.z-=low+.15
    mod=o.modifiers.new("Game budget","DECIMATE")
    mod.ratio=min(1.,1200/max(1,len(o.data.polygons)))
    bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.ops.export_scene.gltf(filepath=str(Path(dest)/f"rock_{int(offset)+i:02d}.glb"),export_format="GLB",use_selection=True)
