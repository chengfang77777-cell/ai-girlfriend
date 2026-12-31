"""后来六间房共用的建模件：墙地窗、窗帘、桌椅、灯、杯子、挂画、打光。风格和苏晚那间一致。

每间房的脚本（xiaoman.py 等）提供：ROOM_ID、DESK、WALL_Y、LEFT、RIGHT、TOP、WINS、LAMPS、VIEW、LOOKS、
build(天空图) 和 lights(时段, 灯泡位置)，由 bake.py / preview.py 按名字加载。
坐标和分组见 kit.py；会拿起来的东西归到 prop:<名字>（在自己的坐标里建，底部中心在原点）。
"""
import os, sys, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import kit
from kit import *
ART = lambda n: f'{HERE}/art/{n}.png'
YC = -.45                       # 房间前后方向的中心；镜头后面也有墙，光才像在屋里
FRONT_Y = -3.9

def img(name, group, center, w, h, rot=(0, 0, 0), emit=0.): return picture(name, group, ART(name), center, w, h, rot, emit)
FACE = {'back': (0, 0, 0), 'left': (0, 0, math.pi / 2), 'right': (0, 0, -math.pi / 2)}          # 贴在哪面墙上
def up(rz=0.): return (-math.pi / 2, 0, math.pi + rz)                                            # 平放在桌上、从她那边看是正的
def down(rz=0.): return (-math.pi / 2, 0, rz) if False else (math.pi / 2 * -1, 0, rz)             # 平放、从镜头这边看是正的

# ---------------------------------------------------------------- 房子
def planks(L, Rt, back, cols, w=.118, rough=.42, y0=-3.1, group='shell'):
    fl = [mat(f'floor{i}', c, rough, 'wood', d, scale=.8) for i, (c, d) in enumerate(cols)]; n = int((Rt - L) / w) + 1
    for i in range(n):
        y = y0 - rng.uniform(0, .8)
        while y < back: ln = rng.uniform(.8, 1.3); y1 = min(y + ln, back); box('plank', group, rng.choice(fl), (L + (i + .5) * w, (y + y1) / 2, -.0105), (w - .0022, y1 - y - .0022, .02), .0018, 1); y = y1
def _mitred(name, m, x, y, c, step, g, stop):
    """两头斜切的一条地板（平行四边形），接缝处不留洞；超出 stop 的部分切掉。木纹顺着木条走"""
    e = .0011; P = [(-c / 2 + e, -g * (c / 2 - e) - step / 2 + e * 1.4), (c / 2 - e, g * (c / 2 - e) - step / 2 + e * 1.4), (c / 2 - e, g * (c / 2 - e) + step / 2 - e * 1.4), (-c / 2 + e, -g * (c / 2 - e) + step / 2 - e * 1.4)]; cy = y; Q = []
    for (ax, ay), (bx, by) in zip(P, P[1:] + P[:1]):          # 沿 y = stop 切
        ia, ib = ay + cy <= stop, by + cy <= stop
        if ia: Q.append((ax, ay))
        if ia != ib: k = (stop - cy - ay) / (by - ay); Q.append((ax + (bx - ax) * k, stop - cy))
    if len(Q) < 3: return
    n = len(Q); R_ = M.Rotation(-g * math.pi / 4, 3, 'Z'); o = _faces(name, 'shell', m, [tuple(R_ @ V((a, b, z))) for z in (-.0205, -.0005) for a, b in Q], [tuple(range(n, 2 * n))] + [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]); o.location = (x + c / 2, cy, 0); o.rotation_euler = (0, 0, g * math.pi / 4); return o
def herringbone(L, Rt, back, cols, w=.10, ln=.50, y0=-2.6):
    'V 字拼地板'
    fl = [mat(f'floor{i}', c, .38, 'wood', d, scale=.8) for i, (c, d) in enumerate(cols)]; s = math.sqrt(.5); step = w / s; x = L - .3
    k = 0
    while x < Rt + .3:
        y = y0 - .4; g = 1 if k % 2 else -1
        while y < back + .3: _mitred('plank', rng.choice(fl), x, y, ln * s, step, g, back + .15); y += step
        x += ln * s; k += 1
