"""Run inside Blender in background mode with KPB_Pocket_Block.blend open."""

from pathlib import Path

import bpy


root = bpy.data.objects["KPB_Pocket_Block"]
bpy.context.preferences.addons["io_scene_gltf2"].preferences.KHR_materials_variants_ui = True

bpy.ops.object.select_all(action="DESELECT")
root.select_set(True)
for obj in root.children_recursive:
    obj.select_set(True)
    if obj.type != "MESH" or not obj.modifiers:
        continue
    # Blender's Apply Modifiers export option drops the variant data on evaluated meshes.
    bpy.context.view_layer.objects.active = obj
    for modifier in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=modifier.name)

bpy.context.view_layer.objects.active = root
bpy.ops.export_scene.gltf(
    filepath=str(Path(bpy.data.filepath).with_suffix(".glb")),
    export_format="GLB",
    use_selection=True,
    export_extras=True,
    export_animations=False,
    export_apply=False,
)
