"""橘猫：趴着打盹，下巴搁在前爪上，尾巴绕到身前。

形体用一组光滑相融的椭球和圆柱（距离场）捏出来，再转成网格；毛色按身上的位置算。
局部坐标：头朝 -Y，它的左边是 +X，Z 朝上，原点在肚子下面的垫子上，单位米。
做摸猫的动作时（motion_author）用同一个曲面算手和猫的距离。
"""
import math
import numpy as np
YAW = -.62
FUR = .0055            # 背上的毛长（页面里现长出来），脸上、爪子上短
HEAD = np.array((0., -.118, .083)); ROLL, PITCH = math.radians(7), math.radians(6)
BRIT = 0               # 1 = 英短：脸更圆、腮帮子更鼓、耳朵小、鼻子短、身子更敦实，一身蓝灰
def breed(name):
    global BRIT, FUR
    BRIT = 1 if name == 'british' else 0
def _rot(ax, a):
    c, s = math.cos(a), math.sin(a); return np.array(((1, 0, 0), (0, c, -s), (0, s, c)) if ax == 'x' else ((c, 0, s), (0, 1, 0), (-s, 0, c)) if ax == 'y' else ((c, -s, 0), (s, c, 0), (0, 0, 1)))
HR = _rot('y', ROLL) @ _rot('x', PITCH)
def to_head(P): return (P - HEAD) @ HR            # 身体坐标 -> 头的坐标（头心为原点）
def from_head(p): return HEAD + HR @ np.asarray(p, float)

def ell(P, c, r):
    q = P - np.asarray(c); r = np.asarray(r); a = np.linalg.norm(q / r, axis=-1); b = np.linalg.norm(q / (r * r), axis=-1); return a * (a - 1) / np.maximum(b, 1e-6)
def cap(P, a, b, r0, r1):
    a, b = np.asarray(a, float), np.asarray(b, float); ba = b - a; t = np.clip(((P - a) @ ba) / (ba @ ba), 0, 1); return np.linalg.norm(P - a - t[..., None] * ba, axis=-1) - (r0 + (r1 - r0) * t)
def smin(a, b, k): h = np.maximum(k - np.abs(a - b), 0) / k; return np.minimum(a, b) - h * h * k * .25
def smax(a, b, k): return -smin(-a, -b, k)
sst = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))