def tiles(L, Rt, back, a, b, s=.33, y0=-2.9):
    A_, B_ = mat('floor0', a, .35, 'speck', scale=2), mat('floor1', b, .35, 'speck', scale=2)
    for i in range(int((Rt - L) / s) + 1):
        for j in range(int((back - y0) / s) + 1): box('plank', 'shell', A_ if (i + j) % 2 else B_, (L + (i + .5) * s, back - (j + .5) * s, -.0105), (s - .004, s - .004, .02), .002, 1)

def walls(L, Rt, back, top, color, color2, trim='f7f1e6', wins=(), ceil='f6f0e4', skirt=.1, side=None, crown=True, kind='speck', scale=1.2):
    """四面墙、天花板、踢脚线；wins=[(中心x, 宽, 下沿, 上沿)] 在后墙上开洞"""
    wall = mat('wall', color, .9, kind, color2, scale=scale); tr = mat('trim', trim, .6); sw = mat('walls', side[0], .9, kind, side[1], scale=scale) if side else wall; y, T = back + .09, .18; x = L
    for cx, w, z0, z1 in sorted(wins):
        a, b = cx - w / 2, cx + w / 2; box('wallb', 'shell', wall, ((x + a) / 2, y, top / 2), (a - x, T, top), 0)
        if z0 > .01: box('wallb', 'shell', wall, (cx, y, z0 / 2), (w, T, z0), 0)
        if top - z1 > .01: box('wallb', 'shell', wall, (cx, y, (z1 + top) / 2), (w, T, top - z1), 0)
        x = b
    box('wallb', 'shell', wall, ((x + Rt) / 2, y, top / 2), (Rt - x, T, top), 0); D = back - FRONT_Y + .1; yc = (back + FRONT_Y) / 2
    for X in (L - .06, Rt + .06): box('walls', 'shell', sw, (X, yc, top / 2), (.12, D, top), 0)
    box('wallf', 'shell', sw, (0, FRONT_Y - .06, top / 2), (Rt - L, .12, top), 0)
    box('ceil', 'shell', mat('ceil', ceil, .9), (0, yc, top + .05), (Rt - L + .2, D, .1), 0)
    if skirt:
        cut = sorted((cx - w / 2, cx + w / 2) for cx, w, z0, z1 in wins if z0 < skirt); x = L
        for a, b in cut + [(Rt, Rt)]:
            if a - x > .02: box('skirtb', 'shell', tr, ((x + a) / 2, back - .008, skirt / 2), (a - x, .016, skirt), .004)
            x = b
        for X in (L + .008, Rt - .008): box('skirts', 'shell', tr, (X, yc, skirt / 2), (.016, D, skirt), .004)
    if crown: box('crown', 'shell', tr, (0, back - .02, top - .03), (Rt - L, .04, .06), .012)

def window(back, win, color='f7f1e6', nx=2, nz=(.70,), sill=True, fw=.055, bar=.022):
    cx, ww, z0, z1 = win; tr = mat('wf' + color, color, .55); a, b = cx - ww / 2, cx + ww / 2; zc = (z0 + z1) / 2
    for X, Zc, sx, sz in ((a + fw / 2, zc, fw, z1 - z0), (b - fw / 2, zc, fw, z1 - z0), (cx, z0 + fw / 2, ww, fw), (cx, z1 - fw / 2, ww, fw)): box('wf', 'shell', tr, (X, back + .07, Zc), (sx, .07, sz), .006)
    for i in range(1, nx): box('wf', 'shell', tr, (a + ww * i / nx, back + .07, zc), (bar * 2, .06, z1 - z0), .005)
    for k in nz: box('mull', 'shell', tr, (cx, back + .075, z0 + (z1 - z0) * k), (ww, .03, bar), .004)
    if sill: box('sill', 'shell', tr, (cx, back - .055, z0 - .018), (ww + .16, .27, .036), .009)

