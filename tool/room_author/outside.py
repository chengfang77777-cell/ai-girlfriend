"""窗外的实景：七间房各搭一处真的景（树叶、楼、灯都是模型），按时段打光渲染。天空、云、雾气、光晕由 outside_post.py 合上去。
blender -b --python outside.py -- <房间id> <输出目录> [时段,..] [缩放] [采样]

每张图正好盖住房间窗外那块平面：相机就放在房间默认机位的位置上，用移轴对准那块平面，所以透视和屋里是接得上的。
摆东西用 at(u, 距离)：u 是它在图里的横向位置（0~1），不用自己换算。输出 <房间>_<时段>.npz：线性颜色、遮罩、距离。"""
import bpy, math, random, sys, os
import numpy as np
from mathutils import Vector as V, noise
A = sys.argv[sys.argv.index('--') + 1:]; ROOM, OUT = A[0], A[1]; MODES = A[2].split(',') if len(A) > 2 and A[2] else ['day', 'dusk', 'night', 'late']; SCALE = float(A[3]) if len(A) > 3 else 1.; SPP = int(A[4]) if len(A) > 4 else 96
# 平面中心 x、离窗墙多远 y、宽、高、中心 z（和 <房间>.py 里 sky(...) 一样）；相机 (x, 前后, 高)；景里眼睛离地多高
PLANES = dict(suwan=(-1.78, 5.2, 7.4, 4.6, 2.05), xiaoman=(1.55, 5.2, 7.4, 4.6, 1.95), xianing=(1.35, 5.2, 8.2, 5.1, 1.75), zhiyi=(.85, 6.4, 10.4, 6.46, 1.55), wennian=(-.86, 5.2, 7.4, 4.6, 1.95), ram=(-1.35, 6.0, 8.4, 5.22, 1.62), rem=(-1.35, 5.8, 8.2, 5.10, 2.02))
EYE = dict(suwan=9., xiaoman=12., xianing=6.5, zhiyi=95., wennian=5., ram=5.5, rem=3.6)[ROOM]
LIFT = dict(suwan=.3, xiaoman=.4, wennian=.35, rem=.2).get(ROOM, 0.)          # 地平线往上抬一点（米）：窗台挡掉了下半截，不抬就只剩天和楼顶
PX, PY, PW, PH, PZ = PLANES[ROOM]; CX, CY, CZ = -.08, 1.98, (1.53 if ROOM == 'rem' else 1.17) + LIFT; DIST = PY + CY
W, H = round(1776 * SCALE), round(1104 * SCALE); R = random.Random(11); RS = np.random.RandomState(11)
def at(u, d): return ((PX + (u - .5) * PW) - CX) / DIST * d
def high(v, d): return EYE + ((PZ + (v - .5) * PH) - CZ) / DIST * d
def hexc(h): return tuple(((int(h[i:i + 2], 16) / 255) ** 2.2) for i in (0, 2, 4))

# ---------------- 材质 ----------------
bpy.ops.wm.read_homefile(use_empty=True); sc = bpy.context.scene; MATS = {}
def nodes(name):
    m = bpy.data.materials.new(name); m.use_nodes = True; n = m.node_tree.nodes; n.clear(); o, b = n.new('ShaderNodeOutputMaterial'), n.new('ShaderNodeBsdfPrincipled'); o.name = 'Material Output'; m.node_tree.links.new(b.outputs[0], o.inputs[0]); return m, n, m.node_tree.links, b
def put(b, **k):
    for a, v in k.items(): b.inputs[a.replace('_', ' ')].default_value = (*v, 1) if isinstance(v, tuple) and len(v) == 3 else v
def mat(key, col, rough=.85, vary=.18, scale=.6, col2=None, spec=.25):
    '普通表面：颜色带一点大块的深浅，不死平'
    if key in MATS: return MATS[key]
    m, n, l, b = nodes(key); c = hexc(col); d = hexc(col2) if col2 else tuple(x * (1 - vary) for x in c); g = n.new('ShaderNodeNewGeometry'); t = n.new('ShaderNodeTexNoise'); t.inputs['Scale'].default_value = scale; t.inputs['Detail'].default_value = 6; r = n.new('ShaderNodeValToRGB'); r.color_ramp.elements[0].position, r.color_ramp.elements[1].position = .36, .64; r.color_ramp.elements[0].color, r.color_ramp.elements[1].color = (*d, 1), (*c, 1)
    l.new(g.outputs['Position'], t.inputs['Vector']); l.new(t.outputs['Fac'], r.inputs['Fac']); l.new(r.outputs['Color'], b.inputs['Base Color']); put(b, Roughness=rough, Specular_IOR_Level=spec); MATS[key] = m; return m
def leafmat(key, dark, mid, light, glow=.45):
    '树叶：每片颜色不一样，背光时透亮'
    if key in MATS: return MATS[key]
    m, n, l, b = nodes(key); g = n.new('ShaderNodeNewGeometry'); o = n.new('ShaderNodeObjectInfo'); r = n.new('ShaderNodeValToRGB'); e = r.color_ramp.elements; e[0].color, e[1].color = (*hexc(dark), 1), (*hexc(light), 1); k = e.new(.55); k.color = (*hexc(mid), 1)
    a = n.new('ShaderNodeMath'); a.operation = 'MULTIPLY_ADD'; l.new(g.outputs['Random Per Island'], a.inputs[0]); a.inputs[1].default_value = .72; q = n.new('ShaderNodeMath'); q.operation = 'MULTIPLY'; l.new(o.outputs['Random'], q.inputs[0]); q.inputs[1].default_value = .28; l.new(q.outputs[0], a.inputs[2]); l.new(a.outputs[0], r.inputs['Fac'])
    t = n.new('ShaderNodeBsdfTranslucent'); x = n.new('ShaderNodeMixShader'); x.inputs[0].default_value = glow; l.new(r.outputs['Color'], b.inputs['Base Color']); l.new(r.outputs['Color'], t.inputs['Color']); l.new(b.outputs[0], x.inputs[1]); l.new(t.outputs[0], x.inputs[2]); l.new(x.outputs[0], n['Material Output'].inputs['Surface']); put(b, Roughness=.7, Specular_IOR_Level=.2); MATS[key] = m; return m
LIGHTS = []          # (材质的发光输入, {时段: 亮度})
def lamp(key, col, **power):
    '会亮的东西：每个时段亮多少'
    if key in MATS: return MATS[key]
    m, n, l, b = nodes(key); put(b, Base_Color=hexc(col), Emission_Color=hexc(col), Roughness=.5); LIGHTS.append((b.inputs['Emission Strength'], power)); MATS[key] = m; return m
def glass(key, col='5d7688', **power):
    '窗玻璃：白天映着天，晚上亮着的从里面透出灯光（上亮下暗，像有天花板灯）'
    if key in MATS: return MATS[key]
    m, n, l, b = nodes(key); put(b, Base_Color=hexc(col), Roughness=.08, Specular_IOR_Level=.9, Emission_Color=hexc(R.choice(('ffc477', 'ffd79a', 'ffe6bd', 'ffb964')))); LIGHTS.append((b.inputs['Emission Strength'], power)); MATS[key] = m; return m
def panes(prefix='win', k=7):
    '一栋楼的窗户分几组，到了晚上有的亮有的黑；夜深了只剩零星几扇'
    return [glass(f'{prefix}{i}', day=0., dusk=(0, .8, 0, .6, 0, 0, .95)[i % 7], night=(.50, .36, 0, .44, .02, .28, .58)[i % 7], late=(0, 0, 0, .34, 0, 0, .0)[i % 7]) for i in range(k)]

