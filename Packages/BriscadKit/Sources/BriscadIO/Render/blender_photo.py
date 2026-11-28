"""Photorealistic still from a Briscad glTF export, rendered with Cycles.

  briscadctl export house.briscad house.glb
  Blender --background --factory-startup --python Tools/render/blender_photo.py -- \
      house.glb out.png [samples] [eye x,y,z m] [target x,y,z m] [sun azimuth°,elevation°] [WxH] [vertical fov°]

Defaults: 128 samples, the upper living room seen from the south-west reading corner, a low
afternoon sun from the west-south-west. Coordinates in metres in the model's frame (x east,
y north, z up). Window glass becomes thin glass so sunlight passes; stair headroom markers
are hidden; lamp diffusers keep their glow.
"""
import bpy, sys, math, mathutils
argv = sys.argv[sys.argv.index("--") + 1:]
src, out = argv[0], argv[1]
samples = int(argv[2]) if len(argv) > 2 else 128
def vec(i, default):
    return mathutils.Vector([float(v) for v in argv[i].split(",")]) if len(argv) > i else mathutils.Vector(default)
eye_arg, target_arg = vec(3, (0.75, 0.85, 4.12)), vec(4, (5.2, 4.6, 4.12))
sun_arg = [float(v) for v in argv[5].split(",")] if len(argv) > 5 else [255.0, 18.0]
res_arg = [int(v) for v in argv[6].lower().split("x")] if len(argv) > 6 else [1600, 1000]
fov_arg = float(argv[7]) if len(argv) > 7 else None   # vertical field of view, degrees (the app's camera)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=src)
scene = bpy.context.scene
# Window glass as thin architectural glass: sunlight passes straight through (a refracting
# solid would block the sun's direct light in a path tracer), with a faint reflection.
for m in bpy.data.materials:
    if not m.use_nodes: continue
    b = m.node_tree.nodes.get("Principled BSDF")
    if b is None: continue
    name = m.name.lower()
    if "flammer" in name:
        # The stove's fire: a noise pattern through a fire ramp (deep red, orange, yellow),
        # glowing at a believable strength rather than a flat blown-out panel.
        nt2 = m.node_tree
        outn = next(n for n in nt2.nodes if n.type == "OUTPUT_MATERIAL")
        tc = nt2.nodes.new("ShaderNodeTexCoord")
        noise = nt2.nodes.new("ShaderNodeTexNoise"); noise.inputs["Scale"].default_value = 40.0
        noise.inputs["Detail"].default_value = 8.0; noise.inputs["Distortion"].default_value = 1.5
        ramp = nt2.nodes.new("ShaderNodeValToRGB")
        el = ramp.color_ramp.elements
        el[0].position = 0.35; el[0].color = (0.05, 0.005, 0.0, 1)
        el[1].position = 0.75; el[1].color = (1.0, 0.75, 0.25, 1)
        mid = ramp.color_ramp.elements.new(0.55); mid.color = (0.9, 0.22, 0.02, 1)
        em = nt2.nodes.new("ShaderNodeEmission"); em.inputs["Strength"].default_value = 6.0
        nt2.links.new(tc.outputs["Object"], noise.inputs["Vector"])
        nt2.links.new(noise.outputs["Fac"], ramp.inputs["Fac"])
        nt2.links.new(ramp.outputs["Color"], em.inputs["Color"])
        nt2.links.new(em.outputs[0], outn.inputs["Surface"])
        continue
    if "lysende" in name or b.inputs["Emission Strength"].default_value > 0:
        continue   # lamp diffusers keep their glow
    if "frihøyde" in name or "clearance" in name:
        # Stair headroom marking: a design aid, invisible in a photograph.
        nt2 = m.node_tree
        outn = next(n for n in nt2.nodes if n.type == "OUTPUT_MATERIAL")
        tr = nt2.nodes.new("ShaderNodeBsdfTransparent")
        nt2.links.new(tr.outputs[0], outn.inputs["Surface"])
        continue
    if b.inputs["Alpha"].default_value < 0.99:   # see-through only (oven fronts are opaque black glass)
        nt2 = m.node_tree
        outn = next(n for n in nt2.nodes if n.type == "OUTPUT_MATERIAL")
        # Stove glass is smoked; window and railing glass clear (low-iron).
        tint = (0.30, 0.25, 0.22, 1) if "ildfast" in name else (0.92, 0.96, 0.95, 1)
        tr = nt2.nodes.new("ShaderNodeBsdfTransparent"); tr.inputs["Color"].default_value = tint
        gl = nt2.nodes.new("ShaderNodeBsdfGlossy"); gl.inputs["Roughness"].default_value = 0.0
        fr = nt2.nodes.new("ShaderNodeFresnel"); fr.inputs["IOR"].default_value = 1.5
        # Reflection kept to a quarter of Fresnel: overlapping panes seen at grazing angles
        # otherwise mirror each other until the bounce limit and render black.
        weak = nt2.nodes.new("ShaderNodeMath"); weak.operation = "MULTIPLY"; weak.inputs[1].default_value = 0.25
        nt2.links.new(fr.outputs["Fac"], weak.inputs[0])
        mix = nt2.nodes.new("ShaderNodeMixShader")
        nt2.links.new(weak.outputs[0], mix.inputs["Fac"])
        nt2.links.new(tr.outputs[0], mix.inputs[1]); nt2.links.new(gl.outputs[0], mix.inputs[2])
        nt2.links.new(mix.outputs[0], outn.inputs["Surface"])