def over_sill(z, low, top, sill=.19):
    '长窗帘从窗台前面垂下来：越往下越往外，到窗台那么高时整片都在窗台板外面，不从板子和上面的花盆里穿过去'
    k = max(0., min(1., (top - z) / (top - low - .10))); return (sill - .005) * k * k * (3 - 2 * k)
def drapes(back, win, color, color2, w=.40, folds=5.5, z0=.30, rod='b08d4f', name='curt', out=0., group='curtain', tie=False, kind='weave'):
    """窗两边的布帘。上端固定在 2.39 高度附近，页面按这个高度让下摆飘"""
    cx, ww, low, z1 = win; push = (lambda z: over_sill(z, low, z1 + .09)) if low - .05 > z0 and low > .35 else (lambda z: 0.); m = mat(name, color, .9, kind, color2, scale=.8); top = z1 + .09
    tube('rod', 'shell', mat('brass' + rod, rod, .35), [(cx - ww / 2 - w * .55 - out, back - .085, top + .01), (cx, back - .085, top + .01), (cx + ww / 2 + w * .55 + out, back - .085, top + .01)], .009)
    for s, X in ((-1, cx - ww / 2 - .02 - out), (1, cx + ww / 2 + out)):
        def f(u, v, s=s, X=X):
            wd = w + .05 * (1 - v); p = u * 2 * math.pi * folds; d = .026 + .012 * (1 - v); pin = math.exp(-((v - .42) / .20) ** 2) * .55 if tie else 0; xx = (u - .5) * wd * (1 - pin) + s * wd * pin * .38
            z = z0 + (top - z0) * v; return (X + xx + .008 * math.sin(p * .5), back - .085 - push(z) + d * math.sin(p) + .010 * math.sin(p * .37 + s), z0 + (top - z0) * v)
        grid(name, group, m, 66, 24, f)
        if tie: tube('tie', 'curtain', mat('tie' + rod, rod, .5), [(X + s * .02, back - .13 - push(z0 + (top - z0) * .42), z0 + (top - z0) * .42), (X + s * w * .26, back - .15 - push(z0 + (top - z0) * .40), z0 + (top - z0) * .40), (X + s * w * .52, back - .06 - push(z0 + (top - z0) * .44), z0 + (top - z0) * .44)], .010)
def sheer(back, win, a=0., b=.46, color='fffaf0', waves=8):
    cx, ww, z0, z1 = win; sh = mat('sheer', color, .9); grid('sheer', 'curtain', sh, 60, 20, lambda u, v: (cx - ww / 2 + (a + u * (b - a)) * ww, back - .035 + .013 * math.sin(u * 2 * math.pi * waves) + .006 * math.sin(u * 23), z0 + .02 + (z1 + .07 - z0) * v)).name = 'sheer'
def sky(first, x, y, w, h, z=2.05):
    m = mat('sky', 'cfe6f5', 1, 'image', image=ART(first), emit=1.); o = grid('sky', 'sky', m, 1, 1, lambda u, v: (x + (u - .5) * w, y, z + (v - .5) * h)); o.visible_shadow = False; return o

# ---------------------------------------------------------------- 家具
def table(material, legm, desk, w=1.62, d=.64, y=-.52, th=.032, leg=.05, apron=True, bevel=.008, round_=False):
    if round_: lathe('top', 'near', material, [(0, 0), (d * .92, 0), (d * .97, .006), (d, th * .5), (d * .97, th - .003), (d * .95, th), (0, th)], (0, y, desk - th), 72).scale = (w / 2 / d, 1, 1)
    else: box('top', 'near', material, (0, y, desk - th / 2), (w, d, th), bevel, 3)
    if round_: return
    X, Y = w / 2 - .07, d / 2 - .06
    for x in (-X, X):
        for s in (-1, 1): box('leg', 'near', legm, (x, y + s * Y, (desk - th) / 2), (leg, leg, desk - th), .006)
    if apron:
        box('apr', 'near', legm, (0, y - Y - .01, desk - th - .038), (w - .18, .022, .075), .004)
        for x in (-X, X): box('aps', 'near', legm, (x, y, desk - th - .038), (.022, d - .16, .075), .004)
