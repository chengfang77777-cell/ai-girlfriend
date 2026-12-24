"""建房间用的小工具：带倒角的盒子、旋转体、布、书、灯串……在 Blender 后台里用。

坐标：人物在原点、面朝 -Y（镜头那边），+X 是画面右边，Z 朝上，单位米。
每个物体归到一个组：shell（墙地窗框）、back（后面的家具）、near（书桌一带）、
glow（自己发光的）、curtain（会飘的窗帘）、cat（猫）、sky（窗外）。
"""
import bpy, bmesh, math, random
from mathutils import Vector as V, Matrix as M, noise

GROUPS = {}
rng = random.Random(7)

def srgb(h):
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= .04045 else ((x + .055) / 1.055) ** 2.4 for x in c) + (1,)

def enable_gpu():
    p = bpy.context.preferences.addons['cycles'].preferences
    for kind in ('OPTIX', 'CUDA'):
        try:
            p.compute_device_type = kind; p.refresh_devices()
            for d in p.devices: d.use = d.type == kind
            bpy.context.scene.cycles.device = 'GPU'; return kind
        except Exception: pass
    return 'CPU'

# ---------------------------------------------------------------- 材质
_mats = {}
def _sock(node, ident): return next(i for i in node.inputs if i.identifier == ident)
def bsdf(m): return next(n for n in m.node_tree.nodes if n.type == 'BSDF_PRINCIPLED')

def mat(name, color, rough=.7, kind=None, color2=None, scale=1., emit=0., image=None, sheen=0., bump=0., alpha=None):
    """kind: None 纯色 / wood 木纹 / weave 布纹 / speck 斑驳 / image 贴图"""
    if name in _mats: return _mats[name]
    m = bpy.data.materials.new(name); m.use_nodes = True
    t = m.node_tree; b = bsdf(m); L = t.links.new
    a = srgb(color); c2 = srgb(color2) if color2 else tuple(x * .72 for x in a[:3]) + (1,)
    _sock(b, 'Roughness').default_value = rough
    base = _sock(b, 'Base Color'); base.default_value = a
    def ramp(fac, lo=.35, hi=.65):
        r = t.nodes.new('ShaderNodeValToRGB'); r.color_ramp.elements[0].position = lo; r.color_ramp.elements[1].position = hi
        r.color_ramp.elements[0].color = c2; r.color_ramp.elements[1].color = a; L(fac, r.inputs[0]); L(r.outputs[0], base); return r
    co = t.nodes.new('ShaderNodeTexCoord'); mp = t.nodes.new('ShaderNodeMapping'); L(co.outputs['Object'], mp.inputs[0])
    if kind == 'wood':
        mp.inputs['Scale'].default_value = (1.2 * scale, 14 * scale, 14 * scale)
        n = t.nodes.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value = 2.2; n.inputs['Detail'].default_value = 6; n.inputs['Distortion'].default_value = 1.1
        L(mp.outputs[0], n.inputs['Vector']); ramp(n.outputs[0], .30, .72)
    elif kind == 'weave':
        mp.inputs['Scale'].default_value = (scale,) * 3
        n = t.nodes.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value = 60; n.inputs['Detail'].default_value = 3
        L(mp.outputs[0], n.inputs['Vector']); ramp(n.outputs[0], .2, .75)
    elif kind == 'speck':
        mp.inputs['Scale'].default_value = (scale,) * 3
        n = t.nodes.new('ShaderNodeTexNoise'); n.inputs['Scale'].default_value = 3; n.inputs['Detail'].default_value = 8
        L(mp.outputs[0], n.inputs['Vector']); ramp(n.outputs[0], .25, .7)
    elif kind == 'image':
        i = t.nodes.new('ShaderNodeTexImage'); i.image = bpy.data.images.load(image, check_existing=True); L(i.outputs[0], base)
        if emit: L(i.outputs[0], _sock(b, 'Emission Color'))
    if emit:
        if kind != 'image': _sock(b, 'Emission Color').default_value = a
        _sock(b, 'Emission Strength').default_value = emit
    _mats[name] = m
    return m

# ---------------------------------------------------------------- 几何
def add(name, mesh_or_obj, group, material=None, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1), smooth=True, parent=None):
    o = mesh_or_obj if isinstance(mesh_or_obj, bpy.types.Object) else bpy.data.objects.new(name, mesh_or_obj)
    if o.name not in bpy.context.scene.collection.objects and not o.users_collection: bpy.context.scene.collection.objects.link(o)
    o.location = loc; o.rotation_euler = rot; o.scale = scale
    if material:
        o.data.materials.clear(); o.data.materials.append(material)
    if smooth and o.type == 'MESH':
        for p in o.data.polygons: p.use_smooth = True
        try: o.data.set_sharp_from_angle(angle=math.radians(40))
        except Exception: pass
    if parent: o.parent = parent
    GROUPS.setdefault(group, []).append(o)
    return o

def _mesh(name, fn):
    bm = bmesh.new(); fn(bm); me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free(); return me

