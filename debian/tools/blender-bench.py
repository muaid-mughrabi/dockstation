"""Blender render benchmark for Dockstation: the same generated scene in EEVEE and Cycles.

Runs inside Debian, in Blender's background mode:
  turnip blender -b --factory-startup --python blender-bench.py -- eevee 64 1280 720 /tmp/out
  blender -b --factory-startup --python blender-bench.py -- cycles 64 1280 720 /tmp/out
  (EEVEE needs OpenGL even in background mode: DISPLAY must point at an X server)
  turnip blender -M --factory-startup --python blender-bench.py -- viewport 20 0 0 -
      opens Blender maximized, EEVEE live in the 3D view, orbits the view for 20 s and prints the
      frames per second; Blender stays open afterwards
  blender -b --factory-startup --python blender-bench.py -- cycles 64 1920 1080 /tmp/bench-cycles.blend
      saves the scene with those settings instead of rendering (to render it in another Blender)

The scene: 48 subdivided monkey heads in metal, glass and plastic on a glossy floor, an area
light, a sun and a sky colour. Prints one line "RESULT {...}" (JSON) with the times; renders
EEVEE twice and reports the second as "warm" (the first includes its shader compilation).
"Cycles" here is Cycles on the CPU: its GPU backends are CUDA/OptiX/HIP/oneAPI/Metal only.
"""
import json
import math
import sys
import time

import bpy
import gpu
from mathutils import Euler

engine, samples, width, height, out = sys.argv[sys.argv.index("--") + 1:][:5]
samples, width, height = int(samples), int(width), int(height)

scene = bpy.context.scene
for o in list(bpy.data.objects):   # the factory scene's cube, light and camera
    bpy.data.objects.remove(o)


def material(name, color, metallic=0.0, roughness=0.4, transmission=0.0):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1)
    p.inputs["Metallic"].default_value = metallic
    p.inputs["Roughness"].default_value = roughness
    p.inputs["Transmission Weight"].default_value = transmission
    return m


materials = [
    material("gold", (1.0, 0.71, 0.29), metallic=1.0, roughness=0.25),
    material("glass", (0.9, 0.95, 1.0), roughness=0.02, transmission=1.0),
    material("red", (0.8, 0.05, 0.04), roughness=0.5),
    material("steel", (0.6, 0.62, 0.65), metallic=1.0, roughness=0.12),
]

bpy.ops.mesh.primitive_monkey_add(location=(0, 0, 0))
base = bpy.context.object
mod = base.modifiers.new("subsurf", "SUBSURF")
mod.levels = mod.render_levels = 2
bpy.ops.object.shade_smooth()
for i in range(48):
    x, y = i % 8, i // 8
    o = base if i == 0 else base.copy()
    if i:
        o.data = base.data   # shared mesh, separate objects
        scene.collection.objects.link(o)
    o.location = ((x - 3.5) * 2.4, (y - 2.5) * 2.4, 1.0)
    o.rotation_euler = (0, 0, math.radians((i * 37) % 360))
    o.active_material = materials[i % len(materials)]
    o.material_slots[0].link = "OBJECT"
    o.material_slots[0].material = materials[i % len(materials)]

bpy.ops.mesh.primitive_plane_add(size=60, location=(0, 0, 0))
bpy.context.object.active_material = material("floor", (0.05, 0.06, 0.08), roughness=0.15)

bpy.ops.object.light_add(type="AREA", location=(0, -6, 12))
bpy.context.object.data.energy = 3000
bpy.context.object.data.size = 8
bpy.ops.object.light_add(type="SUN", location=(0, 0, 10), rotation=(math.radians(50), 0, math.radians(30)))
bpy.context.object.data.energy = 2.5
world = bpy.data.worlds.new("sky")
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.25, 0.35, 0.55, 1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.6
scene.world = world

bpy.ops.object.camera_add(location=(0, -25, 14), rotation=(math.radians(60), 0, 0))
scene.camera = bpy.context.object