def chair(wood, cushion, seat=.437, back_h=.46, slats=3, w=.44):
    box('seat', 'near', wood, (0, .03, seat - .032), (w, .42, .028), .012, 3); soft('cush2', 'near', cushion, (0, .02, seat), (w - .02, .40, .05), .3, .004)
    for x in (-w / 2 + .03, w / 2 - .03):
        for y in (-.15, .21): box('cl', 'near', wood, (x, y, (seat - .037) / 2), (.034, .034, seat - .037), .008)
        box('cb', 'near', wood, (x, .225, seat - .037 + .02 + back_h / 2), (.032, .026, back_h + .06), .008, 2, (-.10, 0, 0))
    for i in range(slats): z = seat + .18 + i * (back_h - .20) / max(1, slats - 1); box('slat', 'near', wood, (0, .225 + (z - seat - .22) * .10, z), (w - .06, .016, .055), .007, 3, (-.10, 0, 0))
def shelf(group, x0, x1, y, d, levels, wood, backc=None, side=.022, top=None):
    """书架：y 是背板贴着的那面，朝 -Y 开口"""
    zt = top or levels[-1]
    for x in (x0, x1): box('sh', group, wood, (x, y - d / 2, zt / 2 + .012), (side, d, zt + .024), .004)
    if backc: box('shb', group, backc, ((x0 + x1) / 2, y - .006, zt / 2), (x1 - x0, .010, zt), 0)
    for z in levels: box('shz', group, wood, ((x0 + x1) / 2, y - d / 2, z), (x1 - x0, d, .022), .003)
def cylm(name, group, m, r, h, at, seg=28, rot=(0, 0, 0), bev=.003): b = min(bev, r * .4, h * .4); return lathe(name, group, m, [(0, 0), (r - b, 0), (r, b), (r, h - b), (r - b, h), (0, h)], at, seg, rot)
def ball(name, group, m, r, at, s=(1, 1, 1), n=12, seg=20, rot=(0, 0, 0)): o = lathe(name, group, m, [(math.sin(math.pi * i / n) * r, -math.cos(math.pi * i / n) * r) for i in range(n + 1)], at, seg, rot); o.scale = s; return o
def mug(group, m, at, r=.036, h=.085, handle=0., inner=None):
    x, y, z = at; lathe('mug', group, m, [(0, 0), (r * .86, 0), (r, .006), (r, h - .002), (r - .0015, h), (r - .004, h - .002), (r - .0045, .010), (0, .009)], at, 36)
    if inner: cylm('mugi', group, inner, r - .0045, .001, (x, y, z + h * .82))
    if handle is not None: a = handle; tube('mugh', group, m, [(x + (r - .002) * math.cos(a), y + (r - .002) * math.sin(a), z + h * .80), (x + (r + .022) * math.cos(a), y + (r + .022) * math.sin(a), z + h * .74), (x + (r + .024) * math.cos(a), y + (r + .024) * math.sin(a), z + h * .36), (x + (r - .002) * math.cos(a), y + (r - .002) * math.sin(a), z + h * .22)], .0045, 8)
def book_open(group, at, w=.15, d=.205, rz=0., cover='3f5f73', pages=.011):
    '摊开的书：两叠微微拱起的纸'
    x, y, z = at; Mw = M.Translation((x, y, z)) @ M.Rotation(rz, 4, 'Z'); cm = mat('book' + cover, cover, .7, 'weave'); pm = mat('pages', 'f1e9d8', .9)
    o = box('bcover', group, cm, (0, 0, .0015), (w * 2 + .012, d + .010, .003), .001, 1); o.matrix_world = Mw @ o.matrix_world if False else Mw @ M.Translation((0, 0, .0015))
    for s in (-1, 1): g = grid('bpage', group, pm, 14, 2, lambda u, v, s=s: (s * w * u, (v - .5) * d, .003 + pages * (1 - u * .35) * min(1, (u + .02) * 9) ** .5)); g.matrix_world = Mw
    return Mw
