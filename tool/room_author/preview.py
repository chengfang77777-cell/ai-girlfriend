import bpy, sys, os; H = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, H)
A = sys.argv[sys.argv.index('--') + 1:]   # 输出前缀 模式,.. 机位 宽 高 采样
bpy.ops.wm.read_homefile(use_empty=True)
import importlib, kit; from kit import *
suwan = room = importlib.import_module(os.environ.get('ROOM', 'suwan'))      # 看哪间房，和 bake.py 一样
sc = bpy.context.scene; sc.render.engine = 'CYCLES'; print('GPU', enable_gpu())
P = suwan.build(suwan.ART('sky_day')); SPOT = {'cup': (-.15, -.474), 'pen': (.09, -.418)}; SPOT.update(getattr(room, 'SPOT', {}))
for g, obs in GROUPS.items():          # 会拿起来的东西摆到桌上看看
    if g.startswith('prop:'):
        for o in obs: n = g[5:].replace('_glass', ''); p = SPOT.get(n, (0, -.5)); o.matrix_world = M.Translation((p[0], p[1], p[2] if len(p) > 2 else room.DESK)) @ o.matrix_world
print('OBJ0'); print('OBJ', {k: (len(v), sum(len(o.data.polygons) for o in v)) for k, v in GROUPS.items()})
pf = A[6] if len(A) > 6 else ''
if pf and os.path.exists(pf):
    with bpy.data.libraries.load(pf) as (a, b): b.objects = a.objects
    for o in b.objects: sc.collection.objects.link(o)
# 薄纱半透明
m = kit._mats.get('sheer') or mat('sheer', 'ffffff'); t = m.node_tree; out = next(n for n in t.nodes if n.type == 'OUTPUT_MATERIAL'); mx = t.nodes.new('ShaderNodeMixShader'); tr = t.nodes.new('ShaderNodeBsdfTransparent'); mx.inputs[0].default_value = .32; t.links.new(tr.outputs[0], mx.inputs[1]); t.links.new(bsdf(m).outputs[0], mx.inputs[2]); t.links.new(mx.outputs[0], out.inputs[0])
sc.cycles.samples = int(A[5]); sc.cycles.use_denoising = True; sc.view_settings.view_transform = 'AgX' if False else 'Standard'; sc.render.resolution_x = int(A[3]); sc.render.resolution_y = int(A[4])
cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); sc.collection.objects.link(cam); sc.camera = cam; cam.data.sensor_fit = 'VERTICAL'; cam.data.angle = math.radians(30)
V_ = {'h': ((-.08, -1.98, 1.17), (.03, 0, .995)), 'f': ((-.25, -3.25, 1.34), (.04, .1, .98)), 'main': ((-.10, -2.55, 1.20), (0, 0, .98)), 'wide': ((-.3, -3.9, 1.35), (0, 0, 1.0)), 'cat': ((.20, -1.45, 1.02), (.44, -.42, .775)), 'cat2': ((1.35, -.85, .98), (.45, -.40, .765)), 'cat3': ((.36, -.98, .84), (.38, -.50, .79)), 'cat4': ((.45, -.45, 1.7), (.45, -.40, .76)), 'left': ((1.3, -2.1, 1.35), (-.3, .2, 1.0)), 'right': ((-1.4, -2.0, 1.3), (.35, .3, 1.05)), 'desk': ((0, -1.6, 1.6), (0, -.45, .72))}
V_.update(getattr(room, 'CAMS', {}))
for mode in A[1].split(','):
    suwan.lights(mode, P)
    for v in A[2].split(','):
        p, q = V_[v]; cam.location = p; cam.rotation_euler = (V(q) - V(p)).to_track_quat('-Z', 'Y').to_euler(); sc.render.filepath = f'{A[0]}_{mode}_{v}.png'; bpy.ops.render.render(write_still=True)