# ---------------- 网格 ----------------
class Mesh:
    '往里添方块、面片，最后按材质出一个物体'
    def __init__(s, name): s.name, s.v, s.f, s.m, s.mats = name, [], [], [], []
    def slot(s, m):
        if m not in s.mats: s.mats.append(m)
        return s.mats.index(m)
    def box(s, m, x, y, z, sx, sy, sz):
        '(x, y, z) 是底面中心'
        o = len(s.v); s.v += [(x + a * sx / 2, y + b * sy / 2, z + c * sz) for a, b, c in ((-1, -1, 0), (1, -1, 0), (1, 1, 0), (-1, 1, 0), (-1, -1, 1), (1, -1, 1), (1, 1, 1), (-1, 1, 1))]; s.f += [tuple(o + i for i in q) for q in ((0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7), (4, 5, 6, 7), (3, 2, 1, 0))]; s.m += [s.slot(m)] * 6
    def poly(s, m, *p): o = len(s.v); s.v += [tuple(q) for q in p]; s.f.append(tuple(range(o, o + len(p)))); s.m.append(s.slot(m))
    def prism(s, m, x, y, z, w, d, h, over=.5, gable=None):
        '人字屋顶，屋脊顺着 x'
        a, b = w / 2 + over, d / 2 + over; L = [(x - a, y - b, z), (x + a, y - b, z), (x + a, y + b, z), (x - a, y + b, z), (x - a + over, y, z + h), (x + a - over, y, z + h)]; s.poly(m, L[0], L[1], L[5], L[4]); s.poly(m, L[2], L[3], L[4], L[5]); s.poly(gable or m, L[1], L[2], L[5]); s.poly(gable or m, L[3], L[0], L[4])
    def make(s, loc=(0, 0, 0), rz=0., smooth=False):
        me = bpy.data.meshes.new(s.name); me.from_pydata(s.v, [], s.f); [me.materials.append(m) for m in s.mats]; me.polygons.foreach_set('material_index', s.m); me.update()
        if smooth: me.shade_smooth()
        o = bpy.data.objects.new(s.name, me); sc.collection.objects.link(o); o.location = loc; o.rotation_euler.z = rz; return o
def raw(name, v, f, m, loc=(0, 0, 0), link=True, smooth=False):
    me = bpy.data.meshes.new(name); me.from_pydata(v, [], f); me.materials.append(m); me.update()
    if smooth: me.shade_smooth()
    o = bpy.data.objects.new(name, me); o.location = loc
    if link: sc.collection.objects.link(o)
    return o
def cards(p, n, size, long=1.5):
    '一堆叶片：p 位置，n 大致朝向，每片一个小菱形'
    k = len(p); n = n + RS.normal(size=(k, 3)) * .55; n /= np.linalg.norm(n, axis=1, keepdims=True); a = np.cross(n, RS.normal(size=(k, 3))); a /= np.linalg.norm(a, axis=1, keepdims=True); b = np.cross(n, a); s = size * RS.uniform(.65, 1.25, (k, 1)); v = np.stack([p - a * s * long / 2, p - b * s / 2, p + a * s * long / 2, p + b * s / 2], 1).reshape(-1, 3); return v, np.arange(k * 4).reshape(-1, 4)
def stick(s, m, a, b, ra, rb, n=7):
    a, b = V(a), V(b); d = (b - a).normalized(); x = d.orthogonal().normalized(); y = d.cross(x); o = len(s.v)
    for p, r in ((a, ra), (b, rb)): s.v += [tuple(p + (x * math.cos(i * 2 * math.pi / n) + y * math.sin(i * 2 * math.pi / n)) * r) for i in range(n)]
    s.f += [(o + i, o + (i + 1) % n, o + n + (i + 1) % n, o + n + i) for i in range(n)]; s.m += [s.slot(m)] * n
KINDS = {}
def grow(kind):
    '树的几个样子，种的时候复制。都按 1 米高做，再放大'
    if kind in KINDS: return KINDS[kind]
    bark = mat('bark' + ('_b' if kind == 'birch' else ''), 'cfc8ba' if kind == 'birch' else '6b5442', vary=.4, scale=3.); leaf = {'green': lambda: leafmat('leaf', '46743a', '6ea650', 'b2d878', .5), 'fresh': lambda: leafmat('leaf2', '5c8a3e', '8cbc54', 'd2e886', .5), 'ginkgo': lambda: leafmat('leafg', 'c08a1c', 'e9b62c', 'ffe06a', .5), 'pine': lambda: leafmat('leafp', '2c5240', '46785a', '78a878', .25), 'bush': lambda: leafmat('leafb', '41703a', '64994c', '9cc868', .35), 'rose': lambda: leafmat('leafr', 'd05a72', 'f08ca0', 'ffd0d6', .45)}[kind](); out = []
    for i in range(5 if kind != 'rose' else 3):
        t = Mesh(f'trunk_{kind}{i}'); g = np.random.RandomState(40 + i)
        if kind == 'pine':
            k = 7000; h = g.rand(k) ** .8 * .90 + .08; tier = (h * 11 + i * .3) % 1; rad = (1 - h) * (.17 + .07 * (1 - tier)) * (.80 + .2 * g.rand(k)); a = g.rand(k) * 6.283; rad *= 1 + .16 * np.sin(a * 5 + np.floor(h * 11) * 2.1); p = np.stack([rad * np.cos(a), rad * np.sin(a), h - rad * .35], 1); n = np.stack([np.cos(a) * .6, np.sin(a) * .6, np.full(k, .8)], 1); stick(t, bark, (0, 0, 0), (0, 0, .95), .016, .003); v, f = cards(p, n, .030, 2.2)
        elif kind in ('bush', 'rose'):
            k = 2600; d = g.normal(size=(k, 3)); d /= np.linalg.norm(d, axis=1, keepdims=True); d[:, 2] = np.abs(d[:, 2]); q = d * (.42 + .09 * np.sin(d[:, :1] * 6 + i) * np.cos(d[:, 1:2] * 5)) * (.86 + .14 * g.rand(k, 1)); v, f = cards(q, d, .050 if kind == 'bush' else .06, 1.3); stick(t, bark, (0, 0, 0), (0, 0, .2), .02, .02)
        else:
            tall = {'ginkgo': (.21, .30), 'fresh': (.27, .25)}.get(kind, (.30, .24)); cl = []; top = .36; stick(t, bark, (0, 0, 0), (g.normal() * .01, g.normal() * .01, top), .026, .018); m_ = 24
            for j in range(m_):
                e = (j + .5) / m_; a = j * 2.399 + i; z = 1 - 2 * e; r = math.sqrt(1 - z * z); c = np.array((tall[0] * r * math.cos(a), tall[0] * r * math.sin(a), .64 + tall[1] * z)) * 1. + g.normal(size=3) * .018; cl.append((c, .092 + .045 * g.rand())); stick(t, bark, (0, 0, top * (.72 + .28 * g.rand())), tuple(c * .9 + np.array((0, 0, .06))), .010, .003, 5)
            P, N = [], []
            for c, r in cl:
                k = 1000; d = g.normal(size=(k, 3)); d /= np.linalg.norm(d, axis=1, keepdims=True); P.append(c + d * r * (.72 + .28 * g.rand(k, 1)) * np.array((1, 1, .82))); N.append(d + np.array((0, 0, .5)))
            v, f = cards(np.concatenate(P), np.concatenate(N), .0165, 1.4)
        out.append((t, v.tolist(), f.tolist(), leaf))
    made = []
    for j, (t, v, f, l) in enumerate(out): a = t.make(); b = raw(f'crown_{kind}{j}', v, f, l); [sc.collection.objects.unlink(o) for o in (a, b)]; made.append((a.data, b.data))
    KINDS[kind] = made; return made
def plant(kind, x, y, h, z=0., wide=1., r=None):
    r = r or R; k = r.randrange(len(grow(kind))); a = r.uniform(0, 6.28)
    for me in grow(kind)[k]: o = bpy.data.objects.new(me.name, me); sc.collection.objects.link(o); o.location = (x, y, z); o.scale = (h * wide, h * wide, h); o.rotation_euler.z = a
def hill(y, d, x0, x1, top, m, seed, nx=150, ny=34, rough=1., z0=0.):
    '一道山：中间高两头低，起伏用分形噪声'
    v = []
    for j in range(ny):
        for i in range(nx): a, b = i / (nx - 1), j / (ny - 1); x = x0 + (x1 - x0) * a; e = noise.fractal(V((a * 5.2 * rough + seed, b * 1.3 * rough, seed)), .9, 2.1, 6 if rough < 2 else 8); v.append((x, y + d * b, z0 + top * max(0, (.62 + .55 * e)) * math.sin(math.pi * min(1, b * .5 + .0)) ** .8))
    return raw('hill', v, [(j * nx + i, j * nx + i + 1, (j + 1) * nx + i + 1, (j + 1) * nx + i) for j in range(ny - 1) for i in range(nx - 1)], m, smooth=True)