def frame(group, name, center, w, h, wall='back', col='b98c5c', fw=.022, mount=0.):
    '带画框的画'
    x, y, z = center; m = mat('frame' + col, col, .45, 'wood'); rz = FACE[wall][2]; Rz = M.Rotation(rz, 4, 'Z'); T_ = M.Translation(center)
    for dx, dz, sx, sz in ((0, h / 2 + fw / 2, w + fw * 2, fw), (0, -h / 2 - fw / 2, w + fw * 2, fw), (-w / 2 - fw / 2, 0, fw, h), (w / 2 + fw / 2, 0, fw, h)): o = box('fr', group, m, (0, 0, 0), (sx, .024, sz), .004); o.matrix_world = T_ @ Rz @ M.Translation((dx, -.012, dz))
    o = img(name, group, center, w, h, FACE[wall]); o.matrix_world = T_ @ Rz @ M.Translation((0, -.006, 0)); return o
def pendant(group, x, y, z, m, top, r=.16, h=.13, bulb='ffdf9e', emit=10.):
    tube('cord', group, mat('cord', '3a322c', .6), [(x, y, z + h), (x, y, (z + top) / 2), (x, y, top)], .003); lathe('shade', group, m, [(.018, h), (.022, h - .004), (r * .45, h * .72), (r * .86, h * .30), (r, 0), (r - .004, .0), (r * .84, h * .28), (r * .42, h * .68), (0, h * .9)], (x, y, z), 40); lathe('lbulb', 'glow', mat('lampb', bulb, .5, emit=emit), [(0, -.024), (.020, -.016), (.026, .004), (.018, .028), (0, .034)], (x, y, z + .02), 20)
def desklamp(m, x, y, desk, head=(.125, .032, .342), tilt=.22, brass='b08d4f'):
    'S 形台灯，返回灯泡位置'
    b = mat('brass' + brass, brass, .35); hx_, hy_, hz_ = head; lathe('lb', 'near', m, [(0, 0), (.072, 0), (.075, .006), (.068, .016), (.016, .022), (.0085, .03), (.0085, .05)], (x, y, desk), 40); s = 1 if hx_ > 0 else -1
    tube('ls', 'near', b, [(x, y, desk + .04), (x - .02 * s, y + .01, desk + .22), (x + .02 * s, y + .02, desk + .36), (x + .10 * s, y + .03, desk + .405)], .0062, 12)
    lathe('lsd', 'near', m, [(.018, .075), (.022, .070), (.036, .050), (.078, .0), (.0765, .0), (.034, .047), (.0, .062)], (x + hx_, y + hy_, desk + hz_), 44, (0, tilt * s, 0)); lathe('lbulb', 'glow', mat('lampb', 'ffdf9e', .5, emit=14.), [(0, -.018), (.016, -.012), (.022, .004), (.014, .024), (0, .028)], (x + hx_ + .003 * s, y + hy_, desk + hz_ + .020), 20); return (x + hx_ + .003 * s, y + hy_, desk + hz_ + .008)

# ---------------------------------------------------------------- 会拿起来的东西：颜色和光滑程度刷到顶点上
def as_prop(name, objs, glass=()):
    """objs / glass：在自己坐标里建好的物体（原点 = 底部中心）。glass 里的写 (物体, 颜色, 有多实)"""
    for o in objs: _paint(o); _regroup(o, 'prop:' + name)
    for o, col, a in glass: _paint(o, col, a); _regroup(o, 'prop:' + name + '_glass')
def _regroup(o, g):
    for k, v in GROUPS.items():
        if o in v: v.remove(o)
    GROUPS.setdefault(g, []).append(o)