# 尾巴：从屁股后面绕到身子左侧，尖儿搭在前面
_T = np.array(((.016, .168, .040), (.062, .190, .026), (.098, .158, .0195), (.110, .104, .0180), (.106, .046, .0175), (.094, -.006, .0175), (.071, -.040, .0180)))
def _spline(p, n=60):
    q = np.vstack((2 * p[0] - p[1], p, 2 * p[-1] - p[-2])); out = []
    for i in range(len(p) - 1):
        a, b, c, d = q[i:i + 4]
        for u in np.linspace(0, 1, n // (len(p) - 1), endpoint=False): out.append(.5 * (2 * b + (c - a) * u + (2 * a - 5 * b + 4 * c - d) * u * u + (3 * b - a - 3 * c + d) * u ** 3))
    return np.array(out + [p[-1]])
TAIL = _spline(_T)
def tail(P):
    d = np.full(P.shape[:-1], 9.); at = np.zeros(P.shape[:-1]); n = len(TAIL) - 1
    for i in range(n):
        t0, t1 = i / n, (i + 1) / n; r = lambda t: .0165 - .0025 * t if t < .93 else .0142 * math.sqrt(max(.05, 1 - ((t - .93) / .075) ** 2)); e = cap(P, TAIL[i], TAIL[i + 1], r(t0), r(t1)); k = e < d; d = np.where(k, e, d); at = np.where(k, t0, at)
    return d, at

def ear(q, s):
    """一只耳朵：有厚度、前面凹进去的弧面三角。q 是头的坐标"""
    A = _rot('y', s * math.radians(21)) @ _rot('x', math.radians(-10)) @ _rot('z', s * math.radians(24)); p = (q - np.array((s * (.0295 + .0040 * BRIT), .004, .031 + .0005 * BRIT))) @ A; u, n, w = p[..., 0], p[..., 1], p[..., 2]
    H = .044 - .010 * BRIT; k = np.clip(w / H, 0, 1); hw = (.0215 - .0010 * BRIT) * (1 - k ** (1.35 + .5 * BRIT)) + .0012; sur = .0125 * (1 - np.clip(u / .0215, -1, 1) ** 2) * (1 - .55 * k)
    return smax(smax(np.abs(n - sur) - (.0031 - .0010 * k), np.abs(u) - hw, .003), smax(w - H, -w - .012, .002), .002), n - sur, w, hw - np.abs(u)

def sdf(P):
    x, y, z = P[..., 0], P[..., 1], P[..., 2]; S = np.stack((np.abs(x), y, z), -1)
    w = .0045 * BRIT; d = ell(P, (0, .010, .068), (.055 + w, .078, .062 + w)); d = smin(d, ell(P, (0, .070, .076), (.064 + w, .074, .072 + w)), .05); d = smin(d, ell(P, (0, .116, .072), (.067 + w, .060, .069 + w)), .05)
    d = smin(d, ell(S, (.037, -.018, .064), (.028, .038, .046)), .020)                                    # 肩
    d = smin(d, ell(S, (.060, .108, .050), (.029, .055, .050)), .012)                                     # 大腿
    d = smin(d, cap(S, (.079, .096, .013), (.074, .030, .012), .0135, .0125), .010)                        # 后脚
    d = smin(d, cap(P, (0, -.030, .076), HEAD + (0, .020, -.006), .046, .040), .030)                       # 脖子
    d = smin(d, ell(P, (0, -.062, .050), (.040, .038, .034)), .025)                                       # 胸口的毛
    # 前腿：肘在身下，小臂往前伸
    f = cap(S, (.034, -.020, .026), (.0265, -.128, .0150), .0195, .0135); f = smin(f, ell(S, (.0255, -.146, .0135), (.0165, .0200, .0135)), .010)
    for dx in (-.0108, -.0036, .0036, .0108): f = smin(f, ell(S, (.0255 + dx, -.1605 + abs(dx) * .32, .0105), (.0047, .0078, .0078)), .0035)
    d = smin(d, f, .012)
    # 头
    q = to_head(P); s = np.stack((np.abs(q[..., 0]), q[..., 1], q[..., 2]), -1)
    b = BRIT; h = ell(q, (0, .004, .004), (.0495 + .0040 * b, .0455 + .0010 * b, .0405 + .0025 * b)); h = smin(h, ell(s, (.0265 + .0030 * b, -.016, -.012 - .0010 * b), (.0255 + .0045 * b, .0245 + .0015 * b, .0215 + .0030 * b)), .020)     # 头骨、脸颊
    h = smin(h, ell(q, (0, -.033 + .0045 * b, -.004), (.0135 + .0015 * b, .0165 - .0025 * b, .0130)), .016)                                   # 鼻梁
    h = smin(h, ell(s, (.0098 + .0012 * b, -.0400 + .0030 * b, -.0150), (.0120 + .0015 * b, .0110, .0092)), .006); h = smin(h, ell(q, (0, -.0375 + .0030 * b, -.0235), (.0095, .0090, .0070)), .006)     # 嘴套、下巴
    h = smin(h, ell(s, (.0200, -.0290, .0135), (.0140, .0100, .0060)), .010)                              # 眉骨
    h = smax(h, -ell(s, (.0215, -.0420, .0050), (.0110, .0060, .0070)), .010)                             # 眼窝
    for g in (-1, 1): h = smin(h, ear(q, g)[0], .007)
    d = smax(smin(d, h, .020), .0006 - z, .004); return smin(d, tail(P)[0], .007)

def noise3(P, f, seed=0):
    'P*f 处的平滑噪声，-1~1'
    q = P * f + seed * 17.3; i = np.floor(q).astype(np.int64); u = q - i; u = u * u * (3 - 2 * u); out = 0
    for a in (0, 1):
        for b in (0, 1):
            for c in (0, 1):
                j = i + (a, b, c); n = (j[..., 0] * 374761393 + j[..., 1] * 668265263 + j[..., 2] * 2147483647 + seed * 1274126177) & 0xffffffff; n = ((n ^ (n >> 13)) * 1274126177) & 0xffffffff; n = ((n ^ (n >> 16)) & 0xffff) / 32767.5 - 1
                out = out + n * (u[..., 0] if a else 1 - u[..., 0]) * (u[..., 1] if b else 1 - u[..., 1]) * (u[..., 2] if c else 1 - u[..., 2])
    return out

def colors(P, N, srgb):
    """每个点的毛色：橘底、深色鱼骨纹、额头的 M、浅色嘴套胸口和袜子、尾巴一圈一圈"""
    C = lambda h: np.array(srgb(h)[:3]); base, deep, dark, cream, pink = C('eaa35c'), C('d98a43'), C('b8602a'), C('fdf0de'), C('f2b7a4')
    if BRIT: return _british(P, C, srgb)
    x, y, z = P.T; q = to_head(P); hx, hy, hz = q.T; n1, n2 = noise3(P, 38), noise3(P, 95, 3); t, at = tail(P)
    head = sst(.066, .052, np.sqrt((hx / 1.05) ** 2 + (hy * 1.02) ** 2 + hz ** 2)) * (y < -.062); istail = (t < .004) & (np.abs(x) > .045) & (z < .055)
    c = base + (deep - base) * (np.clip(.35 + .5 * n1, 0, 1) * .55)[:, None]; c = c + (cream - c) * (sst(.050, .012, z) * .30)[:, None]
    # 身上：从背脊往两边垂下去的条纹，往下越来越细；背脊一条深色
    ph = (y + .012 * n1 + .10 * np.maximum(0, .10 - z) * np.sign(y - .05)) * 2 * math.pi / .035; w = np.sin(ph) + .22 * n2; band = sst(.10, .62, w - (1 - sst(.020, .105, z)) * .95) * sst(.018, .050, z) * sst(-.075, -.035, y); spine = sst(.013, .005, np.abs(x + .003 * n1)) * sst(.10, .125, z) * sst(-.05, .0, y) * .75
    k = np.maximum(band * .86, spine) * (1 - head) * ~istail
    # 腿上、尾巴上的横纹
    leg = (np.abs(x) < .052) & (y < -.045) & (z < .036); k = np.where(leg & (head < .3), sst(.35, .8, np.sin(y * 2 * math.pi / .026)) * .55 * (y > -.118), k); k = np.where(istail, sst(-.05, .45, np.sin(at * 2 * math.pi * 6.2)) * .85, k); k = np.where(istail & (at > .90), .95, k)
    # 额头 M：中间三道竖纹，眼角往后两道
    ax = np.abs(hx); fore = sst(.010, .020, hz) * sst(.034, .010, hy) * sst(-.047, -.036, hy + 0 * hz); m = np.maximum(sst(.0032, .0012, np.abs(ax - .0070 - .10 * np.maximum(0, hz - .02))), sst(.0036, .0014, np.abs(ax - .0190 - .22 * np.maximum(0, hz - .018)))) * fore
    ch = sst(.0036, .0012, np.abs(hz + .002 + .20 * (hy + .02) - .004 * n1)) * sst(.026, .034, ax) * sst(.026, .012, hy); ch = np.maximum(ch, sst(.0036, .0012, np.abs(hz + .0155 + .25 * (hy + .02))) * sst(.028, .036, ax) * sst(.026, .012, hy)); back = sst(.012, .026, hy) * sst(.004, .018, hz) * sst(.2, .7, np.sin(hx * 2 * math.pi / .017)) * .8
    k = np.where(head > .02, np.maximum(np.maximum(m, ch) * .82, back) * head + k * (1 - head), k); c = c + (dark - c) * np.clip(k, 0, 1)[:, None]
    # 白的地方：嘴套、下巴、鼻梁两侧、胸口、袜子、肚皮
    muz = sst(1.25, .80, np.sqrt((hx / .0215) ** 2 + ((hz + .0165) / .0150) ** 2)) * (hy < -.018); brow = sst(1.2, .6, np.sqrt(((ax - .0195) / .0085) ** 2 + ((hz - .0125) / .0035) ** 2)) * (hy < -.022) * .55; chin = sst(-.016, -.024, hz) * (hy < .0) ; wh = np.maximum(np.maximum(muz, brow), chin) * (y < -.095)
    chest = sst(.045, .025, np.abs(x)) * sst(-.040, -.062, y) * sst(.072, .050, z) * (y > -.105); sock = sst(-.112, -.124, y + .004 * n2) * (z < .032); hind = (np.abs(x) > .055) * sst(.060, .044, y) * (z < .030) * ~istail; wh = np.maximum.reduce((wh, chest * .95, sock, hind * .95)); c = c + (cream - c) * np.clip(wh, 0, 1)[:, None]
    for g in (-1, 1):            # 耳朵里面：粉的
        e, f, w, ru = ear(q, g); inn = (e < .0025) * sst(.0015, .0045, ru) * sst(.0, -.0015, f) * sst(.004, .010, w) * sst(.041, .034, w); c = c + (pink - c) * (inn * .85)[:, None]; tipd = (e < .003) * sst(.030, .042, w) * (1 - inn); c = c + (dark - c) * (tipd * .5)[:, None]
    return np.clip(c, 0, 1)

def _british(P, C, srgb):
    '蓝灰：背上深一点、肚子和脸颊浅一点，毛尖有一层银灰；耳朵里粉的'
    base, deep, pale, silver, pink = C('8f99a8'), C('737d8e'), C('b4bbc6'), C('c9ced6'), C('d9aeb0'); x, y, z = P.T; q = to_head(P); hx, hy, hz = q.T; n1, n2 = noise3(P, 38), noise3(P, 95, 3)
    c = base + (deep - base) * np.clip(sst(.05, .13, z) * .55 + .18 * n1, 0, 1)[:, None]; c = c + (pale - c) * (sst(.045, .010, z) * .45)[:, None]; c = c + (silver - c) * np.clip(.10 + .16 * n2, 0, 1)[:, None]
    muz = sst(1.3, .7, np.sqrt((hx / .0230) ** 2 + ((hz + .0165) / .0150) ** 2)) * (hy < -.018) * (y < -.095); c = c + (pale - c) * (muz * .55)[:, None]; brow = sst(.010, .024, hz) * (y < -.08); c = c + (deep - c) * (brow * .22)[:, None]
    for g in (-1, 1): e, f, w, ru = ear(q, g); inn = (e < .0025) * sst(.0015, .0045, ru) * sst(.0, -.0015, f) * sst(.004, .010, w) * sst(.033, .026, w); c = c + (pink - c) * (inn * .8)[:, None]
    return np.clip(c, 0, 1)

def mesh(h=.0033):
    'openvdb 抽面：返回 (顶点, 四边形)'
    import openvdb as vdb
    lo, hi = np.array((-.105, -.190, -.004)), np.array((.140, .222, .180)); g = [np.arange(a, b, h) for a, b in zip(lo, hi)]; P = np.stack(np.meshgrid(*g, indexing='ij'), -1); D = np.empty(P.shape[:3], np.float32)
    for i in range(0, len(P), 24): D[i:i + 24] = sdf(P[i:i + 24])
    G = vdb.FloatGrid(1.); G.copyFromArray(D); v, q = G.convertToQuads(0.); v = v * h + lo
    for _ in range(2): v = v - grad(v) * sdf(v)[:, None]          # 贴回真正的曲面，去掉格子的台阶
    a, b, c = v[q[:, 0]], v[q[:, 1]], v[q[:, 2]]; out = np.einsum('ij,ij->i', np.cross(b - a, c - a), grad(a)).mean() > 0      # 面要朝外，朝里的话烘出来是黑的
    return v, q if out else q[:, ::-1]
def grad(p, e=.0006):
    g = np.stack([sdf(p + np.eye(3)[i] * e) - sdf(p - np.eye(3)[i] * e) for i in range(3)], -1); return g / np.maximum(np.linalg.norm(g, axis=-1, keepdims=True), 1e-9)
def onto(p, lift=0.):
    '把一个点贴到曲面上'
    p = np.asarray([p], float)
    for _ in range(8): p = p - grad(p) * sdf(p)[:, None]
    return (p + grad(p) * lift)[0]
def ray(o, d):
    '从 o 沿 d 走到曲面'
    p, d = np.array(o, float), np.array(d, float) / np.linalg.norm(d)
    for _ in range(90): p = p + d * sdf(p[None])[0] * .7
    return p

def build(origin):
    import bpy, kit
    from kit import mat, bsdf, add, tube, lathe, srgb, V, M
    Mw = M.Translation(origin) @ M.Rotation(YAW, 4, 'Z'); v, q = mesh(); me = bpy.data.meshes.new('catb'); me.from_pydata(v.tolist(), [], q.tolist()); me.update()
    at = me.color_attributes.new('Col', 'FLOAT_COLOR', 'POINT'); at.data.foreach_set('color', np.c_[colors(v, grad(v), srgb), np.ones(len(v))].ravel().astype(np.float32))
    m = mat('catfur', 'e49a4f', .95); t = m.node_tree; b = bsdf(m); a = t.nodes.new('ShaderNodeVertexColor'); a.layer_name = 'Col'; t.links.new(a.outputs[0], next(i for i in b.inputs if i.identifier == 'Base Color')); o = add('catb', me, 'cat', m); o.matrix_world = Mw
    dk, pk, ln, wk = mat('catd', '2f3038' if BRIT else '4a2a1c', .5), mat('catp', '8a7680' if BRIT else 'e58f88', .45), mat('catl', '565c6a' if BRIT else '8a4a34', .7), mat('whisk', 'fffaf0', .5)
    put = lambda o: setattr(o, 'matrix_world', Mw); on = lambda p, l: tuple(ray(from_head((p[0], -.09, p[1])), HR @ np.array((0, 1, 0))) - HR @ np.array((0, l, 0)))
    def tapered(name, ma, pts, r):        # 两头细中间粗的线
        n = len(pts); o = tube(name, 'catd', ma, pts, r, 8, res=8); me = o.data; P = np.array(pts); c0, c1 = P[0], P[-1]
        for vv in me.vertices:
            i = min(range(n), key=lambda i: np.linalg.norm(np.array(vv.co) - P[i])); u = np.clip(np.dot(np.array(vv.co) - c0, c1 - c0) / np.dot(c1 - c0, c1 - c0), 0, 1); k = .30 + .70 * math.sin(math.pi * u) ** .6; j = u * (n - 1); a = int(min(j, n - 2)); cen = P[a] + (P[a + 1] - P[a]) * (j - a); vv.co = V(cen) + (vv.co - V(cen)) * k
        put(o); return o
    for s in (-1, 1):
        E = [(s * (.0105 + .0205 * u), .0052 - .0050 * math.sin(math.pi * u) ** .9 + .0030 * u) for u in np.linspace(0, 1, 9)]; tapered('eye', dk, [on(p, .0016) for p in E], .00135)
        for u, dx, dz in ((.86, .0042, -.0012), (.97, .0046, .0010)): a = E[round(u * 8)]; put(tube('lash', 'catd', dk, [on(a, .0016), on((a[0] + s * dx, a[1] + dz), .0022)], .0005, 4))
        put(tube('mouth', 'catd', ln, [on(p, .0008) for p in ((0, -.0128), (0, -.0170), (s * .0038, -.0205), (s * .0085, -.0202), (s * .0120, -.0172))], .00062, 6, res=8))
        for i in range(4):
            a = np.array(on((s * .0135, -.0125 - .0026 * i), .0)); b = from_head((s * (.050 - .002 * i), -.050 + .004 * i, -.002 - .0095 * i)); c = from_head((s * (.082 - .003 * i), -.036 + .004 * i, -.004 - .0135 * i - .004)); put(tube('wh', 'catd', wk, [tuple(a), tuple(b), tuple(c)], .00034, 4, res=5))
    # 趾缝
    for s in (-1, 1):
        for dx in (-.0072, 0., .0072):
            pts = [tuple(ray((s * .0255 + dx, -.21, z), (0, 1, 0)) - np.array((0, -.0003, 0))) for z in (.0050, .0090, .0130)] + [tuple(ray((s * .0255 + dx * .9, -.160, .030), (0, 0, -1)) - np.array((0, 0, .0002)))]; put(tube('toe', 'catd', ln, pts, .00055, 4, res=5))
    # 鼻子：倒着的圆角小三角
    n = lathe('nose', 'catd', pk, [(0, -.0030), (.0040, -.0018), (.0052, .0004), (.0040, .0022), (0, .0028)], (0, 0, 0), 20)
    for vv in n.data.vertices: k = 1.0 + .20 * vv.co.y / .005; vv.co.x *= 1.12 * k; vv.co.y *= .72
    c = V(on((0, -.0088), .0006)); hr = M([list(r) for r in HR]).to_4x4(); n.matrix_world = Mw @ M.Translation(c) @ hr @ M.Rotation(math.radians(90 - 12), 4, 'X'); return o