def ground(m, y0=-40, y1=900, x=900, z=0.): return raw('ground', [(-x, y0, z), (x, y0, z), (x, y1, z), (-x, y1, z)], [(0, 1, 2, 3)], m)
def patch(m, pts, z): return raw('patch', [(x, y, z) for x, y in pts], [tuple(range(len(pts)))], m)
def oval(cx, cy, a, b, n=72, t0=0., t1=6.2832): return [(cx + a * math.cos(t0 + (t1 - t0) * i / n), cy + b * math.sin(t0 + (t1 - t0) * i / n)) for i in range(n)]
def spot(x, y, z, col, r, **power):
    '一盏灯照出来的光'
    L = bpy.data.lights.new('lamp', 'POINT'); L.color = hexc(col); L.shadow_soft_size = r; o = bpy.data.objects.new('lamp', L); o.location = (x, y, z); sc.collection.objects.link(o); LIGHTS.append((L, power))
def streetlamp(s, x, y, z=0., h=5., power=1.):
    iron = mat('iron', '3a3f45', .5); s.box(iron, x, y, z, .11, .11, h); s.box(iron, x, y, z + h, .5, .5, .08); s.box(lamp('bulb', 'ffd9a0', dusk=5., night=4.5, late=4.), x, y, z + h - .34, .34, .34, .34); spot(x, y, z + h - .6, 'ffc98a', .3, dusk=170. * power, night=330. * power, late=250. * power)
def building(name, w, d, floors, bays, wall, trim, glassy, loc, rz=0., fh=3.2, balcony=None, roof=None, base=None, tall=1.55, wide=.56, rail=None, ac=.3):
    '一栋有窗框、窗台、线脚的楼。正面朝 -Y（朝着窗户）'
    s = Mesh(name); hgt = floors * fh + .6; s.box(wall, 0, 0, 0, w, d, hgt); bw = w / bays; r = random.Random(hash_(name)); white = mat('frame', 'f2efe8', .6)
    if base: s.box(base, 0, 0, 0, w + .2, d + .2, fh * .9)
    for side, (n, L) in enumerate(((bays, w), (max(2, round(d / bw)), d), (max(2, round(d / bw)), d))):
        b_ = L / n
        def q(m, u, z, a, h, out, deep): s.box(m, *((u, -d / 2 - out + deep / 2, z, a, deep, h) if side == 0 else ((w / 2 + out - deep / 2) * (1 if side == 1 else -1), u, z, deep, a, h)))
        for k in range(floors):
            z = k * fh + .95
            for i in range(n):
                u = (i + .5) * b_ - L / 2; a = b_ * wide; g = r.choice(glassy); q(white, u, z - .07, a + .16, tall + .14, .03, .10); q(g, u, z, a, tall, .05, .10); q(white, u, z, .06, tall, .08, .06); q(white, u, z + tall * .68, a, .05, .08, .06); q(trim, u, z - .17, a + .36, .10, .16, .2)
                if balcony and side == 0 and i % 2 == balcony - 1:
                    y = -d / 2 - .7; s.box(trim, u, y, k * fh + .32, bw * .96, 1.4, .14); m_ = rail or white; s.box(m_, u, y - .66, k * fh + 1.36, bw * .96, .06, .07)
                    for j in range(9): s.box(m_, u + (j / 8 - .5) * bw * .94, y - .66, k * fh + .46, .035, .035, .92)
                    if r.random() < .45:          # 晾着的衣服
                        for j in range(r.randrange(2, 5)): s.box(mat(f'cloth{r.randrange(6)}', r.choice(('f4f1ea', 'e8a0a0', '8fb4d6', 'f2d58a', 'b7cfa4', 'c9b2dc')), .9), u + r.uniform(-.4, .4) * bw * .8, y - .2, k * fh + 1.6, .42, .03, .75)
                elif side == 0 and r.random() < ac: s.box(white, u + a * .5 + .12, -d / 2 - .2, z - .62, .8, .36, .52)
            if k: q(trim, 0, k * fh + .22, L, .10, .06, .1)
    if roof: s.prism(roof, 0, 0, hgt, w, d, d * .32, .6, wall)
    else: s.box(trim, 0, 0, hgt, w + .5, d + .5, .35); s.box(wall, 0, 0, hgt + .35, w + .1, d + .1, .5); [s.box(wall, r.uniform(-.4, .4) * w, r.uniform(-.2, .3) * d, hgt, r.uniform(2, 4), 2.4, r.uniform(1.8, 2.8)) for _ in range(3)]
    return s.make(loc, rz)
def hash_(t): import zlib; return zlib.crc32(t.encode())
def towermat(key, face, pane, cell=(3.1, 3.5), fill=.62, lit=(0., .10, .26, .10), mull=.16, tint=('ffcf8a', 'ffe9c4', 'bcd6ff')):
    '高楼的外墙：一格一格的窗，按格子随机亮灯。UV 单位是米'
    if key in MATS: return MATS[key]
    m, n, l, b = nodes(key); uv = n.new('ShaderNodeUVMap'); oi = n.new('ShaderNodeObjectInfo'); dv = n.new('ShaderNodeVectorMath'); dv.operation = 'DIVIDE'; dv.inputs[1].default_value = (*cell, 1); l.new(uv.outputs[0], dv.inputs[0]); fl, fr = n.new('ShaderNodeVectorMath'), n.new('ShaderNodeVectorMath'); fl.operation, fr.operation = 'FLOOR', 'FRACTION'; l.new(dv.outputs[0], fl.inputs[0]); l.new(dv.outputs[0], fr.inputs[0])
    def math_(op, a, b_): x = n.new('ShaderNodeMath'); x.operation = op; [l.new(c, x.inputs[i]) if hasattr(c, 'links') else setattr(x.inputs[i], 'default_value', c) for i, c in enumerate((a, b_))]; return x.outputs[0]
    sp = n.new('ShaderNodeSeparateXYZ'); l.new(fr.outputs[0], sp.inputs[0]); inside = math_('MULTIPLY', math_('MULTIPLY', math_('GREATER_THAN', sp.outputs[0], mull / 2), math_('LESS_THAN', sp.outputs[0], 1 - mull / 2)), math_('LESS_THAN', sp.outputs[1], fill))
    wn = n.new('ShaderNodeTexWhiteNoise'); wn.noise_dimensions = '4D'; l.new(fl.outputs[0], wn.inputs['Vector']); l.new(math_('MULTIPLY', oi.outputs['Random'], 917.), wn.inputs['W']); w2 = n.new('ShaderNodeTexWhiteNoise'); w2.noise_dimensions = '4D'; l.new(fl.outputs[0], w2.inputs['Vector']); l.new(math_('ADD', math_('MULTIPLY', oi.outputs['Random'], 331.), 5.), w2.inputs['W'])
    share = n.new('ShaderNodeValue'); LIGHTS.append((share.outputs[0], dict(zip(('day', 'dusk', 'night', 'late'), lit)))); on = math_('MULTIPLY', math_('LESS_THAN', wn.outputs['Value'], share.outputs[0]), inside); rp = n.new('ShaderNodeValToRGB'); rp.color_ramp.interpolation = 'CONSTANT'; e = rp.color_ramp.elements; e[0].color, e[1].color = (*hexc(tint[0]), 1), (*hexc(tint[2]), 1); e[1].position = .88; k = e.new(.55); k.color = (*hexc(tint[1]), 1); l.new(w2.outputs['Value'], rp.inputs[0])
    l.new(rp.outputs[0], b.inputs['Emission Color']); gain = n.new('ShaderNodeValue'); LIGHTS.append((gain.outputs[0], dict(day=0., dusk=.42, night=.19, late=.17))); l.new(math_('MULTIPLY', math_('MULTIPLY', on, math_('ADD', math_('MULTIPLY', w2.outputs['Value'], 2.2), .6)), gain.outputs[0]), b.inputs['Emission Strength'])
    mx = n.new('ShaderNodeMix'); mx.data_type = 'RGBA'; cs = [i for i in mx.inputs if i.type == 'RGBA']; cs[0].default_value, cs[1].default_value = (*hexc(face), 1), (*hexc(pane), 1); l.new(inside, mx.inputs[0]); l.new([o for o in mx.outputs if o.type == 'RGBA'][0], b.inputs['Base Color']); rr = math_('SUBTRACT', .75, math_('MULTIPLY', inside, .62)); l.new(rr, b.inputs['Roughness']); l.new(math_('MULTIPLY', inside, .55), b.inputs['Metallic']); MATS[key] = m; return m