r = scene.render
if engine == "viewport":
    r.engine = "BLENDER_EEVEE_NEXT"
    scene.eevee.use_raytracing = True
    state = {"frames": 0}

    def count():
        state["frames"] += 1

    def orbit():
        r3d, area = state["r3d"], state["area"]
        r3d.view_rotation.rotate(Euler((0, 0, math.radians(1.5))))
        area.tag_redraw()
        elapsed = time.perf_counter() - state["t0"]
        if elapsed < samples:   # "samples" is the duration in seconds here
            return 0.0
        bpy.types.SpaceView3D.draw_handler_remove(state["handler"], "WINDOW")
        print("RESULT " + json.dumps({
            "engine": "viewport-" + state["area"].spaces.active.shading.type.lower(), "seconds": round(elapsed, 1),
            "fps": round(state["frames"] / elapsed, 1),
            "size": f"{area.width}x{area.height}",
            "device": f"{gpu.platform.renderer_get()} / OpenGL {gpu.platform.version_get()}",
            "blender": bpy.app.version_string}), flush=True)
        return None

    def start():
        for area in bpy.context.window_manager.windows[0].screen.areas:
            if area.type == "VIEW_3D":
                space = area.spaces.active
                # last argument: "-" = Rendered (EEVEE), or "material" / "solid"
                space.shading.type = {"material": "MATERIAL", "solid": "SOLID"}.get(out, "RENDERED")
                space.overlay.show_overlays = False
                r3d = space.region_3d
                r3d.view_perspective = "PERSP"
                r3d.view_location = (0, 0, 1)
                r3d.view_distance = 30
                r3d.view_rotation = Euler((math.radians(60), 0, 0)).to_quaternion()
                state.update(area=area, r3d=r3d, t0=time.perf_counter(),
                             handler=bpy.types.SpaceView3D.draw_handler_add(count, (), "WINDOW", "POST_PIXEL"))
                bpy.app.timers.register(orbit)
                return None
        return 0.5

    bpy.app.timers.register(start, first_interval=3.0)   # after the window is up


def render_benchmark():
    r.resolution_x, r.resolution_y, r.resolution_percentage = width, height, 100
    r.image_settings.file_format = "PNG"
    if engine == "eevee":
        r.engine = "BLENDER_EEVEE_NEXT"
        scene.eevee.taa_render_samples = samples
        scene.eevee.use_raytracing = True
        scene.eevee.use_shadows = True
    else:
        r.engine = "CYCLES"
        scene.cycles.device = "CPU"
        scene.cycles.samples = samples
        scene.cycles.use_adaptive_sampling = False
        scene.cycles.use_denoising = False   # same work on every machine
        r.threads_mode = "AUTO"

    if out.endswith(".blend"):   # the same scene for another Blender (e.g. the Android app): F12 there
        r.filepath = "//render"
        bpy.ops.wm.save_as_mainfile(filepath=out)
        print("SAVED " + out)
        return

    times = []
    runs = ("cold", "warm") if engine == "eevee" else ("warm",)   # Cycles compiles nothing first
    for run in runs:
        r.filepath = f"{out}-{engine}-{run}.png"
        t = time.perf_counter()
        bpy.ops.render.render(write_still=True)
        times.append(round(time.perf_counter() - t, 2))

    try:   # available once a render created the GPU context (background mode has none before)
        device = f"{gpu.platform.renderer_get()} / OpenGL {gpu.platform.version_get()}"
    except Exception:
        device = "?"
    print("RESULT " + json.dumps({
        "engine": engine, "samples": samples, "size": f"{width}x{height}",
        "cold_s": times[0] if len(times) > 1 else None, "warm_s": times[-1],
        "device": device if engine == "eevee" else f"CPU, {r.threads} threads",
        "blender": bpy.app.version_string,
    }))


if engine != "viewport":
    render_benchmark()