# Interior fittings: keep their light but softer (daytime).
for o in bpy.data.objects:
    if o.type == "LIGHT":
        o.data.energy *= 0.5
        if o.data.type in {"POINT", "SPOT"}: o.data.shadow_soft_size = 0.05
# Sky and sun: afternoon in the south-west, about 25° up.
world = bpy.data.worlds.new("sky"); world.use_nodes = True
nt = world.node_tree
sky = nt.nodes.new("ShaderNodeTexSky"); sky.sky_type = "NISHITA"; sky.sun_disc = False
sky.sun_elevation = math.radians(sun_arg[1]); sky.sun_rotation = math.radians(sun_arg[0] + 90)
sky.altitude = 50; sky.air_density = 1.0; sky.dust_density = 1.5
bg = nt.nodes["Background"]; bg.inputs["Strength"].default_value = 0.5
nt.links.new(sky.outputs["Color"], bg.inputs["Color"])
scene.world = world
az, el = math.radians(sun_arg[0]), math.radians(sun_arg[1])
to_sun = mathutils.Vector((math.sin(az) * math.cos(el), math.cos(az) * math.cos(el), math.sin(el)))
sun = bpy.data.objects.new("sun", bpy.data.lights.new("sun", "SUN"))
sun.data.energy = 5.0; sun.data.angle = math.radians(0.6); sun.data.color = (1.0, 0.93, 0.82)
sun.rotation_euler = (-to_sun).to_track_quat("-Z", "Y").to_euler()
scene.collection.objects.link(sun)
# Camera at eye height in the south-west reading corner, looking across the table to the
# kitchen and the stove; level so verticals stay vertical (shifted up instead of tilted).
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); scene.collection.objects.link(cam)
eye, target = eye_arg, target_arg
cam.rotation_euler = (target - eye).to_track_quat("-Z", "Y").to_euler()
cam.location = eye
if fov_arg:
    cam.data.sensor_fit = "VERTICAL"; cam.data.angle_y = math.radians(fov_arg)
else:
    cam.data.lens = 16; cam.data.sensor_width = 36; cam.data.shift_y = -0.06
scene.camera = cam
# Cycles on the GPU (Metal), denoised.
scene.render.engine = "CYCLES"
prefs = bpy.context.preferences.addons["cycles"].preferences
prefs.compute_device_type = "METAL"; prefs.get_devices()
for d in prefs.devices: d.use = True
scene.cycles.device = "GPU"
scene.cycles.samples = samples; scene.cycles.use_adaptive_sampling = True
scene.cycles.use_denoising = True; scene.cycles.denoiser = "OPENIMAGEDENOISE"
scene.cycles.max_bounces = 10; scene.cycles.diffuse_bounces = 6; scene.cycles.glossy_bounces = 8; scene.cycles.transmission_bounces = 8
scene.cycles.transparent_max_bounces = 32
scene.cycles.light_sampling_threshold = 0.01
scene.view_settings.view_transform = "AgX"; scene.view_settings.look = "AgX - Medium High Contrast"
scene.view_settings.exposure = 1.1
scene.render.resolution_x, scene.render.resolution_y = res_arg[0], res_arg[1]
scene.render.resolution_percentage = 100
scene.render.filepath = out
bpy.ops.render.render(write_still=True)
print("RENDERED", out)