def tower(x, y, w, d, h, m, rz=0., cap=None, steps=1):
    '一栋高楼：可以往上收几级。侧面的 UV 按米铺'
    v, f, uv = [], [], []; z = 0.
    for i in range(steps):
        k = 1 - .17 * i; a, b = w * k / 2, d * k / 2; t = h * ((i + 1) / steps) ** .8; o = len(v); c = [(-a, -b), (a, -b), (a, b), (-a, b)]; v += [(*p, z) for p in c] + [(*p, t) for p in c]
        for j in range(4): L = (2 * a, 2 * b)[j % 2]; f.append((o + j, o + (j + 1) % 4, o + 4 + (j + 1) % 4, o + 4 + j)); uv += [(j * 40., z), (j * 40. + L, z), (j * 40. + L, t), (j * 40., t)]
        f.append((o + 4, o + 5, o + 6, o + 7)); uv += [(.1, -.3)] * 4; z = t - .01
    ob = raw('tower', v, f, m, (x, y, 0)); ob.rotation_euler.z = rz; lay = ob.data.uv_layers.new(name='UVMap'); lay.data.foreach_set('uv', [c for p in uv for c in p])
    if cap: s = Mesh('cap'); iron = mat('iron', '3a3f45', .5); s.box(iron, 0, 0, h, w * .25, d * .25, cap * .25); s.box(iron, 0, 0, h, .7, .7, cap); s.box(lamp('beacon', 'ff5a4a', dusk=8., night=8., late=8.), 0, 0, h + cap, 1.5, 1.5, 1.5); s.make((x, y, 0), rz)
    return ob
def city(y0, y1, n, hmin, hmax, mats, x=700, gap=None, seed=5, big=1.):
    r = random.Random(seed)
    for _ in range(n):
        y = r.uniform(y0, y1); X = r.uniform(-x, x) * (y / y1)
        if gap and gap(X, y): continue
        h = r.uniform(hmin, hmax) * r.choice((.6, .8, 1., 1., 1.25)); w = r.uniform(18, 40) * big; tower(X, y, w, r.uniform(16, 30) * big, h, r.choice(mats), r.uniform(-.25, .25), r.choice((None, None, r.uniform(8, 22))), r.choice((1, 1, 1, 2, 3)))

# ---------------- 七处景 ----------------
def suwan():
    '宿舍四楼：林荫道、对面带阳台的宿舍楼、远处的城'
    ground(mat('lawn', '6f9a4c', vary=.25, scale=.12)); road = mat('road', 'a39c92', .9, .12, .4); patch(road, [(at(.33, 30) - 3, 8), (at(.33, 30) + 3.5, 8), (at(.47, 190) + 3.5, 190), (at(.47, 190) - 3, 190)], .03); patch(road, [(-120, 36), (120, 36), (120, 41), (-120, 41)], .035)
    cream, trim = mat('cream', 'ecdcc0', vary=.08), mat('trim', 'c9ab86'); win = panes()
    building('dormA', 34, 12, 4, 12, cream, trim, win, (at(.29, 62) - 15, 62, 0), .10, balcony=1, base=mat('brick0', 'b57a5c')); building('dormB', 40, 12, 4, 14, mat('cream2', 'e6cdb2', vary=.08), trim, win, (at(.66, 74) + 12, 74, 0), -.12, balcony=1, base=mat('brick0', 'b57a5c')); building('dormC', 30, 12, 5, 11, cream, trim, win, (at(.42, 150), 150, 0), .0)
    s = Mesh('lamps'); [streetlamp(s, at(.33, 30) - 4.2 + (at(.47, 190) - at(.33, 30)) * (y - 30) / 160, y, h=5.5) for y in (26, 44, 62, 82, 104)]; s.make()
    for i in range(13):
        y = 24 + i * 11; c = at(.33, 30) + (at(.47, 190) - at(.33, 30)) * (y - 30) / 160
        for e in (-1, 1): plant('green' if i % 3 else 'fresh', c + e * 7.6 + R.uniform(-.5, .5), y + R.uniform(-1, 1), R.uniform(5.6, 7.4))
    for u, y, h in ((.06, 20, 11), (.90, 24, 11.5), (.76, 34, 9), (.99, 17, 12)): plant('green', at(u, y), y, h)
    for _ in range(50): y = R.uniform(100, 210); plant(R.choice(('green', 'fresh')), R.uniform(-130, 130), y, R.uniform(9, 13))
    for _ in range(60): x = R.uniform(-45, 45); plant('bush', x, 34.2 + R.uniform(-.3, .3), R.uniform(1.4, 2.))
    city(480, 950, 75, 22, 72, [towermat('tA', 'c9d2d8', '6f8fa6'), towermat('tB', 'd8ccbd', '6d8496'), towermat('tC', 'a9b9c6', '5b7c98', (2.6, 3.4), .8)], 620)