def box(name, group, material, center, size, bevel=.006, seg=2, rot=(0, 0, 0), top_scale=None):
    def f(bm):
        bmesh.ops.create_cube(bm, size=1)
        for v in bm.verts:
            k = top_scale if top_scale and v.co.z > 0 else 1
            v.co = V((v.co.x * size[0] * k, v.co.y * size[1] * k, v.co.z * size[2]))
        b = min(bevel, min(size) * .45)
        if b > 0: bmesh.ops.bevel(bm, geom=bm.edges[:], offset=b, segments=seg, profile=.6, affect='EDGES')
    return add(name, _mesh(name, f), group, material, center, rot)

def lathe(name, group, material, profile, loc, seg=32, rot=(0, 0, 0)):
    """profile=[(半径, 高度)...] 绕 Z 转一圈"""
    def f(bm):
        rings = []
        for r, z in profile:
            rings.append([bm.verts.new((max(r, 1e-4) * math.cos(2 * math.pi * i / seg), max(r, 1e-4) * math.sin(2 * math.pi * i / seg), z)) for i in range(seg)])
        for a, b in zip(rings, rings[1:]):
            for i in range(seg): bm.faces.new((a[i], a[(i + 1) % seg], b[(i + 1) % seg], b[i]))
        bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=2e-4); bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    return add(name, _mesh(name, f), group, material, loc, rot)

def tube(name, group, material, pts, radius, seg=8, closed=False, res=6):
    cu = bpy.data.curves.new(name, 'CURVE'); cu.dimensions = '3D'; cu.bevel_depth = radius; cu.bevel_resolution = seg // 4; cu.resolution_u = res
    s = cu.splines.new('BEZIER'); s.bezier_points.add(len(pts) - 1); s.use_cyclic_u = closed
    for p, q in zip(s.bezier_points, pts): p.co = q; p.handle_left_type = p.handle_right_type = 'AUTO'
    cu.use_fill_caps = True
    o = bpy.data.objects.new(name, cu); bpy.context.scene.collection.objects.link(o)
    dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); bpy.data.objects.remove(o)
    return add(name, me, group, material)

def grid(name, group, material, nx, ny, fn, thick=0):
    """fn(u,v)->(x,y,z)，u,v 在 0~1；thick>0 时加厚"""
    def f(bm):
        g = [[bm.verts.new(fn(i / nx, j / ny)) for i in range(nx + 1)] for j in range(ny + 1)]
        uv = bm.loops.layers.uv.new('UVMap')
        for j in range(ny):
            for i in range(nx):
                q = bm.faces.new((g[j][i], g[j][i + 1], g[j + 1][i + 1], g[j + 1][i]))
                for l, (a, b) in zip(q.loops, ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1))): l[uv].uv = (a / nx, b / ny)
        if thick: bmesh.ops.solidify(bm, geom=bm.faces[:], thickness=thick)
    return add(name, _mesh(name, f), group, material)

def picture(name, group, img, center, w, h, rot=(0, 0, 0), emit=0., rough=.8):
    """贴一张图的薄片，正面朝 -Y。都归到 art 组：单独一张贴图，字和画才清楚"""
    group = 'art'
    o = grid(name, group, mat('img_' + name, 'ffffff', rough, 'image', image=img, emit=emit), 1, 1, lambda u, v: ((u - .5) * w, 0, (v - .5) * h))
    o.location = center; o.rotation_euler = rot; return o

def soft(name, group, material, center, size, puff=.35, wrinkle=.01, seed=0, rot=(0, 0, 0), sub=24):
    """枕头、被子、毛绒：圆角方块加一点起伏"""
    def f(bm):
        bmesh.ops.create_cube(bm, size=2); bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=sub, use_grid_fill=True)
        for v in bm.verts:
            x, y, z = v.co; r = 1 / (abs(x) ** 4 + abs(y) ** 4 + abs(z) ** 4) ** .25
            q = V((x, y, z)) * (1 - puff + puff * r)
            fall = (1 - .55 * puff * (abs(x) ** 3 + abs(y) ** 3) / 2) if size[2] < min(size[:2]) else 1
            q = V((q.x * size[0] / 2, q.y * size[1] / 2, q.z * size[2] / 2 * fall))
            n = noise.noise(q * 7 + V((seed * 3.1, 0, 0))) + .5 * noise.noise(q * 17 + V((0, seed, 0)))
            v.co = q + V((x, y, z)).normalized() * n * wrinkle
    return add(name, _mesh(name, f), group, material, center, rot)

def hung(name, group, material, x, y, ztop, zbot, width, depth, folds=7, seed=0, flare=1.35, flat=.35):
    """挂着的衣服、布袋：上面收着，往下散开，带竖褶子。横截面是扁的，贴着墙（法线朝 X）"""
    ph = [random.Random(seed + i).uniform(0, 6.28) for i in range(4)]
    def f(u, v):
        t = 1 - v; a = u * 2 * math.pi
        sh = min(1, .30 + 1.5 * t ** .55 * .55) if flare > 1.1 else 1
        w = width / 2 * sh * (1 + (flare - 1) * t); d = depth / 2 * (.55 + .45 * t)
        k = 1 + (.05 + .16 * t) * math.sin(a * folds + ph[0] + .8 * math.sin(t * 3 + ph[1])) * (.6 + .4 * math.sin(a * 2 + ph[2]))
        return (x + d * math.cos(a) * k, y + w * math.sin(a) * (1 + .05 * math.sin(a * 3 + ph[3])) + .012 * math.sin(t * 5 + ph[1]), ztop - (ztop - zbot) * t - .012 * math.sin(a * folds + ph[0]) * t)
    return grid(name, group, material, 84, 26, f)