def _paint(o, col=None, a=None):
    me = o.data; ma = me.materials[0] if me.materials else None; c = srgb(col)[:3] if col else tuple(_sock(bsdf(ma), 'Base Color').default_value)[:3]; g = a if a is not None else 1. if _sock(bsdf(ma), 'Emission Strength').default_value > 0 else max(0., min(.8, (.55 - _sock(bsdf(ma), 'Roughness').default_value) * 2.2))
    at = me.color_attributes.new('Col', 'FLOAT_COLOR', 'POINT'); at.data.foreach_set('color', [*c, 1.] * len(me.vertices))
    # 导出 GLB 时顶点色的第四个数会被丢掉，亮滑程度 / 玻璃有多实另外放在一层 UV 的 x 上
    for u in [u.name for u in me.uv_layers]: me.uv_layers.remove(me.uv_layers[u])
    uv = me.uv_layers.new(name='Gloss'); uv.data.foreach_set('uv', [g, 0.] * len(me.loops))
_sock = kit._sock

# ---------------------------------------------------------------- 打光
def area(name, loc, target, size, power, color, size_y=None, spread=None):
    l = bpy.data.lights.new(name, 'AREA'); l.shape = 'RECTANGLE'; l.size = size; l.size_y = size_y or size; l.energy = power; l.color = srgb(color)[:3]
    if spread: l.spread = spread
    o = bpy.data.objects.new(name, l); bpy.context.scene.collection.objects.link(o); o.location = loc; o.rotation_euler = (V(target) - V(loc)).to_track_quat('-Z', 'Y').to_euler(); o['light'] = 1; return o
def point(name, loc, power, color, r=.03):
    l = bpy.data.lights.new(name, 'POINT'); l.energy = power; l.color = srgb(color)[:3]; l.shadow_soft_size = r; o = bpy.data.objects.new(name, l); bpy.context.scene.collection.objects.link(o); o.location = loc; o['light'] = 1; return o
def sun(dirv, e, c, a=.015):
    l = bpy.data.lights.new('sun', 'SUN'); l.energy = e; l.color = srgb(c)[:3]; l.angle = a; o = bpy.data.objects.new('sun', l); bpy.context.scene.collection.objects.link(o); o.rotation_euler = V(dirv).to_track_quat('-Z', 'Y').to_euler(); o['light'] = 1
def begin(mode, skyname, amb):
    '换时段之前：清掉旧灯、换窗外的天、设环境光'
    sc = bpy.context.scene
    for n in kit._mats['sky'].node_tree.nodes:
        if n.type == 'TEX_IMAGE': n.image = bpy.data.images.load(ART(f'{skyname}_' + ('night' if mode == 'late' else mode)), check_existing=True)
    for o in [o for o in bpy.data.objects if o.get('light')]: bpy.data.objects.remove(o)
    w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True; bg = next((n for n in w.node_tree.nodes if n.type == 'BACKGROUND'), None); bg.inputs[0].default_value = srgb(amb[mode][0]); bg.inputs[1].default_value = amb[mode][1]
def winlight(back, win, power, color): cx, ww, z0, z1 = win; area('win', (cx, back + .20, (z0 + z1) / 2), (cx + .25, back - 3, .5), ww, power, color, z1 - z0)
def glow(name, **k):
    '发光材质在各时段的强度：glow("lampb", day=.8, dusk=12, …) 返回按时段设置的函数'
    def f(mode):
        if name in kit._mats: _sock(bsdf(kit._mats[name]), 'Emission Strength').default_value = k[mode]
    return f

