"""Blender background builder. Coordinates use Blender's Z-up convention."""
import argparse
import sys
import bpy

parser = argparse.ArgumentParser()
parser.add_argument("out")
parser.add_argument("--width", type=float, default=1.8)
parser.add_argument("--depth", type=float, default=.56)
parser.add_argument("--height", type=float, default=.9)
args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
bpy.ops.wm.read_factory_settings(use_empty=True)


def material(name, rgb, rough):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Roughness"].default_value = rough
    return mat


oak = material("Oiled oak", (.48, .185, .052), .56)
iron = material("Charcoal steel", (.036, .047, .05), .35)


def slat(name, loc, size, mat):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bevel = obj.modifiers.new("Round edges", "BEVEL")
    bevel.width = .009
    bevel.segments = 3
    obj.data.materials.append(mat)


w, d, h = args.width, args.depth, args.height
if not (1 <= w <= 3 and .4 <= d <= .9 and .75 <= h <= 1.2):
    raise ValueError("Bench dimensions outside range")
for side in (-1, 1):
    x = side * (w / 2 - .18)
    for end in (-1, 1):
        length = h - .02 if end > 0 else .4
        slat("Foot", (x, end * (d / 2 - .04), length / 2), (.065, .07, length), iron)
    slat("Rail", (x, 0, .368), (.07, d, .064), iron)
for i in range(5):
    step = (d - .08) / 5
    slat("Seat", (0, -d / 2 + step * (i + .5), .425), (w, step - .009, .05), oak)
for i in range(3):
    step = (h - .54) / 3
    slat("Back", (0, d / 2 - .097, h - step * (i + .5) + .006),
         (w, .044, step - .012), oak)
bpy.ops.export_scene.gltf(filepath=args.out, export_format="GLB", export_apply=True, export_yup=True)