def xiaoman():
    '宿舍楼看操场：红跑道、球场、看台、弧顶球馆'
    ground(mat('lawn', '78a552', vary=.22, scale=.1)); cx, cy = at(.62, 120), 120; red, white = mat('track', 'c8573f', .9, .10, .5), mat('line', 'f6f1e6', .8, .03); pitch = mat('pitch', '5f9f45', .95, .0, .05, '78b553'); patch(red, oval(cx, cy, 62, 37), .04); [patch(m, oval(cx, cy, 62 - k, 37 - k * .8), z) for m, k, z in ((white, 1.2, .05), (red, 1.4, .055), (white, 3.6, .06), (red, 3.8, .065), (white, 6., .07), (red, 6.2, .075), (white, 8.4, .08), (pitch, 8.7, .085))]
    for i in range(7): patch(mat('pitch2', '86c05c', .95, .06), [(cx - 42 + i * 12.5, cy - 20), (cx - 36 + i * 12.5, cy - 20), (cx - 36 + i * 12.5, cy + 20), (cx - 42 + i * 12.5, cy + 20)], .095)
    s = Mesh('field')
    for x0, y0, a, b in ((cx, cy - 20, 86, .25), (cx, cy + 20, 86, .25), (cx - 43, cy, .25, 40), (cx + 43, cy, .25, 40), (cx, cy, .25, 40)): s.box(white, x0, y0, .1, a, b, .02)
    for e in (-1, 1): x = cx + e * 43; [stick(s, white, (x, cy + k * 3.6, 0), (x, cy + k * 3.6, 2.5), .07, .07) for k in (-1, 1)]; stick(s, white, (x, cy - 3.6, 2.5), (x, cy + 3.6, 2.5), .07, .07)
    con, seat = mat('concrete', 'd6d3ca', vary=.1), [mat('seat0', 'e9b03c'), mat('seat1', '3f86b8'), mat('seat2', 'e8e4da')]; by = cy + 44          # 看台
    for k in range(8): s.box(con, cx - 8, by + k * 1.1, 0, 64, 1.1, .7 + k * .62); [s.box(seat[(i // 9 + k // 3) % 3], cx - 8 + (i - 35) * .88, by + k * 1.1, .7 + k * .62, .6, .5, .42) for i in range(71)]
    s.box(con, cx - 8, by + 10.2, 0, 66, 1.2, 9.4); s.box(white, cx - 8, by + 5.5, 9.4, 68, 11, .3); [s.box(con, cx - 8 + e, by + 1, 5, .3, .3, 4.5) for e in (-30, -10, 10, 30)]
    bulb = lamp('flood', 'fff2d4', dusk=4., night=5., late=0.); iron = mat('iron', '3a3f45', .5)
    for x, y in ((cx - 60, cy + 30), (cx + 60, cy + 30), (cx - 60, cy - 30), (cx + 58, cy - 32)): stick(s, mat('pole', 'c9ced2', .5), (x, y, 0), (x, y, 19), .28, .16); s.box(iron, x, y, 18.6, 4.2, .4, 2.4); [s.box(bulb, x + (i - 1.5) * .95, y - .25, 18.9 + j * 1.0, .7, .1, .7) for i in range(4) for j in range(2)]; spot(x, y - 1, 18, 'fff0d0', 1.5, dusk=1200., night=3800., late=0.)
    gx, gy = at(.78, 192), 194; win = panes(); building('teach', 44, 13, 4, 15, mat('wall1', 'eee6d8', vary=.07), mat('trim1', 'c9805c'), win, (at(.36, 205), 205, 0), .05, base=mat('brick0', 'b57a5c')); building('teach2', 34, 13, 5, 11, mat('wall2', 'e2d2c0', vary=.07), mat('trim1', 'c9805c'), win, (at(.58, 218), 218, 0), -.05)
    n = 20; arc = lambda i, r: (gx + r * 1.5 * math.cos(math.pi * i / n), gy, 5 + r * .62 * math.sin(math.pi * i / n)); roof = mat('gymroof', '5d93ad', .4, .08)          # 弧顶球馆
    for i in range(n): a, b = arc(i, 15), arc(i + 1, 15); s.poly(roof, a, b, (b[0], gy + 30, b[2]), (a[0], gy + 30, a[2])); s.poly(mat('wall1', ''), (a[0], gy + .2, 0), (b[0], gy + .2, 0), (b[0], gy + .2, b[2]), (a[0], gy + .2, a[2])); s.box(white, (a[0] + b[0]) / 2, gy - .2, min(a[2], b[2]) - .1, abs(a[0] - b[0]) + .1, .6, .7)
    for i in range(9): s.box(win[i % 7], gx + (i - 4) * 4.4, gy - .1, 3.2, 3.4, .3, 5.2)
    s.make()
    for i in range(15): a = math.pi * (1.02 - 1.04 * i / 14); plant('green' if i % 2 else 'fresh', cx + 74 * math.cos(a), cy + 47 * math.sin(a) + 8, R.uniform(8, 12))
    for u, y, h in ((.0, 24, 12), (.13, 27, 9), (.96, 22, 11), (.85, 27, 8.5)): plant('green', at(u, y), y, h)
    for x in range(-60, 80, 3): plant('bush', x, 36 + R.uniform(-.5, .5), R.uniform(1.5, 2.3))
    for _ in range(40): plant(R.choice(('green', 'fresh')), R.uniform(-150, 240), R.uniform(232, 300), R.uniform(9, 13))
    city(560, 1000, 70, 24, 80, [towermat('tA', 'c9d2d8', '6f8fa6'), towermat('tB', 'd8ccbd', '6d8496')], 620, seed=8)
def xianing():
    '老图书馆：红砖楼带钟楼，窗前一排银杏，草坪上落了一地叶子'
    ground(mat('lawn', '86a24c', vary=.22, scale=.16, col2='6b8c42')); brick, stone = mat('brick', 'b0593f', .9, .22, 1.6), mat('stone', 'e0d2b8', .8, .12); slate = mat('slate', '5f6b72', .6, .2, 1.2); win = panes(); bx, by = at(.53, 108), 108
    building('lib', 46, 14, 3, 13, brick, stone, win, (bx, by, 0), 0., 4.5, roof=slate, base=stone, tall=2.7, wide=.46, ac=0.); s = Mesh('tower')
    tx = at(.535, 100); s.box(brick, tx, by - 8, 0, 9, 5, 18.4); s.box(stone, tx, by - 8, 14.1, 9.4, 5.4, .4); s.box(stone, tx, by - 8, 18.2, 9.8, 5.8, .5); s.prism(slate, tx, by - 8, 18.7, 5, 9.6, 5.2, .4, brick) if False else None
    a, b = 4.9, 2.9; top = (tx, by - 8, 27.5); c = [(tx - a, by - 8 - b, 18.7), (tx + a, by - 8 - b, 18.7), (tx + a, by - 8 + b, 18.7), (tx - a, by - 8 + b, 18.7)]; [s.poly(slate, c[i], c[(i + 1) % 4], top) for i in range(4)]; stick(s, mat('gold', 'd8b25a', .35), (tx, by - 8, 27.3), (tx, by - 8, 29.4), .10, .03)
    ring = lambda r, y, m: s.poly(m, *[(tx + r * math.cos(t), y, 16.3 + r * math.sin(t)) for t in np.linspace(0, 6.2832, 33)[:-1]]); fy = by - 8 - 2.5; ring(1.65, fy - .06, stone); ring(1.4, fy - .09, lamp('clock', 'fbf0d4', day=.10, dusk=.62, night=.34, late=.30)); ink = mat('ink', '2a2622'); [s.box(ink, tx + 1.15 * math.sin(k * math.pi / 6), fy - .12, 16.3 + 1.15 * math.cos(k * math.pi / 6) - .1, .08, .04, .2) for k in range(12)]; stick(s, ink, (tx, fy - .14, 16.3), (tx + .55, fy - .14, 16.75), .05, .04); stick(s, ink, (tx, fy - .14, 16.3), (tx - .25, fy - .14, 17.35), .04, .03)
    for k in range(3): [(s.box(stone, tx + e * 1.9, fy - .05, 1.6 + k * 4.4, 1.9, .2, 3.1), s.box(win[(k * 2 + e) % 7], tx + e * 1.9, fy - .12, 1.8 + k * 4.4, 1.5, .2, 2.7), s.box(stone, tx + e * 1.9, fy - .2, 1.8 + k * 4.4, .08, .1, 2.7), s.box(stone, tx + e * 1.9, fy - .2, 3.4 + k * 4.4, 1.5, .1, .08)) for e in (-1, 1)]
    for i in range(5): streetlamp(s, at(.52, 33) - 22 + i * 12, 33, h=4.2, power=.7)
    path = mat('path', 'c9b79c', .9, .12); patch(path, [(-60, 30), (70, 30), (70, 32.2), (-60, 32.2)], .03); patch(path, [(tx - 1.6, 32), (tx + 1.6, 32), (tx + 1.6, by - 10), (tx - 1.6, by - 10)], .03); [s.box(mat('wood', '8a5c3a'), x, 29, .42, 1.8, .5, .07) or s.box(mat('wood', ''), x, 29.25, .6, 1.8, .07, .5) for x in (at(.35, 29), at(.62, 29), at(.8, 29))]; s.make()
    for u, y, h in ((.02, 15, 11.5), (.225, 20, 10.5), (.37, 27, 8.6), (.735, 26, 9.6), (.88, 19, 11), (1.02, 15, 12.)): plant('ginkgo', at(u, y), y, h, wide=.92)
    for i in range(9): plant('ginkgo', at(.535, 56 + i * 9 // 2) + (-1, 1)[i % 2] * 7.5, 56 + i * 9 // 2, R.uniform(7.5, 9))
    k = 9000; p = np.stack([RS.uniform(-28, 42, k), RS.uniform(12, 44, k), RS.uniform(.05, .09, k)], 1); raw('fallen', *[q.tolist() for q in cards(p, np.tile((0, 0, 2.), (k, 1)), .17)], leafmat('leafg', 'c08a1c', 'e9b62c', 'ffe06a', .5))
    for _ in range(46): plant(R.choice(('green', 'fresh', 'ginkgo')), R.uniform(-110, 130), R.uniform(126, 185), R.uniform(9, 14))
    for x in range(-22, 24): plant('bush', bx + x * 1.05, by - 8.2, R.uniform(1.3, 1.7)) if abs(bx + x * 1.05 - tx) > 5.6 else None
    hill(500, 500, -700, 700, 85, mat('hillm', '5f7f58', vary=.35, scale=.02), 3.)
def zhiyi():
    '二十几层：江从中间过，两岸高楼，远处一座电视塔和一座桥'
    ground(mat('block', '8d9a8c', vary=.3, scale=.02), 0, 6000, 5000); m, n, l, b = nodes('water'); put(b, Base_Color=hexc('5d8ca6'), Roughness=.09, Specular_IOR_Level=.8, Metallic=.25); t = n.new('ShaderNodeTexNoise'); t.inputs['Scale'].default_value = .11; t.inputs['Detail'].default_value = 5; g = n.new('ShaderNodeNewGeometry'); bp = n.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = .30; bp.inputs['Distance'].default_value = 1.2; l.new(g.outputs['Position'], t.inputs['Vector']); l.new(t.outputs['Fac'], bp.inputs['Height']); l.new(bp.outputs[0], b.inputs['Normal'])
    mid = lambda y: at(.53, y) + 55 * math.sin(y / 420. + .6); half = lambda y: 62 + y * .035; ys = list(range(120, 3200, 40)); raw('river', [(mid(y) + e * half(y), y, .5) for y in ys for e in (-1, 1)], [(2 * i, 2 * i + 1, 2 * i + 3, 2 * i + 2) for i in range(len(ys) - 1)], m)
    T = [towermat('zA', 'dfe5e8', '7fa3bb', lit=(0., .10, .25, .10)), towermat('zB', 'd9cdbf', '7c95a6', (3.4, 3.5), .55, (0., .11, .27, .11), .3), towermat('zC', 'a9c0cf', '4f7c9c', (2.0, 3.6), .86, (0., .07, .20, .09), .10), towermat('zD', 'c4b1a2', '6f8698', (4.2, 3.4), .5, (0., .12, .28, .12), .35)]; free = lambda x, y: abs(x - mid(y)) < half(y) + 26
    city(300, 620, 46, 45, 120, T, 420, free, 21); city(620, 1300, 150, 60, 230, T, 980, free, 22, 1.15); city(1300, 2900, 260, 70, 300, T, 2200, free, 23, 1.5)
    for u, y, w, h, k in ((.16, 520, 44, 190, 2), (.245, 690, 50, 262, 0), (.345, 880, 52, 300, 2), (.71, 760, 48, 246, 0), (.80, 600, 46, 205, 2), (.905, 520, 46, 172, 1), (.63, 1150, 60, 330, 2), (.05, 470, 40, 150, 3)): tower(at(u, y), y, w, w * .8, h, T[k], R.uniform(-.2, .2), R.uniform(18, 46), 3)
    s = Mesh('mast'); x, y = at(.435, 1250), 1250; c, pk = mat('mastc', 'c9d3da', .5), lamp('mastl', 'ff8fc0', dusk=1.6, night=1.5, late=1.1); stick(s, c, (x, y, 0), (x, y, 300), 11, 5, 14); stick(s, c, (x, y, 300), (x, y, 430), 3.4, .8, 10); [stick(s, c, (x + 34 * math.cos(a), y + 34 * math.sin(a), 0), (x, y, 120), 4, 3) for a in (0, 2.1, 4.2)]
    def ball(z, r, m_):
        for i in range(8):
            a, b_ = math.pi * (i / 8 - .5), math.pi * ((i + 1) / 8 - .5); stick(s, m_, (x, y, z + r * math.sin(a)), (x, y, z + r * math.sin(b_)), max(.1, r * math.cos(a)), max(.1, r * math.cos(b_)), 18)
    ball(118, 26, c); ball(262, 20, c); ball(330, 9, c); [stick(s, pk, (x, y, z), (x, y, z + 2.6), r, r, 18) for z, r in ((118, 26.6), (110, 26.), (126, 26.), (262, 20.6), (255, 19.9), (330, 9.5))]
    yb = 980; x0, x1 = mid(yb) - half(yb) - 60, mid(yb) + half(yb) + 60; iron, gl = mat('bridge', 'd9d5cc'), lamp('bridgel', 'ffd08a', dusk=2.4, night=2., late=1.7); s.box(iron, (x0 + x1) / 2, yb, 17, x1 - x0, 15, 2.6); s.box(gl, (x0 + x1) / 2, yb - 8, 19.6, x1 - x0, .8, 1.); N_ = 24          # 斜拉桥
    for e in (-.24, .24): px = (x0 + x1) / 2 + e * (x1 - x0); s.box(iron, px, yb, 0, 5, 6, 92); [stick(s, iron, (px, yb - 4, 88 - 3 * abs(k)), (px + k * (x1 - x0) * .038, yb - 6, 19), .55, .55, 4) for k in range(-6, 7) if k]
    for y, e in ((430, -.2), (610, .35), (820, .1), (1180, -.3)): X = mid(y) + e * half(y); s.box(iron, X, y, .6, 7, 26, 3); s.box(mat('hull', '7a4a3c'), X, y + 4, 3.6, 5, 10, 3.5); s.box(gl, X, y - 9, 6, 1.6, 1.6, 1.6)
    for y in range(140, 1300, 26): [s.box(gl, mid(y) + e * (half(y) + 5), y, 6, 1.3, 1.3, 1.3) for e in (-1, 1)]
    s.make()
    for y in range(150, 900, 9): [plant('green', mid(y) + e * (half(y) + 16 + R.uniform(-3, 3)), y, R.uniform(10, 15)) for e in (-1, 1)]
    hill(3600, 1500, -4200, 4200, 420, mat('hillm', '6b8799', vary=.2, scale=.004), 9.)
def wennian():
    '小区：矮楼、红瓦、晾着的床单、街角的树，远处是山'
    ground(mat('lawn', '86ad58', vary=.2, scale=.15)); tile, win = mat('tile', 'cf7350', .8, .24, 1.1), panes(); trim = mat('trimw', 'fff6e6', .7, .05); walls = [mat('wallw0', 'fbeed2', vary=.06), mat('wallw1', 'f4d9c4', vary=.06), mat('wallw2', 'e7ead6', vary=.06), mat('wallw3', 'f7e3b4', vary=.06)]; road = mat('road', 'b5ada2', .9, .1, .4); patch(road, [(-80, 50), (80, 50), (80, 55.5), (-80, 55.5)], .03)
    for i, (u, y, w, f, rz) in enumerate(((.06, 66, 15, 2, .12), (.27, 64, 12, 2, -.10), (.55, 68, 13, 2, .08), (.80, 63, 14, 2, -.1), (.02, 92, 16, 3, .0), (.20, 94, 15, 2, .1), (.415, 96, 15, 3, -.06), (.66, 94, 15, 2, .05), (.90, 92, 15, 3, -.05), (.10, 128, 18, 3, 0.), (.31, 130, 18, 2, .1), (.52, 126, 18, 3, -.1), (.75, 130, 18, 3, .1))): building(f'house{i}', w, 9.5, f, max(3, round(w / 3.6)), walls[i % 4], trim, win, (at(u, y), y, 0), rz, 3., balcony=1 if i % 3 == 0 else None, roof=tile, tall=1.5, wide=.44, ac=.12)
    s = Mesh('line'); pole = mat('pole', 'c9ced2', .5); x0, x1, y = at(.25, 37), at(.55, 37), 37.; cloth = ['ffffff', 'f7c5c0', 'fdeeb0', 'bfe0ea', 'ffffff', 'd8c8ea', 'cfe5b8']          # 晾的床单
    for x in (x0, (x0 + x1) / 2, x1): stick(s, pole, (x, y, 0), (x, y, 3.9), .06, .05)
    stick(s, pole, (x0, y, 3.8), (x1, y, 3.8), .018, .018); n = 8
    for i in range(n):
        a = x0 + .5 + i * (x1 - x0 - .9) / n; w = (x1 - x0) / n * .80; h = R.uniform(1.5, 2.3); m = mat(f'sheet{i % 7}', cloth[i % 7], .9, .04); k = 9; p = [(a + w * j / k, y + .10 * math.sin(j * 1.3 + i), z) for z in (3.8, 3.8 - h) for j in range(k + 1)]; p = [(x, y_ + (.16 * math.sin(j * .9 + i) if j > k else 0), z) for j, (x, y_, z) in enumerate(p)]; o = len(s.v); s.v += p; s.f += [(o + j, o + j + 1, o + k + 2 + j, o + k + 1 + j) for j in range(k)]; s.m += [s.slot(m)] * k
    [streetlamp(s, at(u, 48), 48.6, h=4.6, power=.7) for u in (.08, .34, .6, .9)]; fence = mat('fence', 'f4ede0', .8)
    for x in np.arange(-44, 44, .5): s.box(fence, x, 46.2, 0, .12, .05, 1.05)
    s.box(fence, 0, 46.25, .3, 88, .05, .1); s.box(fence, 0, 46.25, .8, 88, .05, .1); s.make()
    for u, y, h in ((-.02, 17, 10), (.78, 21, 7.5), (.98, 18, 10.5), (.17, 57, 6.5), (.425, 58, 6.2), (.68, 57, 7)): plant('fresh' if y > 30 else 'green', at(u, y), y, h)
    for _ in range(36): y = R.choice((80, 110, 146)); plant(R.choice(('green', 'fresh')), R.uniform(-90, 90), y + R.uniform(-3, 3), R.uniform(5, 8))
    for x in np.arange(-40, 40, .62): plant(R.choice(('bush', 'bush', 'rose')), x + R.uniform(-.3, .3), 45. + R.uniform(-.45, .45), R.uniform(.6, 1.5), wide=R.uniform(.9, 1.3))
    woods(165, 330, 260, 190); hill(230, 300, -420, 420, 34, mat('hillg', '6f9a5c', vary=.35, scale=.03), 2.3); hill(600, 700, -1100, 1100, 105, mat('hillb', '6f92a0', vary=.25, scale=.01), 6.1)
def woods(y0, y1, x, n, kind=('green', 'fresh'), z=lambda y: 0.):
    for _ in range(n): y = R.uniform(y0, y1); plant(R.choice(kind), R.uniform(-x, x), y, R.uniform(10, 16), z(y))
def peaks():
    '雪山：高处、缓坡上是雪，陡的地方露出岩石'
    m, n, l, b = nodes('peaks'); g = n.new('ShaderNodeNewGeometry'); p, q = n.new('ShaderNodeSeparateXYZ'), n.new('ShaderNodeSeparateXYZ'); l.new(g.outputs['Position'], p.inputs[0]); l.new(g.outputs['Normal'], q.inputs[0]); a = n.new('ShaderNodeMath'); a.operation = 'MULTIPLY_ADD'; l.new(p.outputs[2], a.inputs[0]); a.inputs[1].default_value = .0016; c = n.new('ShaderNodeMath'); c.operation = 'MULTIPLY_ADD'; l.new(q.outputs[2], c.inputs[0]); c.inputs[1].default_value = 1.1; c.inputs[2].default_value = -.85; l.new(c.outputs[0], a.inputs[2]); r = n.new('ShaderNodeValToRGB'); e = r.color_ramp.elements; e[0].position, e[1].position = .22, .46; e[0].color, e[1].color = (*hexc('4c6076'), 1), (*hexc('fbfdff'), 1); l.new(a.outputs[0], r.inputs[0]); l.new(r.outputs[0], b.inputs['Base Color']); put(b, Roughness=.9); return m
def manor_back(near):
    '宅邸四周的松林和远山'
    for _ in range(260): y = near + abs(R.gauss(0, 30)); plant('pine', R.uniform(-130, 130), y, R.uniform(5.5, 11.5), wide=R.uniform(.9, 1.25))
    for _ in range(60): plant('green', R.uniform(-110, 110), near - 4 + R.uniform(-2, 4), R.uniform(4.5, 7))
    hill(near + 70, 300, -460, 460, 24, mat('hillf', '4f7a58', vary=.35, scale=.03), 4.4); hill(620, 500, -1200, 1200, 90, mat('hillb', '7493a8', vary=.22, scale=.008), 7.7, rough=1.5); hill(1300, 900, -2400, 2400, 270, peaks(), 1.9, rough=2.6, nx=320, ny=90)
def ram():
    '宅邸正面的花园：喷泉、修剪整齐的树篱、玫瑰、碎石路，后面是松林和雪山'
    ground(mat('lawn', '77a84c', vary=.14, scale=.1, col2='679a42')); gravel, stone = mat('gravel', 'e6dcc6', .95, .10, 2.), mat('stoneg', 'ece5d6', .7, .10); cx, cy = at(.44, 30), 31; patch(gravel, oval(cx, cy, 9.2, 9.2), .04); patch(gravel, [(cx - 2.4, 10), (cx + 2.4, 10), (cx + 2.4, 88), (cx - 2.4, 88)], .035); patch(gravel, [(-60, cy - 2), (60, cy - 2), (60, cy + 2), (-60, cy + 2)], .036); s = Mesh('garden')
    lathe = lambda m, pts, k=28: [stick(s, m, (cx, cy, a[1]), (cx, cy, b[1]), a[0], b[0], k) for a, b in zip(pts, pts[1:])]; lathe(stone, [(4.3, 0), (4.5, .55), (4.5, .75), (4.1, .75), (4.05, .45)]); lathe(stone, [(.55, .3), (.42, 1.5), (.5, 1.9), (2.0, 2.35), (2.1, 2.5), (1.85, 2.5)]); lathe(stone, [(.30, 2.3), (.24, 3.2), (.95, 3.6), (1.0, 3.7), (.85, 3.7)]); stick(s, stone, (cx, cy, 3.6), (cx, cy, 4.3), .16, .08)
    m, n, l, b = nodes('pool'); put(b, Base_Color=hexc('7fb6cc'), Roughness=.06, Specular_IOR_Level=.8); [raw('pool', [(x, y, z) for x, y in oval(cx, cy, r, r, 40)], [tuple(range(40))], m) for r, z in ((4.1, .62), (1.95, 2.46), (.92, 3.68))]; spray = lamp('spray', 'f4fbff', day=.35, dusk=.10, night=.10, late=.05); k = 2600; a, h = RS.uniform(0, 6.2832, k), RS.rand(k)          # 水
    for r0, r1, z0, up, z1 in ((.05, .8, 4.3, .55, 3.7), (.95, 1.9, 3.7, .12, 2.5), (2.05, 3.6, 2.5, .15, .65)): r = r0 + (r1 - r0) * h; z = z0 + 4 * up * h * (1 - h) + (z1 - z0) * h * h; raw('spray', *[q.tolist() for q in cards(np.stack([cx + r * np.cos(np.round(a * 5) / 5 + RS.normal(size=k) * .02), cy + r * np.sin(np.round(a * 5) / 5 + RS.normal(size=k) * .02), z], 1), RS.normal(size=(k, 3)), .05, 2.)], spray)
    hedge = leafmat('leafb', '41703a', '64994c', '9cc868', .35)
    def row(x0, y0, x1, y1, w=.9, h=1.1):
        '修剪成方的树篱'
        L = math.hypot(x1 - x0, y1 - y0); k = int(L * 420); t = RS.rand(k); f = RS.randint(0, 3, k); u, z = RS.uniform(-w / 2, w / 2, k), RS.uniform(0, h, k); u = np.where(f == 0, -w / 2, np.where(f == 1, w / 2, u)); z = np.where(f == 2, h, z); dx, dy = (x1 - x0) / L, (y1 - y0) / L; p = np.stack([x0 + dx * L * t - dy * u, y0 + dy * L * t + dx * u, z], 1); nn = np.where((f == 2)[:, None], (0, 0, 1.), np.stack([-dy * np.sign(u), dx * np.sign(u), np.zeros(k)], 1)); raw('hedge', *[q.tolist() for q in cards(p, nn, .16, 1.2)], hedge); s.box(mat('hedgein', '27401f'), (x0 + x1) / 2, (y0 + y1) / 2, 0, abs(x1 - x0) + w * .84, abs(y1 - y0) + w * .84, h * .95)
    for e in (-1, 1):
        for a, b in ((15, 27), (36, 48)):
            X0, X1 = cx + e * 3.6, cx + e * 17; row(X0, a, X1, a); row(X0, b, X1, b); row(X0, a, X0, b); row(X1, a, X1, b); row((X0 + X1) / 2, a + 2.5, (X0 + X1) / 2, b - 2.5, .7, .8)
            for _ in range(150): plant(R.choice(('rose', 'rose', 'bush')), R.uniform(min(X0, X1) + .9, max(X0, X1) - .9), R.uniform(a + .9, b - .9), R.uniform(.55, 1.05), wide=R.uniform(.9, 1.3))
            [plant('pine', x, y, 4.2, wide=1.25) for x in (X0, X1) for y in (a, b)]
        for y in range(52, 88, 6): plant('pine', cx + e * 4.6, y, 7.5, wide=.75)
        for x in range(1, 5): plant('bush', cx + e * (9 + x * 9), 58, 5.)
    for i in range(6): streetlamp(s, cx + (-1, 1)[i % 2] * 3.1, 14 + (i // 2) * 24, h=3.4, power=.5)
    s.make(); manor_back(96)
    for u, y, h in ((-.03, 15, 11), (1.0, 16, 11)): plant('green', at(u, y), y, h)
def rem():
    '厨房后门：一垄垄菜、木桩篱笆、石头小屋，林子一直长到山脚'
    ground(mat('lawn', '7fa850', vary=.22, scale=.16)); soil = mat('soil', '7a5a40', .95, .25, 2.); wood = mat('wood', '9a6c45', .8, .25, 2.); s = Mesh('veg'); cab = leafmat('leafc', '5f8f4a', '8fbf66', 'd0e6a0', .3); red = lamp('tomato', 'e2503a', day=.0); cx = at(.44, 28)
    for i in range(7):
        y = 25 + i * 2.5; s.box(wood, cx, y, 0, 17, 1.5, .28); s.box(soil, cx, y, .1, 16.8, 1.3, .22)
        for j in range(24):
            x = cx - 8 + j * .7; kind = i % 3
            if kind == 0: k = 70; d = RS.normal(size=(k, 3)); d /= np.linalg.norm(d, axis=1, keepdims=True); d[:, 2] = abs(d[:, 2]); raw('cab', *[q.tolist() for q in cards(np.array((x, y, .36)) + d * .24, d, .24, 1.1)], cab)
            elif kind == 1: stick(s, wood, (x, y, .2), (x, y, 1.75), .025, .02, 5); plant('bush', x, y, .75, .32, .55); plant('bush', x, y, .7, .85, .5); [s.box(red, x + R.uniform(-.28, .28), y - .22 + R.uniform(-.1, .1), R.uniform(.6, 1.5), .11, .11, .11) for _ in range(3)]
            else: plant('bush', x, y, .55, .30, 1.)
    for x in np.arange(cx - 24, cx + 26, 2.2): stick(s, wood, (x, 44, 0), (x, 44, 1.5), .09, .08, 6)
    for z in (.6, 1.2): stick(s, wood, (cx - 24, 44, z), (cx + 26, 44, z), .05, .05, 6)
    hx, hy = at(.455, 60), 60; st = mat('stoneh', 'cbbfa8', .9, .28, 1.5); win = panes(); s.box(st, hx, hy, 0, 9, 6.5, 3.2); s.prism(mat('thatch', 'a9744e', .9, .3, 1.5), hx, hy, 3.2, 9, 6.5, 3.4, .7, st); s.box(st, hx + 2.9, hy + .6, 3.6, 1.1, 1.1, 4.); s.box(mat('door', '6d4630'), hx - 1, hy - 3.3, 0, 1.2, .2, 2.2)
    for x in (-3.2, 2.3): s.box(mat('frame', 'f2efe8', .6), hx + x, hy - 3.3, 1., 1.5, .16, 1.4); s.box(lamp('cot', 'ffcf87', dusk=.95, night=.55, late=.24), hx + x, hy - 3.36, 1.1, 1.25, .16, 1.2); s.box(mat('frame', 'f2efe8'), hx + x, hy - 3.46, 1.1, .07, .08, 1.2)
    spot(hx - 1, hy - 5, 2.6, 'ffc98a', .3, dusk=80., night=130., late=70.); [streetlamp(s, cx + e, 43, h=3., power=.45) for e in (-9, 7)]; s.make(); path = mat('path', 'd2bf9e', .95, .15, 1.); patch(path, [(cx + 9.4, 8), (cx + 11, 8), (hx + .2, hy - 3.4), (hx - 1.8, hy - 3.4)], .03)
    for u, y, h in ((-.02, 15, 10.5), (.78, 27, 8.5), (1., 17, 11), (.20, 50, 8.5), (.63, 62, 8), (.345, 66, 7)): plant('fresh' if y > 20 else 'green', at(u, y), y, h)
    for _ in range(90): plant(R.choice(('rose', 'rose', 'bush')), R.uniform(cx - 23, cx + 25), 44.8 + R.uniform(-.3, .8), R.uniform(.6, 1.4), wide=R.uniform(.9, 1.3))
    manor_back(90)
globals()[ROOM]()

# ---------------- 打光、渲染 ----------------
cam = bpy.data.objects.new('cam', bpy.data.cameras.new('cam')); sc.collection.objects.link(cam); sc.camera = cam; cam.location = (0, 0, EYE); cam.rotation_euler = (math.pi / 2, 0, 0); c = cam.data; c.sensor_width = 36; c.sensor_fit = 'HORIZONTAL'; c.lens = 36 * DIST / PW; c.shift_x, c.shift_y = (PX - CX) / PW, (PZ - CZ) / PW; c.clip_end = 9000; c.clip_start = .5
sun = bpy.data.objects.new('sun', bpy.data.lights.new('sun', 'SUN')); sc.collection.objects.link(sun); wn = bpy.data.worlds.new('w'); sc.world = wn; wn.use_nodes = True; nt = wn.node_tree; nt.nodes.clear(); bg, wo = nt.nodes.new('ShaderNodeBackground'), nt.nodes.new('ShaderNodeOutputWorld'); tc, sep, rmp = nt.nodes.new('ShaderNodeTexCoord'), nt.nodes.new('ShaderNodeSeparateXYZ'), nt.nodes.new('ShaderNodeValToRGB'); nt.links.new(tc.outputs['Generated'], sep.inputs[0]); nt.links.new(sep.outputs[2], rmp.inputs[0]); nt.links.new(rmp.outputs[0], bg.inputs['Color']); nt.links.new(bg.outputs[0], wo.inputs[0]); rmp.color_ramp.elements.new(.35)
# 太阳：(从哪边来的横角 0=正对着窗、负=左边, 高度角, 颜色, 强度, 光斑大小)；天光：地平线、半空、头顶三个颜色和强度
SUNX = dict(suwan=-58, xiaoman=52, xianing=-62, zhiyi=55, wennian=-50, ram=-56, rem=-60)[ROOM]; DUSKX = dict(suwan=-20, xiaoman=24, xianing=-34, zhiyi=27, wennian=-24, ram=-30, rem=-26)[ROOM]
SKY = dict(day=((SUNX, 46, 'fff1d8', 4.2, 1.2), ('e4eff5', 'b9d6ec', '86b4de', 1.25)), dusk=((DUSKX, 9, 'ff9a55', 3.4, 2.5), ('ffb98a', 'd795a8', '6f78b4', .62)), night=((SUNX * .8, 40, 'b4c6ff', .42, 2.), ('4a5a90', '2c3c74', '1b2654', .26)), late=((-SUNX * .6, 52, 'bccaff', .34, 2.), ('36447a', '222f60', '141d46', .19)))
P_ = bpy.context.preferences.addons['cycles'].preferences; P_.compute_device_type = 'OPTIX'; P_.get_devices(); [setattr(d, 'use', d.type == 'OPTIX') for d in P_.devices]; sc.render.engine = 'CYCLES'; cy = sc.cycles; cy.device = 'GPU'; cy.samples = SPP; cy.use_denoising = True; cy.denoiser = 'OPENIMAGEDENOISE'; cy.max_bounces = 5; cy.diffuse_bounces = 3; cy.transmission_bounces = 3; cy.sample_clamp_indirect = 4.; sc.render.film_transparent = True; r = sc.render; r.resolution_x, r.resolution_y, r.resolution_percentage = W, H, 100; r.image_settings.file_format = 'OPEN_EXR'; r.image_settings.color_mode = 'RGBA'; r.image_settings.color_depth = '16'; r.use_persistent_data = True
def shot(path):
    r.filepath = path; bpy.ops.render.render(write_still=True); im = bpy.data.images.load(path, check_existing=False); im.colorspace_settings.name = 'Non-Color'; a = np.empty(W * H * 4, np.float32); im.pixels.foreach_get(a); bpy.data.images.remove(im); os.remove(path); return a.reshape(H, W, 4)[::-1]
os.makedirs(OUT, exist_ok=True); cols = {}
for mode in MODES:
    (az, el, col, pw, size), (c0, c1, c2, sky_) = SKY[mode]; a, e = math.radians(az), math.radians(el); d = V((math.sin(a) * math.cos(e), math.cos(a) * math.cos(e), math.sin(e))); sun.rotation_euler = d.to_track_quat('Z', 'Y').to_euler(); sun.data.color = hexc(col); sun.data.energy = pw; sun.data.angle = math.radians(size); [setattr(rmp.color_ramp.elements[i], 'color', (*hexc(k), 1)) for i, k in enumerate((c0, c1, c2))]; rmp.color_ramp.elements[0].position = .02; bg.inputs['Strength'].default_value = sky_
    for s, power in LIGHTS:
        v = power.get(mode, 0.)
        if isinstance(s, bpy.types.Light): s.energy = v
        else: s.default_value = v
    cols[mode] = shot(f'{OUT}/_{ROOM}_{mode}.exr'); print('RENDERED', ROOM, mode)
m = bpy.data.materials.new('depth'); m.use_nodes = True; n, l = m.node_tree.nodes, m.node_tree.links; n.clear(); cd, em, mo = n.new('ShaderNodeCameraData'), n.new('ShaderNodeEmission'), n.new('ShaderNodeOutputMaterial'); cv = n.new('ShaderNodeCombineColor'); [l.new(cd.outputs['View Z Depth'], cv.inputs[i]) for i in range(3)]; l.new(cv.outputs[0], em.inputs[0]); l.new(em.outputs[0], mo.inputs[0]); bpy.context.view_layer.material_override = m; sc.world = None; cy.samples = 8; cy.use_denoising = False; cy.sample_clamp_direct = 0.; cy.sample_clamp_indirect = 0.; z = shot(f'{OUT}/_{ROOM}_z.exr')
for mode, a in cols.items(): np.savez(f'{OUT}/{ROOM}_{mode}.npz', rgb=a[..., :3].astype(np.float16), a=a[..., 3].astype(np.float16), z=(z[..., 0] / np.maximum(z[..., 3], 1e-3)).astype(np.float32), sun=np.array([SKY[mode][0][0], SKY[mode][0][1]]), view=np.array([(PX - CX - PW / 2) / DIST, (PX - CX + PW / 2) / DIST, (PZ - CZ - PH / 2) / DIST, (PZ - CZ + PH / 2) / DIST]))
print('DONE', ROOM)