# ---------------------------------------------------------------- 页面里不靠贴图的颜色：在苏晚那套上改
def looks(**over):
    base = dict(
        day=dict(bulb=['#ffe9c4', .95], lampbulb=['#f6ead2', .9], oven=['#3a231a', .8], sheer=['#ffffff', .42], glow=['#ffdca0', .12], lampGlow=['#ffe0b0', 0], dust=['#fff3d8', .55], shaft=['#fff0cc', .16], steam=['#ffffff', .10], lit=['#fff8ee', 1.0], shade=['#d6cbc2', .92], dir=[-.6, .7, .5]),
        dusk=dict(bulb=['#ffe2a8', 1], lampbulb=['#fff0cc', 1], oven=['#ff9a50', .55], sheer=['#ffd0a4', .40], glow=['#ffb765', .42], lampGlow=['#ffc27a', .34], dust=['#ffcf96', .60], shaft=['#ffab6a', .20], steam=['#ffe2c4', .12], lit=['#ffd9b0', 1.0], shade=['#b48c7c', .86], dir=[-.7, .6, .5]),
        night=dict(bulb=['#ffe6b4', 1], lampbulb=['#fff3d6', 1], oven=['#ff9440', .9], sheer=['#5d74b8', .30], glow=['#ffb052', .60], lampGlow=['#ffc075', .62], dust=['#ffcf96', .10], shaft=['#8fa8ee', .03], steam=['#ffd9b0', .13], lit=['#ffdcb4', 1.06], shade=['#b0968a', .90], dir=[-.8, .6, .5]),
        late=dict(bulb=['#ffe6b4', 1], lampbulb=['#3b3430', .6], oven=['#3a231a', .3], sheer=['#7f98dc', .34], glow=['#ffb052', .72], lampGlow=['#ffc075', 0], dust=['#a9bff5', .14], shaft=['#8fa8ee', .10], steam=['#c8d2f0', .08], lit=['#d2c2c8', .84], shade=['#7e7a98', .80], dir=[.5, .7, .3]))
    for mode, d in over.items(): base[mode].update(d)
    return base
def views(half=((-.08, 1.17, 1.98), (.03, .995, 0)), close=((-.04, 1.15, 1.25), (0, 1.07, 0)), full=((-.25, 1.34, 3.25), (.04, .98, -.1))): return {k: dict(pos=list(p), target=list(t)) for k, (p, t) in (('closeup', close), ('half', half), ('full', full))}

def info_of(room, g3, P):
    """页面要的说明。room 是房间脚本的 globals()：WINS [(中心x, 宽, 下沿, 上沿)]、LAMPS [(x,y,z[,光晕])]、
    SUN 光柱方向、HABITS、LIGHT（打在她身上的光）、FIRE (x,y,z,宽,高)、STEAMS、CAT"""
    r = room.get; Y_ = room['WALL_Y']; one = lambda p: g3(p[:3]) + list(p[3:])
    d = dict(bulbs=[one(tuple(p)) for p in P], lamps=[one(l) for l in room['LAMPS']], windows=[[round(x, 4), round((a + b) / 2, 4), -Y_, w, round(b - a, 4)] for x, w, a, b in room['WINS']], desk=room['DESK'], deskEdge=r('EDGE', .20), sun=r('SUN', [.40, -.46, 1]), view=r('VIEW') or views(), looks=room['LOOKS'], habits=room['HABITS'])
    if r('SKIN'): d['skin'] = room['SKIN']
    if r('SLEEVE'): d['sleeve'] = room['SLEEVE']
    if r('SKIRT'): d['skirt'] = room['SKIRT']          # 裙摆收到桌子底下，不铺在桌面上；给成 [前片, 侧片, 后片] 的角度时，裙子还换成坐着的形状（页面的 _sitSkirt）
    if r('CURTAIN_TOP'): d['curtainTop'] = room['CURTAIN_TOP']
    if r('LIGHT'): d['light'] = room['LIGHT']
    if r('FIRE'): d['fire'] = one(room['FIRE'])
    if r('STEAMS'): d['steams'] = [one(s) for s in room['STEAMS']]
    if r('CAT'): d['cat'] = g3(room['CAT']) + [room['CAT_YAW']]
    if r('BOUNDS'): d['bounds'] = room['BOUNDS']
    if r('CHAIR'): d['chair'] = room['CHAIR']
    if r('TOUCH'): d['touch'] = room['TOUCH']
    if r('DECOR'): d['decor'] = room['DECOR']
    return d