BOOK_COLORS = ['b5523b', '3f5f73', 'd9a441', '6f7f5c', '8c4a5c', 'e6ddc8', '40506b', 'c97b5a', '7a8fa3', 'efe7d6', '5b4a3f', 'a9b79a', 'd8b8a8']
def books(group, x0, x1, y, z, hmin=.17, hmax=.25, depth=.15, lean=True):
    """一排竖着的书，书脊朝镜头（-Y），y 是书脊那一面"""
    facing = -1
    x = x0; k = 0
    while x < x1 - .012:
        w = rng.uniform(.014, .036); h = rng.uniform(hmin, hmax); d = depth * rng.uniform(.85, 1)
        if x + w > x1: break
        c = rng.choice(BOOK_COLORS); r = (0, rng.uniform(-.02, .02) if not lean or rng.random() > .1 else .16, 0)
        cy = y + d / 2 + rng.uniform(0, .008)
        box('book', group, mat('book' + c, c, .75, 'weave'), (x + w / 2, cy, z + h / 2), (w, d, h), .0025, 1, r)
        box('pages', group, mat('pages', 'f1e9d8', .9), (x + w / 2, cy + .002, z + h / 2), (w - .005, d - .002, h + .0006), 0, 1, r)
        if rng.random() > .45: box('label', group, mat('label' + ('g' if k % 2 else 'w'), 'd9bd7a' if k % 2 else 'f7f1e2', .6), (x + w / 2, cy + facing * (d / 2 + .0003), z + h * .72), (w * .7, .0008, h * .13), 0, 1, r)
        x += w + rng.uniform(.0005, .003); k += 1

def stack(group, x, y, z, n, w=.15, d=.21, rz=0.):
    for i in range(n):
        h = rng.uniform(.012, .03); c = rng.choice(BOOK_COLORS); a = rz + rng.uniform(-.18, .18); k = rng.uniform(.86, 1)
        box('sbook', group, mat('book' + c, c, .75, 'weave'), (x, y, z + h / 2), (w * k, d * k, h), .002, 1, (0, 0, a))
        box('spages', group, mat('pages', 'f1e9d8', .9), (x, y, z + h / 2), (w * k + .0006, d * k - .006, h * .74), 0, 1, (0, 0, a)); z += h
    return z

def plant(group, x, y, z, s=1., leaf='5f8a52', leaf2='3f6b42', pot='d8cbb8', n=16, droop=.5, wide=.30):
    lathe('pot', group, mat('pot' + pot, pot, .6, 'speck', scale=4), [(0, 0), (.036 * s, 0), (.046 * s, .07 * s), (.049 * s, .075 * s), (.043 * s, .075 * s), (.04 * s, .062 * s), (0, .062 * s)], (x, y, z))
    lm = mat('leaf' + leaf, leaf, .6, 'speck', leaf2, scale=6)
    for i in range(n):
        a = i * 2.39996 + rng.uniform(-.3, .3); L = s * rng.uniform(.09, .17); up = rng.uniform(.5, 1.25)
        def f(u, v, a=a, L=L, up=up):
            r = v * L * math.cos(up) + .012 * s; h = v * L * math.sin(up) - droop * (v ** 2) * L * .6
            w = wide * L * math.sin(math.pi * min(1, v * .92 + .06)) ** .8 * (u - .5)
            fold = abs(u - .5) * w * .5
            return (x + r * math.cos(a) - w * math.sin(a), y + r * math.sin(a) + w * math.cos(a), z + .062 * s + h + abs(fold))
        grid('leaf', group, lm, 4, 8, f)

def bulbs(group, pts, sag=.05, step=.11, color='ffcf87', wire='4a4038', r=.0085):
    """沿折线挂的一串小灯。返回灯泡位置（打光用）"""
    out = []; full = []
    for a, b in zip(pts, pts[1:]):
        a, b = V(a), V(b); n = max(2, int((b - a).length / step))
        for i in range(n):
            t = i / n; p = a.lerp(b, t); p.z -= sag * 4 * t * (1 - t); full.append(p)
            if i % 1 == 0 and 0 < i: out.append(p + V((0, -.006, -.014)))
    full.append(V(pts[-1])); tube('wire', group, mat('wire' + wire, wire, .6), full, .0016, res=2)
    for p in out:
        me = _mesh('bulb', lambda bm: bmesh.ops.create_icosphere(bm, subdivisions=2, radius=r))
        add('bulb', me, 'glow', mat('bulb', color, .5, emit=9.), p)
    return out