def spines(group, x0, x1, y, z, hmin=.17, hmax=.26, depth=.17, colors=None, axis='x', lean=.08, seed=0, gild=.55):
    """书架上的一排书，只做书脊和上沿：远处看不到侧面，省下贴图面积给书脊。
    axis='x' 书脊朝 -Y；'yl' 靠左墙的书架，书脊朝 +X（x0,x1 是 y 的范围，y 是书脊所在的 x）"""
    q = random.Random(seed + int(abs(x0 * 971) + abs(z * 337))); x = x0; colors = colors or BOOK_COLORS; W = (lambda u, d, h: (u, y + d, h)) if axis == 'x' else (lambda u, d, h: (y - d, u, h)) if axis == 'yl' else (lambda u, d, h: (y + d, u, h)); flip = axis == 'yl'
    while x < x1 - .012:
        if q.random() < .045 and x1 - x > .16:          # 偶尔空一块、横着放两本
            n = q.randint(2, 4); zz = z
            for _ in range(n): c = q.choice(colors); t = q.uniform(.018, .034); w = q.uniform(.13, .16); m = mat('book' + c, c, .75, 'weave'); P_ = [W(x + .004, 0, zz), W(x + w, 0, zz), W(x + w, 0, zz + t), W(x + .004, 0, zz + t), W(x + w, depth, zz + t), W(x + .004, depth, zz + t)]; _faces('spn', group, m, P_, ((0, 1, 2, 3), (3, 2, 4, 5))); zz += t + .001
            x += w + .006; continue
        w = q.uniform(.015, .040); h = q.uniform(hmin, hmax); d0 = q.uniform(0, .010); k = 0.
        if x + w > x1: break
        if q.random() < lean: k = q.uniform(.03, .06); x += k * .5
        c = q.choice(colors); m = mat('book' + c, c, .75, 'weave'); r = min(.005, w * .22); us = (0, .18, .5, .82, 1); ds = (r, r * .25, 0, r * .25, r); zs = (0, 1)
        P_ = [W(x + w * u + k * v, d0 + d, z + h * v) for v in zs for u, d in zip(us, ds)]; F_ = [(i, i + 1, i + 6, i + 5) for i in range(4)]; P_ += [W(x + k, depth, z + h * .985), W(x + w + k, depth, z + h * .985)]; F_ += [(5, 6, 7, 8, 9, 11, 10)]; _faces('spn', group, m, P_, F_)
        def band(v0, v1, name, col, e=.0006): _faces('spb', group, mat(name, col, .5), [W(x + w * u + k * v, d0 + d - e, z + h * v) for v in (v0, v1) for u, d in zip(us, ds)], [(i, i + 1, i + 6, i + 5) for i in range(4)])
        if q.random() < gild:
            g = ('gold_', 'd9b86a') if q.random() < .6 else ('labw', 'f1e8d2'); band(.72, .86, *g)
            if q.random() < .5: band(.12, .15, *g); band(.90, .915, *g)
        x += w + q.uniform(.0003, .002) + (k if k else 0)
def _faces(name, group, m, P_, F_):
    me = bpy.data.meshes.new(name); me.from_pydata([tuple(p) for p in P_], [], [tuple(f) for f in F_]); me.update(); o = add(name, me, group, m, smooth=False)
    # 面朝外：书脊朝开口那边
    return o

def face_viewer(cam=(0, -2.6, 1.45)):
    """单层的面片如果整个背对着镜头（在应用里会看不见、烘出来是黑的），翻过来。build() 最后调用"""
    import bmesh
    bpy.context.view_layer.update(); cam = V(cam); n_ = 0
    for o in [o for o in bpy.context.scene.objects if o.type == 'MESH' and not o.name.startswith('sky')]:
        bm = bmesh.new(); bm.from_mesh(o.data)
        if any(e.is_boundary for e in bm.edges):
            W = o.matrix_world; N = W.to_3x3().inverted_safe().transposed(); f = b = 0.
            for q in bm.faces:
                d = (N @ q.normal).normalized().dot((cam - W @ q.calc_center_median()).normalized()) * q.calc_area()
                if d > 0: f += d
                else: b -= d
            if f < .1 * b: bmesh.ops.reverse_faces(bm, faces=bm.faces[:]); bm.to_mesh(o.data); n_ += 1
        bm.free()
    print('翻过来的面片', n_)
