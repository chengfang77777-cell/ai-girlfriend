"""蕾姆在宅邸厨房：石墙木梁、铸铁炉灶、一排铜锅、蓝白瓷砖，窗外是菜园。她站在大木台后面揉面。"""
from common import *
import common
ROOM_ID = 'rem'; WALL_Y, LEFT, RIGHT, TOP, DESK = 2.15, -2.70, 2.70, 2.95, .950
WINS = [(-.98, 1.34, 1.18, 2.42)]; WIN = WINS[0]; SUN = [.42, -.52, 1]; BED_X = .30; SIZE = {'art': 2048}; CURTAIN_TOP = 2.51; SKIN = [.95, .875, .85]
RX = 1.16; FIRE = (RX - .30, WALL_Y - .69, .455, .22, .17)
BOUNDS = [-2.7, 2.7, 2.95, 2.85]          # 左墙、右墙、天花板、屋子朝镜头这边到哪（glTF 坐标）：镜头不许看到这外面
LAMPS = [(-.640, -.600, DESK + .165, .50), (.10, .85, 2.10, .60), (RX - .30, WALL_Y - .74, .54, .55)]
VIEW = views(((-.08, 1.53, 1.98), (.03, 1.345, 0)), ((-.04, 1.50, 1.25), (0, 1.42, 0)), ((-.25, 1.62, 3.25), (.04, 1.26, -.1)))
HABITS = dict(day={'sit_knead': 6, 'sit_stir': 5, 'sit_sip': 2, 'sit_window': 2, 'sit_dream': 2, 'sit_stretch': 1}, dusk={'sit_stir': 5, 'sit_knead': 3, 'sit_dream': 3, 'sit_window': 3, 'sit_sip': 2}, night={'sit_stir': 5, 'sit_dream': 4, 'sit_sip': 4, 'sit_stretch': 1, 'sit_yawn': 1}, late={'sit_dream': 4, 'sit_stir': 2, 'sit_sip': 4, 'sit_stretch': 1, 'sit_yawn': 3})
LIGHT = dict(day=dict(ambient=['#f4f4f8', .92], key=['#fff6e6', 1.74, [-1.2, 1.9, 2.6]], rim=['#fff0d0', .90, [-1.0, 1.4, -1.8]]), night=dict(ambient=['#c4b4bc', .65], key=['#ffd4a6', 1.70, [-1.8, 1.4, 2.0]], rim=['#ff9850', .90, [1.2, .6, -1.6]]), late=dict(rim=['#8fa4ff', .95, [-1.0, 1.5, -1.7]], key=['#f4c8a4', 1.12, [-1.7, 1.2, 2.0]]))
LOOKS = looks(day=dict(dir=[-.6, .7, .5], oven=['#ff8a3c', .9], fire=['#ffb060', .60], lampGlow=['#ffc48a', .10]), dusk=dict(oven=['#ff8030', 1], fire=['#ffa850', .85], lampGlow=['#ffb868', .32]), night=dict(oven=['#ff7a28', 1], fire=['#ffa24a', 1.], lampGlow=['#ffb868', .50]), late=dict(oven=['#ff6a20', .8], fire=['#ff8c3c', .55], lampGlow=['#ffb060', .34], lampbulb=['#ffe0ac', 1], dir=[-.7, .5, .5], lit=['#f2cca4', .74], shade=['#84748a', .64]))
STEAMS = [(RX + .20, WALL_Y - .36, 1.30, 1.7), (RX - .28, WALL_Y - .34, 1.20, 1.2)]
EDGE = .185; SKIRT = True; NEAR_BOOST = 2.2
SPOT = {'dough': (0, -.415), 'bowl': (-.330, -.480), 'cup': (.150, -.480), 'hoop': (.385, -.440)}
CAMS = {'v': ((-.08, -1.98, 1.53), (.03, 0, 1.345)), 'l': ((.9, -1.5, 1.7), (-1.4, 1.5, 1.3)), 'r': ((-.9, -1.4, 1.65), (1.5, 1.6, 1.2)), 'd': ((.1, -1.45, 1.65), (0, -.45, 1.0)), 'p': ((-.1, -1.25, 1.40), (0, -.5, 1.02)), 'z': ((-.1, 0, 1.4), (RX, WALL_Y, 1.1))}

def shell():
    tiles(LEFT, RIGHT, WALL_Y, 'c98f6c', 'b87c5a', .30); walls(LEFT, RIGHT, WALL_Y, TOP, 'f1e8d6', 'e4d8c2', 'cbb795', WINS, 'f3ead8', side=('ece2d0', 'dfd3be'), crown=False, scale=.9); window(WALL_Y, WIN, 'e9dcc4', 2, (.5,), fw=.06)
    bm = mat('beam', '6f4c34', .7, 'wood', '573a27', scale=.8)
    for x in (-1.75, -.45, .85, 2.15): box('beam', 'shell', bm, (x, (WALL_Y - 2.4) / 2, TOP - .09), (.17, WALL_Y + 2.5, .18), .014, 3)
    box('beam', 'shell', bm, (0, WALL_Y - .08, TOP - .23), (RIGHT - LEFT, .16, .14), .014, 3)
    # 蓝白瓷砖墙裙：水槽后面和灶台后面
    a = WIN[0] - WIN[1] / 2 - .24; b = RIGHT - .02; n = round((b - a) / .44); w = (b - a) / n; tm = None
    for i in range(n):
        x = a + (i + .5) * w; hi = 1.58 if x - w / 2 > WIN[0] + WIN[1] / 2 + .06 else 1.14; rows = 2 if hi > 1.3 else 1
        for r_ in range(rows): img('rk_tile', 'shell', (x, WALL_Y - .004, .92 + .165 + r_ * .33), w, .33)
        box('tcap', 'shell', mat('tcap', '4a6aa8', .35), (x, WALL_Y - .008, .92 + rows * .33 + .010), (w, .016, .020), .004, 1)
    # 角落裸露的石块
    st = [mat('stone%d' % i, c, .95, 'speck', d, scale=2) for i, (c, d) in enumerate((('b9ab98', '9f917f'), ('a89a88', '8f8170'), ('c6b9a4', 'aa9d8a')))]
    for i, (x, z, w, h) in enumerate(((2.52, .18, .30, .20), (2.60, .42, .22, .22), (2.46, .66, .36, .20), (2.62, .88, .16, .18), (-2.58, .16, .26, .20), (-2.50, .38, .40, .20), (-2.61, .62, .18, .22), (-2.54, 2.30, .30, .20), (-2.62, 2.08, .18, .20), (2.56, 2.36, .28, .20), (2.62, 2.14, .16, .20))): box('stn', 'shell', st[i % 3], (x, WALL_Y - .010, z), (w, .040, h), .018, 3)

COPPER = 'd98d5e'
def pan(g, x, y, z, r, h, handle, rz=0., lid=False, m=None, rot=0.):
    '铜锅：handle=(长度) 单柄 / 0 双耳'
    c = m or mat('copper', COPPER, .24); ir = mat('iron', '37322f', .55); tin = mat('tin', 'cfc6bc', .35); T = M.Translation((x, y, z)) @ M.Rotation(rz, 4, 'Z') @ M.Rotation(rot, 4, 'X'); out = [lathe('pan', g, c, [(0, 0), (r * .92, 0), (r * .98, r * .06), (r, h), (r * 1.03, h + .003), (r * .97, h)], (0, 0, 0), 44), lathe('pani', g, tin, [(r * .965, h), (r * .95, r * .08), (0, r * .05)], (0, 0, 0), 44)]
    if handle: out += [tube('panh', g, ir, [(r * .98, 0, h * .78), (r + handle * .5, 0, h * .92), (r + handle, 0, h * .98)], .0085, 10), tube('panr', g, ir, [(r + handle + .020 * math.cos(q) + .012, .013 * math.sin(q), h * .98) for q in (i * math.pi / 5 for i in range(10))], .0036, 6, True, 4)]
    else: out += [tube('pane', g, ir, [(s * r * .99, -.035, h * .72), (s * (r + .030), -.030, h * .80), (s * (r + .030), .030, h * .80), (s * r * .99, .035, h * .72)], .006, 8) for s in (-1, 1)]
    if lid: out += [lathe('panl', g, c, [(0, h + .034), (r * .5, h + .028), (r * .9, h + .010), (r * 1.02, h + .004), (r * 1.02, h)], (0, 0, 0), 44), ball('pank', g, ir, .014, (0, 0, h + .046))]
    for o in out: o.matrix_world = T @ M.Translation(o.location) @ M.Diagonal((*o.scale, 1))
    return out
def herb(g, x, y, z, c, L_=.26, n=16, seed=1):
    '倒挂着的一把香草'
    q = random.Random(seed); m = mat('herb' + c, c, .8, 'speck', scale=6); st = mat('hst', '8a7a50', .9); tube('hstr', g, mat('string', 'd9c7a0', .9), [(x, y, z + .10), (x, y, z + .05), (x, y, z)], .002, 5)
    for i in range(n):
        a = i * 2.4; r = .055 * ((i + 1) / n) ** .5; e = V((x + r * math.cos(a), y + r * math.sin(a), z - L_ * q.uniform(.8, 1.05))); tube('hs', g, st, [(x, y, z), (x + r * .3 * math.cos(a), y + r * .3 * math.sin(a), z - L_ * .4), e], .0014, 4)
        for j in range(5): k = .40 + .15 * j; p = V((x, y, z)).lerp(e, k); ball('hl', g, m, .012, p + V((q.uniform(-.014, .014), q.uniform(-.014, .014), 0)), (.8, .5, 1.3), 5, 7, (q.uniform(-1, 1), q.uniform(-1, 1), a))
    cylm('htie', g, mat('string', 'd9c7a0'), .012, .012, (x, y, z - .035), 12)

def back():
    wd = mat('cab', '7e97b4', .55, 'wood', '728aa7', scale=.7); wd2 = mat('cab2', '8fa7c2', .55); br = mat('brass', 'c79c54', .3); st = mat('slab', 'd8d0c2', .45, 'speck', 'c2b8a8', scale=2); ir = mat('iron', '37322f', .55); oak = mat('oak', 'a8784e', .55, 'wood', '8f6440', scale=.9); cer = mat('cer', 'f6f0e4', .25); blu = mat('blu', '4a6aa8', .3); P = []
    # ---- 左后：窗下的石水槽台 ----
    x0, x1 = -2.68, .30; c = (x0 + x1) / 2; box('cab', 'back', wd, (c, WALL_Y - .29, .44), (x1 - x0, .56, .84), .006); box('slab', 'back', st, (c, WALL_Y - .30, .895), (x1 - x0 + .02, .62, .05), .012, 3); n = 5
    for i in range(n): w = (x1 - x0) / n; x = x0 + (i + .5) * w; box('cd', 'back', wd2, (x, WALL_Y - .576, .37), (w - .05, .016, .56), .006); box('cdi', 'back', wd, (x, WALL_Y - .586, .37), (w - .17, .008, .44), .004); box('cdw', 'back', wd2, (x, WALL_Y - .576, .755), (w - .05, .016, .15), .006); ball('ck', 'back', br, .012, (x, WALL_Y - .592, .755)); ball('ck', 'back', br, .012, (x + w * .34 * (1 if i % 2 else -1), WALL_Y - .592, .50))
    sx = WIN[0]; box('sink', 'back', cer, (sx, WALL_Y - .33, .875), (.62, .44, .10), .02, 4); box('sinki', 'back', mat('sinkd', 'c9c4b8', .4), (sx, WALL_Y - .33, .9262), (.53, .35, .002), .03, 4); tube('tap', 'back', br, [(sx, WALL_Y - .06, .92), (sx, WALL_Y - .06, 1.08), (sx, WALL_Y - .10, 1.14), (sx, WALL_Y - .20, 1.13), (sx, WALL_Y - .23, 1.06)], .011, 12); [tube('taph', 'back', br, [(sx + s * .06, WALL_Y - .06, .92), (sx + s * .06, WALL_Y - .06, .96), (sx + s * .10, WALL_Y - .07, .975)], .008, 8) for s in (-1, 1)]
    # 台面：盘子架、陶罐、面包篮
    for i in range(6): lathe('pl', 'back', cer if i % 2 else mat('cerb', 'dfe8f4', .25), [(0, 0), (.055, 0), (.095, .010), (.098, .013), (.055, .005), (0, .005)], (-.18 + i * .030, WALL_Y - .22, 1.02), 40, (0, -math.pi / 2 + .12, 0))
    box('rk', 'back', oak, (-.10, WALL_Y - .22, .930), (.26, .14, .018), .004); [tube('rkp', 'back', oak, [(-.215 + i * .030, WALL_Y - .22 + s * .05, .935), (-.212 + i * .030, WALL_Y - .22 + s * .05, .98), (-.209 + i * .030, WALL_Y - .22 + s * .05, 1.03)], .0035, 6) for i in range(8) for s in (-1, 1)]
    for x, r, h, col, band in ((-1.92, .075, .19, 'e9dcc4', 1), (-2.12, .062, .15, 'd8c8ae', 0), (-2.30, .080, .23, 'e9dcc4', 1)): lathe('jr', 'back', mat('jr' + col, col, .4, 'speck'), [(0, 0), (r * .8, 0), (r, h * .3), (r, h * .7), (r * .72, h * .94), (r * .76, h), (0, h)], (x, WALL_Y - .24, .92), 40); (lathe('jrb', 'back', blu, [(r * 1.003, h * .40), (r * 1.003, h * .50)], (x, WALL_Y - .24, .92), 40) if band else None); lathe('jrl', 'back', oak, [(0, h), (r * .70, h), (r * .70, h + .016), (.014, h + .02), (.014, h + .034), (0, h + .036)], (x, WALL_Y - .24, .92), 32)
    # 窗台的香草盆、窗上半截短帘
    for i, (dx, c_) in enumerate(((-.50, '6f9a58'), (-.22, '86b068'), (.24, '5f8a52'), (.50, '9cc07c'))):
        px, py, pz = WIN[0] + dx, WALL_Y - .10, WIN[2]; lathe('hp', 'back', mat('terra', 'c97f5a', .8, 'speck', 'b46c48', scale=3), [(0, 0), (.036, 0), (.047, .070), (.052, .072), (.052, .088), (.046, .088), (.042, .075), (0, .075)], (px, py, pz), 30); q = random.Random(i); m = mat('hbl' + c_, c_, .6, 'speck', scale=8)
        for j in range(46): a = j * 2.4; r = .055 * ((j + .5) / 46) ** .5; ball('hb', 'back', m, .013, (px + r * math.cos(a), py + r * math.sin(a), pz + .085 + .085 * q.random() * (1.3 - r / .055)), (1, .8, .55), 5, 7, (q.uniform(-.8, .8), q.uniform(-.8, .8), a))
    # ---- 右后：铸铁炉灶 ----
    y = WALL_Y - .34; rw = 1.42; box('rng', 'back', ir, (RX, y, .47), (rw, .64, .82), .012, 3); box('rngt', 'back', mat('iron2', '453f3b', .4), (RX, y, .905), (rw + .06, .70, .045), .010, 3); box('rngk', 'back', ir, (RX, y, .04), (rw - .08, .56, .08), .004)
    for i, (dx, w, z, h) in enumerate(((-.30, .40, .54, .26), (-.30, .40, .24, .20), (.32, .60, .42, .56))):
        if i: box('rd', 'back', mat('iron2', '453f3b'), (RX + dx, y - .332, z), (w, .030, h), .012, 3); box('rdi', 'back', ir, (RX + dx, y - .350, z), (w - .09, .010, h - .09), .008, 2); tube('rdh', 'back', br, [(RX + dx - w * .36, y - .350, z + h * .36), (RX + dx - w * .36, y - .385, z + h * .36), (RX + dx + w * .36, y - .385, z + h * .36), (RX + dx + w * .36, y - .350, z + h * .36)], .007, 8, res=3)
        else:           # 炉膛：敞着的炉门，里面是火
            X = RX + dx; [box('rf', 'back', mat('iron2', '453f3b'), (X + ax * w / 2, y - .335, z + az * h / 2), (sx_, .036, sz_), .008, 2) for ax, az, sx_, sz_ in ((-1, 0, .045, h + .045), (1, 0, .045, h + .045), (0, 1, w, .045), (0, -1, w, .045))]; box('rfi', 'back', mat('soot', '1f1814', .95), (X, y - .3215, z), (w, .004, h), 0, 1); [tube('rfg', 'back', ir, [(X - w * .4 + j * w * .16, y - .352, z - h * .42), (X - w * .4 + j * w * .16, y - .362, z - h * .28), (X - w * .4 + j * w * .16, y - .352, z - h * .14)], .006, 6) for j in range(6)]
            for j in range(26): ball('ovin', 'glow', mat('ovin', 'ff6a20', .9, emit=1.), .013, (X + (j / 25 - .5) * .32, y - .336 - .008 * (j % 2), z - h * .40 + .010 * (j % 3)), (1.3, .7, .8), 6, 8)
    [lathe('rgk', 'back', br, [(0, 0), (.017, 0), (.015, .018), (0, .020)], (RX - .60 + i * .24, y - .350, .835), 18, (math.pi / 2, 0, 0)) for i in range(6)]; tube('rail', 'back', br, [(RX - .70, y - .40, .875), (RX, y - .41, .875), (RX + .70, y - .40, .875)], .009, 10); box('tw', 'back', mat('towel', 'f3ede0', .95, 'weave', 'e4dccb'), (RX + .52, y - .418, .74), (.20, .012, .28), .005, 2); [box('tws', 'back', blu, (RX + .52, y - .4248, .64 + i * .022), (.20, .002, .008), 0, 1) for i in range(2)]
    for dx, dy, r in ((-.42, -.05, .11), (-.05, -.05, .11), (.36, -.05, .13)): lathe('hob', 'back', ir, [(0, .001), (r, .001), (r + .012, 0)], (RX + dx, y + dy, .928), 36)
    pan('back', RX + .20, y - .02, .930, .150, .200, 0, .2, True); pan('back', RX - .28, y + .02, .930, .105, .120, .20, math.pi * .86, False); lathe('sp', 'back', mat('soup', 'e9b768', .5), [(0, 0), (.098, 0)], (RX - .28, y + .02, 1.022), 32)
    kx, kt = RX + .55, mat('kett', '4a6aa8', .25); lathe('kt', 'back', kt, [(0, 0), (.085, 0), (.098, .025), (.092, .080), (.060, .118), (.040, .124), (0, .134)], (kx, y, .930), 40); ball('ktk', 'back', br, .012, (kx, y, 1.074)); tube('kts', 'back', kt, [(kx - .080, y, .975), (kx - .130, y, 1.010), (kx - .152, y, 1.055)], .013, 12); tube('kth', 'back', oak, [(kx - .075, y, 1.030), (kx - .070, y, 1.150), (kx + .070, y, 1.150), (kx + .075, y, 1.030)], .008, 10)
    # 烟罩：灰泥的，木梁压边
    pl = mat('plas', 'f3ead8', .9, 'speck', 'e2d6c0', scale=1.4); hz0, hz1 = 1.86, 2.95
    common._faces('hood', 'back', pl, [(RX - .82, WALL_Y, hz0), (RX + .82, WALL_Y, hz0), (RX + .82, WALL_Y - .62, hz0), (RX - .82, WALL_Y - .62, hz0), (RX - .42, WALL_Y, hz1), (RX + .42, WALL_Y, hz1), (RX + .42, WALL_Y - .30, hz1), (RX - .42, WALL_Y - .30, hz1)], [(0, 1, 2, 3), (3, 2, 6, 7), (0, 3, 7, 4), (1, 5, 6, 2)]); box('hdb', 'back', mat('beam', '6f4c34'), (RX, WALL_Y - .33, hz0), (1.74, .68, .10), .014, 3); box('hsh', 'back', mat('beam', '6f4c34'), (RX, WALL_Y - .665, hz0 + .065), (1.70, .10, .026), .006, 2)
    for i, (dx, r) in enumerate(((-.66, .050), (-.52, .042), (.50, .046), (.66, .054))): lathe('dp', 'back', cer if i % 2 else mat('cerb', 'dfe8f4'), [(0, 0), (r * .55, 0), (r, .010), (r * 1.02, .013), (r * .55, .005), (0, .005)], (RX + dx, WALL_Y - .655, hz0 + .078 + r), 32, (math.pi / 2 - .20, 0, 0)); lathe('dpb', 'back', blu, [(r * .70, .0072), (r * .82, .0095)], (RX + dx, WALL_Y - .655, hz0 + .078 + r), 32, (math.pi / 2 - .20, 0, 0))
    # 炉灶上方挂勺子
    tube('ur', 'back', br, [(RX - .55, WALL_Y - .045, 1.60), (RX, WALL_Y - .045, 1.60), (RX + .55, WALL_Y - .045, 1.60)], .006, 8)
    for i, k in enumerate(('l', 's', 'f', 'l', 'w', 's')):
        x = RX - .45 + i * .18; m = ir if i % 2 else mat('copper', COPPER, .24); tube('uh', 'back', m, [(x, WALL_Y - .05, 1.61), (x, WALL_Y - .055, 1.48), (x, WALL_Y - .055, 1.34)], .0045, 6)
        if k == 'l': ball('ub', 'back', m, .034, (x, WALL_Y - .070, 1.315), (1, .8, .7), 10, 18)
        elif k == 's': lathe('ub', 'back', m, [(0, 0), (.042, 0), (.044, .004), (0, .005)], (x, WALL_Y - .055, 1.305), 28, (math.pi / 2, 0, 0))
        elif k == 'f': [tube('uf', 'back', m, [(x, WALL_Y - .055, 1.34), (x + s * .012, WALL_Y - .055, 1.32), (x + s * .012, WALL_Y - .055, 1.26)], .0028, 5) for s in (-1, 0, 1)]
        else: box('ub', 'back', m, (x, WALL_Y - .055, 1.30), (.06, .004, .09), .012, 2)
    # ---- 吊着的铜锅架 ----
    ry, rz_ = .95, 2.15; tube('pr', 'back', ir, [(-.92, ry, rz_), (.05, ry, rz_), (1.02, ry, rz_)], .010, 10); [tube('prc', 'back', ir, [(x, ry, rz_), (x, ry, (rz_ + TOP) / 2), (x, ry, TOP - .10)], .0045, 6) for x in (-.72, .82)]
    for i, (x, r, h, L_) in enumerate(((-.78, .105, .055, .16), (-.50, .085, .075, .15), (-.26, .070, .06, .13), (.40, .078, .065, .14), (.64, .100, .055, .17), (.90, .120, .05, .18))): Z0 = rz_ - .055; tube('hk', 'back', ir, [(x, ry, rz_ + .012), (x + .012, ry, rz_ - .02), (x, ry, rz_ - .05)], .003, 5); os_ = pan('back', 0, 0, 0, r, h, L_); T = M.Translation((x, ry - .0, Z0)) @ M.Rotation(-math.pi / 2 + (-.35, .25, -.2, .3, -.3, .2)[i], 4, 'Z') @ M.Rotation(-math.pi / 2, 4, 'Y') @ M.Translation((-(r + L_ + .02), 0, -h * .98)); [setattr(o, 'matrix_world', T @ o.matrix_world) for o in os_]
    herb('back', -1.66, 1.70, 2.34, '8fa86a', .30, 18, 3); herb('back', -1.90, 1.78, 2.30, 'b79ac8', .28, 18, 5); herb('back', -.12, 1.86, 2.50, '7f9a5c', .27, 16, 8)
    for i in range(7): ball('gar', 'back', mat('garl', 'f3ead8', .7, 'speck', 'dccfb6'), .028, (.17 + .022 * (1 if i % 2 else -1), WALL_Y - .06, 2.30 - i * .052), (1, .9, .95), 8, 14); ball('gart', 'back', mat('string', 'd9c7a0'), .009, (.17 + .010 * (1 if i % 2 else -1), WALL_Y - .06, 2.33 - i * .052), (.6, .6, 2), 6, 8)
    # 吊灯：玻璃油灯
    lx, ly, lz, _ = LAMPS[1]; tube('lc', 'back', ir, [(lx, ly, lz + .13), (lx, ly, 2.5), (lx, ly, TOP - .1)], .004, 6); lathe('lt', 'back', ir, [(0, .15), (.020, .145), (.075, .10), (.085, .085), (.080, .082), (0, .09)], (lx, ly, lz), 32); lathe('lbs', 'back', ir, [(0, -.085), (.060, -.085), (.066, -.075), (.060, -.068), (0, -.068)], (lx, ly, lz), 32); [tube('lw', 'back', ir, [(lx + .072 * math.cos(a), ly + .072 * math.sin(a), lz - .075), (lx + .086 * math.cos(a), ly + .086 * math.sin(a), lz), (lx + .076 * math.cos(a), ly + .076 * math.sin(a), lz + .088)], .003, 5) for a in (i * math.pi / 2 + .5 for i in range(4))]; ball('lbulb', 'glow', mat('lampb', 'ffdf9c', .5, emit=8.), .030, (lx, ly, lz), (.8, .8, 1.35), 12, 18)
    # ---- 左墙：碗柜；右墙：流星锤（她的武器，擦得很亮）、菜单、相片 ----
    hx = LEFT + .19; [box('hu', 'back', oak, (hx, yy, 1.05), (.36, .035, 2.10), .005) for yy in (-.05, 1.15)]; [box('hu', 'back', oak, (hx, .55, z), (.36, 1.20, .03), .004) for z in (.06, .92, 1.32, 1.70, 2.08)]; [box('hud', 'back', wd, (LEFT + .375, .25 + i * .60, .49), (.02, .56, .80), .006) for i in range(2)]
    for z in (1.336, 1.716): [lathe('hp2', 'back', cer if (i + int(z * 9)) % 2 else mat('cerb', 'dfe8f4'), [(0, 0), (.060, 0), (.100, .010), (.103, .013), (.06, .005), (0, .005)], (LEFT + .07, .10 + i * .225, z + .105), 36, (0, math.pi / 2 - .15, 0)) for i in range(5)]; [lathe('hpb', 'back', blu, [(.070, .0074), (.082, .0090)], (LEFT + .07, .10 + i * .225, z + .105), 36, (0, math.pi / 2 - .15, 0)) for i in range(5)]
    for i in range(6): mug('back', cer if i % 2 else blu, (LEFT + .20, .08 + i * .19, .937), .036, .075, 0.)
    wx, wy, wz = RIGHT - .03, 1.02, 1.62; box('mb', 'back', mat('beam', '6f4c34'), (wx + .010, wy, wz + .16), (.03, .70, .09), .008, 2); sil = mat('steel', 'b9bec8', .2); ball('ms', 'back', sil, .095, (wx - .105, wy + .22, wz - .28), n=14, seg=24)
    for i in range(26): a = i * 2.39996; b = math.asin(1 - 2 * (i + .5) / 26); d = V((math.cos(a) * math.cos(b), math.sin(a) * math.cos(b), math.sin(b))); o = lathe('msp', 'back', sil, [(.012, 0), (0, .042)], (0, 0, 0), 10); o.matrix_world = M.Translation(V((wx - .105, wy + .22, wz - .28)) + d * .090) @ Z_.rotation_difference(d).to_matrix().to_4x4()
    ch = [(wx - .055, wy - .24 + .46 * t, wz + .14 - .10 * math.sin(math.pi * t) - (.32 * max(0, t - .8) / .2)) for t in (i / 22 for i in range(23))]
    for i, p in enumerate(ch): o = lathe('mch', 'back', sil, [(.0085, -.0026), (.0115, 0), (.0085, .0026), (.0060, 0), (.0085, -.0026)], (0, 0, 0), 14); o.matrix_world = M.Translation(p) @ M.Rotation(math.pi / 2 * (i % 2), 4, 'Y') @ M.Rotation(.5, 4, 'X') @ M.Diagonal((1, 1.5, 1, 1))
    tube('msh', 'back', mat('leath', '4a5a80', .7), [(wx - .055, wy - .26, wz + .15), (wx - .055, wy - .28, wz - .02), (wx - .055, wy - .28, wz - .22)], .013, 12); ball('msk', 'back', sil, .018, (wx - .055, wy - .28, wz - .235))
    img('rk_menu', 'back', (.275, WALL_Y - .022, 1.98) if False else (RIGHT - .012, .30, 1.62), .30, .385, FACE['right']); frame('back', 'rk_twins', (RIGHT - .02, -.18, 1.62), .30, .23, 'right', 'a8784e', .02)
    # 地上：面粉袋、木桶苹果
    sk = mat('sack', 'e6d8bc', .95, 'weave', 'd4c4a4', scale=1.6); soft('sk', 'back', sk, (2.36, 1.42, .24), (.40, .32, .48), .6, .014, 3); soft('skt', 'back', sk, (2.36, 1.42, .50), (.16, .14, .12), .5, .014, 6); lathe('bkt', 'back', oak, [(0, 0), (.15, 0), (.18, .28), (.184, .30), (.170, .30), (.15, .20), (0, .20)], (2.32, .72, 0), 32); [lathe('bkh', 'back', ir, [(.150 + .1 * z, z), (.153 + .1 * z, z + .01), (.152 + .1 * z, z + .024)], (2.32, .72, 0), 32) for z in (.05, .22)]
    ap = [mat('ap' + c_, c_, .35, 'speck', d_, scale=6) for c_, d_ in (('c8383a', 'e0704a'), ('d9a040', 'c86a3a'))]; [ball('app', 'back', ap[i % 3 == 0], .044, (2.32 + r * math.cos(a), .72 + r * math.sin(a), .27 + .03 * (i % 2)), (1, 1, .92), 10, 16) for i, (a, r) in enumerate((q * 1.05, .10 if q else 0) for q in range(7))]
    return P
Z_ = V((0, 0, 1))

def near():
    top = mat('isl', 'c49a6c', .55, 'wood', 'a87e52', scale=.6); wd = mat('cab', '7e97b4'); wd2 = mat('cab2', '8fa7c2'); br = mat('brass', 'c79c54'); fl = mat('flour', 'fdfaf2', .95); oak = mat('oak', 'a8784e'); cer = mat('cer', 'f6f0e4'); blu = mat('blu', '4a6aa8', .3); mar = mat('pastry', 'eeeae4', .3, 'speck', 'd4d0cc', scale=2)
    # 大木台：几条厚木板拼的台面，蓝灰色柜身
    for i in range(5): box('top', 'near', top, (0, -.20 - .070 - i * .1402, DESK - .025), (1.80, .1385, .050), .004, 2)
    box('body', 'near', wd, (0, -.56, (DESK - .05) / 2 + .03), (1.62, .52, DESK - .11), .006); box('kick', 'near', mat('kick', '4d5a6a', .7), (0, -.56, .035), (1.54, .46, .07), .004); box('trm', 'near', wd2, (0, -.826, DESK - .070), (1.66, .020, .038), .006, 2)
    for i in range(4): x = -.60 + i * .40; box('pn', 'near', wd2, (x, -.826, .42), (.36, .016, .70), .006); box('pni', 'near', wd, (x, -.836, .42), (.25, .010, .58), .006, 2)
    for s in (-1, 1): box('ped', 'near', wd2, (s * .82, -.56, .46), (.016, .46, .80), .006); box('leg2', 'near', wd2, (s * .80, -.80, .46), (.06, .06, .88), .008); 
    # 揉面的大理石板、撒开的面粉、擀面杖
    dx, dy = SPOT['dough']; box('slab', 'near', mar, (0, -.505, DESK + .0045), (.216, .330, .009), .004, 2); q = random.Random(7)
    def dust(cx, cy, r, z, seed):          # 撒开的一片面粉：边缘不规则，中间略厚
        k = [random.Random(seed * 9 + i).uniform(-1, 1) for i in range(5)]; R_ = lambda a: r * (1 + .16 * math.sin(3 * a + k[0] * 3) + .12 * math.sin(5 * a + k[1] * 3) + .08 * math.sin(9 * a + k[2] * 3) + .05 * math.sin(14 * a + k[3] * 3))
        grid('fl', 'near', fl, 56, 4, lambda u, v: (cx + v * R_(-u * 2 * math.pi) * math.cos(-u * 2 * math.pi), cy + 1.1 * v * R_(-u * 2 * math.pi) * math.sin(-u * 2 * math.pi), z + .0012 * (1 - v ** 3)))
    dust(dx, dy - .030, .074, DESK + .0092, 3); dust(dx - .058, -.625, .021, DESK + .0092, 5); dust(dx + .066, -.590, .014, DESK + .0092, 8); dust(.200, -.640, .026, DESK + .0002, 11); dust(-.165, -.650, .017, DESK + .0002, 14)
    tube('rp', 'near', oak, [(-.112, -.742, DESK + .023), (.01, -.728, DESK + .023), (.132, -.714, DESK + .023)], .0225, 20); [tube('rph', 'near', blu, [(a_, b_, DESK + .023), ((a_ + c_) / 2, (b_ + d_) / 2, DESK + .023), (c_, d_, DESK + .023)], .0088, 12) for a_, b_, c_, d_ in ((-.170, -.749, -.112, -.742), (.132, -.714, .190, -.707))]
    # 大搅拌碗：外蓝内白，里面是奶油
    bx, by = SPOT['bowl']; lathe('bw', 'near', blu, [(0, .001), (.042, .001), (.046, .006), (.044, .010), (.078, .040), (.098, .080), (.102, .094)], (bx, by, DESK), 56); lathe('bwr', 'near', cer, [(.102, .094), (.1035, .097), (.100, .098), (.093, .080), (.072, .040), (.040, .016), (0, .013)], (bx, by, DESK), 56); [lathe('bws', 'near', cer, [(r0, z), (r0 + .0012, z + .002), (r0 + .003, z + .005)], (bx, by, DESK), 56) for r0, z in ((.0862, .053), (.0925, .066))]
    cr = mat('creamb', 'fff3d8', .6); grid('cream', 'near', cr, 60, 14, lambda u, v: (bx + v * .0835 * math.cos(u * 2 * math.pi), by - v * .0835 * math.sin(u * 2 * math.pi), DESK + .052 + .0028 * math.sin(u * 2 * math.pi * 2 + v * 9) * v * (1 - v) * 3.4 + .004 * v ** 6))
    # 油灯（夜里就靠它）
    lx, ly = LAMPS[0][0], LAMPS[0][1]; lathe('ol', 'near', br, [(0, 0), (.052, 0), (.054, .005), (.030, .014), (.018, .022), (.040, .038), (.048, .060), (.036, .082), (.022, .092), (.030, .100), (.030, .106), (0, .106)], (lx, ly, DESK), 40); lathe('lbulb', 'glow', mat('lampg', 'ffd99a', .5, emit=4.), [(.024, .108), (.040, .140), (.046, .168), (.034, .205), (.024, .235), (.023, .262), (.020, .262), (0, .24)], (lx, ly, DESK), 36); tube('olk', 'near', br, [(lx + .030, ly, DESK + .100), (lx + .048, ly, DESK + .100), (lx + .052, ly, DESK + .100)], .003, 6); ball('olk2', 'near', br, .007, (lx + .056, ly, DESK + .100), (.5, 1, 1))
    # 鸡蛋碗、牛奶瓶、面粉罐、黄油
    ex, ey = -.500, -.745; bsk = mat('bsk', 'c79a62', .9, 'weave', 'a87c48', scale=2.4); lathe('eb', 'near', bsk, [(0, .002), (.050, .002), (.068, .030), (.072, .034), (.068, .036), (.050, .010), (0, .010)], (ex, ey, DESK), 40); [ball('egg', 'near', mat('egg%d' % (i % 2), ('f6e6d2', 'e6c4a0')[i % 2], .6), .0215, (ex + r * math.cos(a), ey + r * math.sin(a), DESK + .030 + (.016 if not r else 0)), (1, 1, 1.28), 10, 16, (.9, .4 * i, a)) for i, (a, r) in enumerate(((0, 0), (.4, .036), (1.66, .036), (2.92, .036), (4.18, .036), (5.4, .036)))]
    mx, my = -.700, -.420; lathe('mk', 'near', mat('mkb', 'fbf8f2', .12), [(0, 0), (.032, 0), (.034, .005), (.034, .090), (.020, .125), (.019, .150), (.022, .155), (.022, .162), (0, .162)], (mx, my, DESK), 36); lathe('mkl', 'near', blu, [(.0345, .035), (.0345, .070)], (mx, my, DESK), 36); lathe('mkc', 'near', mat('cork', 'c79a62', .9), [(0, .160), (.0165, .160), (.0180, .180), (0, .181)], (mx, my, DESK), 24)
    box('btd', 'near', cer, (.275, -.700, DESK + .005), (.150, .100, .010), .005, 3); box('bt', 'near', mat('butt', 'ffe08a', .4), (.268, -.700, DESK + .0265), (.085, .046, .032), .004, 3); box('bt', 'near', mat('butt', 'ffe08a'), (.326, -.702, DESK + .0125), (.010, .046, .030), .002, 2, (0, 1.2, 0)); tube('kn', 'near', mat('steel', 'b9bec8', .2), [(.232, -.742, DESK + .0125), (.275, -.748, DESK + .0125), (.320, -.752, DESK + .0125)], .0030, 6)
    # 针线篮：毛线、布、剪刀、小枕头
    nx, ny = .610, -.620; lathe('nb', 'near', bsk, [(0, .003), (.082, .003), (.104, .062), (.109, .070), (.110, .078), (.102, .078), (.098, .066), (.080, .012), (0, .012)], (nx, ny, DESK), 48); [lathe('nbr', 'near', bsk, [(r_, z_ - .004), (r_ + .004, z_), (r_, z_ + .004)], (nx, ny, DESK), 48) for r_, z_ in ((.090, .022), (.098, .044))]; tube('nbh', 'near', bsk, [(nx - .106, ny, DESK + .072), (nx - .090, ny + .01, DESK + .165), (nx, ny + .015, DESK + .205), (nx + .090, ny + .01, DESK + .165), (nx + .106, ny, DESK + .072)], .0058, 10)
    lining = mat('lin', 'e8eef8', .95, 'weave', 'd4deee'); grid('ln', 'near', lining, 72, 4, lambda u, v: (nx + (.100 + .016 * v) * math.cos(u * 2 * math.pi), ny + (.100 + .016 * v) * math.sin(u * 2 * math.pi), DESK + .080 - .026 * v + .004 * math.sin(u * 60) * v), .002)
    for i, (ax, ay, az, r_, c_) in enumerate(((-.040, -.030, .072, .036, '86bdf0'), (.038, -.036, .070, .033, 'f28fb0'), (.000, .038, .074, .037, 'f6f0e4'))):
        ym = mat('yarn' + c_, c_, .95, 'weave', scale=2); ball('yn', 'near', ym, r_, (nx + ax, ny + ay, DESK + az), n=12, seg=20); qq = random.Random(i)
        for j in range(9): R3 = M.Rotation(qq.uniform(0, 3), 3, 'X') @ M.Rotation(qq.uniform(0, 3), 3, 'Y'); tube('yl', 'near', ym, [V((nx + ax, ny + ay, DESK + az)) + R3 @ V((r_ * 1.02 * math.cos(b), r_ * 1.02 * math.sin(b), qq.uniform(-.2, .2) * .001 + (j - 4) * .0012)) for b in (k * math.pi / 6 for k in range(12))], .0016, 5, True, 4)
    [tube('kn2', 'near', oak, [(nx + a_, ny + .01, DESK + .06), (nx + a_ * 1.8, ny + .02, DESK + .15), (nx + a_ * 2.6, ny + .03, DESK + .24)], .0030, 6) for a_ in (-.014, .018)]
    [tube('th', 'near', mat('spool' + c_, c_, .8), [(x, y_, DESK + .003), (x, y_, DESK + .013), (x, y_, DESK + .023)], .0095, 14) or None for x, y_, c_ in ((.455, -.700, '4a6aa8'), (.490, -.722, 'd9738a'))]; [cylm('sp2', 'near', oak, .0125, .003, (x, y_, DESK + z), 16, bev=.001) for x, y_ in ((.455, -.700), (.490, -.722)) for z in (0, .023)]
    lathe('coas', 'near', mat('coasr', 'c8d6ea', .95, 'weave', 'b4c6e0'), [(0, 0), (.044, 0), (.046, .0016), (.044, .0030), (0, .0030)], (*SPOT['cup'], DESK), 36)
    # 台子那边她脚下的垫子
    lathe('mat', 'near', mat('fmat', '8fa7c2', .97, 'weave', '7e97b4', scale=.8), [(0, .010), (.54, .010), (.56, .006), (.56, 0)], (0, .12, 0), 60).scale = (1.25, .62, 1)

def props():
    cer, blu = mat('cer', 'f6f0e4'), mat('blu', '4a6aa8', .3); H_ = .090
    as_prop('cup', [lathe('c', 'p', blu, [(0, 0), (.028, 0), (.0330, .006), (.0355, .030), (.0360, .064), (.0365, .066)], (0, 0, 0), 48), lathe('c', 'p', cer, [(.0366, .066), (.0370, .0885), (.0362, H_), (.0345, .0885), (.0325, .012), (0, .010)], (0, 0, 0), 48), cylm('c', 'p', mat('tea', 'b8682c', .15), .0335, .001, (0, 0, .074), 40)] + [ball('c', 'p', cer, .0026, (.0358 * math.cos(a), .0358 * math.sin(a), .046), (1, 1, 1), 6, 8) for a in (i * math.pi / 7 for i in range(14))])
    dm = mat('dough', 'f3dfb8', .75, 'speck', 'ead2a2', scale=6); as_prop('dough', [grid('c', 'p', dm, 40, 14, lambda u, v: (lambda a, b: (.066 * math.sin(b) * math.cos(a) * (1 + .03 * math.sin(3 * a + 1)), .066 * math.sin(b) * math.sin(a) * (1 + .03 * math.cos(2 * a)), .052 * (.36 + .64 * math.cos(b)) if b < math.pi / 2 else .052 * .36 * (1 + math.cos(b))))(u * 2 * math.pi, v * math.pi))])
    wi, oak = mat('wire', 'd4d8de', .15), mat('oak', 'a8784e', .55); w = [tube('c', 'p', oak, [(0, 0, .115), (0, 0, .165), (0, 0, .235)], .0085, 14), ball('c', 'p', oak, .0110, (0, 0, .238)), cylm('c', 'p', mat('brass', 'c79c54'), .0095, .010, (0, 0, .108), 18)]
    for i in range(6): a = i * math.pi / 6; w.append(tube('c', 'p', wi, [(.004 * math.cos(a), .004 * math.sin(a), .112), (.024 * math.cos(a), .024 * math.sin(a), .060), (.020 * math.cos(a), .020 * math.sin(a), .014), (0, 0, .001), (-.020 * math.cos(a), -.020 * math.sin(a), .014), (-.024 * math.cos(a), -.024 * math.sin(a), .060), (-.004 * math.cos(a), -.004 * math.sin(a), .112)], .0011, 5))
    as_prop('whisk', w)
    # 绣绷：木圈绷着白布，绣了一朵蓝花、一颗心
    ho = [lathe('c', 'p', mat('oak', 'a8784e'), [(.058, -.0045), (.0625, -.0040), (.0632, 0), (.0625, .0040), (.058, .0045), (.058, -.0045)], (0, 0, 0), 48), lathe('c', 'p', mat('linen', 'fbf8f0', .95), [(0, .0012), (.0585, .0012), (.0585, -.0012), (0, -.0012)], (0, 0, 0), 48), box('c', 'p', mat('brass', 'c79c54'), (0, .0655, 0), (.010, .008, .006), .001, 1)]
    ho += [ball('c', 'p', mat('stb%d' % (i % 2), ('4a78c8', '86bdf0')[i % 2], .9), .0082, (-.008 + .0125 * math.cos(a), .008 + .0125 * math.sin(a), .0014), (1, .62, .16), 6, 12, (0, 0, a)) for i, a in enumerate(q * math.pi / 3 for q in range(6))] + [ball('c', 'p', mat('sty', 'f2c84a', .9), .0045, (-.008, .008, .0018), (1, 1, .3), 6, 10)] + [tube('c', 'p', mat('stg', '6f9a58', .9), [(-.008, -.004, .0016), (-.004, -.020, .0016), (-.010, -.036, .0016)], .0011, 5)] + [ball('c', 'p', mat('stp', 'e0708c', .9), .0052, (.026 + s * .0034, -.018, .0014), (1, 1, .2), 6, 10) for s in (-1, 1)] + [ball('c', 'p', mat('stp', 'e0708c'), .0052, (.026, -.0225, .0014), (.95, 1.1, .2), 6, 10)]
    as_prop('hoop', ho); sil = mat('steeln', 'e4e8f0', .1); as_prop('needle', [tube('c', 'p', sil, [(0, 0, 0), (0, 0, .022), (0, 0, .046)], .0009, 6), ball('c', 'p', sil, .0014, (0, 0, .046), (1, .5, 2)), tube('c', 'p', mat('thr', '4a78c8', .9), [(0, 0, .046), (.010, .004, .040), (.022, .002, .022), (.030, 0, -.004)], .0006, 5)])

def build(im=None):
    shell(); P = back(); near(); props(); drapes(WALL_Y, WIN, 'f4f1ea', 'e6e2d8', w=.26, folds=4, rod='6f4c34', z0=1.24); v = mat('val', 'f4f1ea', .9, 'weave', 'e6e2d8'); cx = WIN[0]
    grid('valc', 'back', v, 80, 6, lambda u, q: (cx + (u - .5) * 1.62, WALL_Y - .12 + .014 * math.sin(u * 70), 2.49 - q * (.24 + .012 * math.sin(u * 70)))); grid('valb', 'back', mat('blu', '4a6aa8'), 80, 1, lambda u, q: (cx + (u - .5) * 1.62, WALL_Y - .1215 + .014 * math.sin(u * 70), 2.49 - (.24 + .012 * math.sin(u * 70)) + .030 - q * .016))
    sky('sky_rem_day', -1.35, 5.8, 8.2, 5.10, 2.02); face_viewer(); return P

def lights(mode, P):
    begin(mode, 'sky_rem', dict(day=('eaf0f6', .55), dusk=('8f7484', .33), night=('2a3058', .15), late=('2b3560', .15)))
    glow('lampb', day=1.2, dusk=7., night=10., late=.0)(mode); glow('lampg', day=.8, dusk=2.6, night=4., late=4.)(mode); glow('ovin', day=2.5, dusk=4., night=5., late=3.)(mode); glow('sky', day=1.7, dusk=1.15, night=.75, late=.72)(mode)
    fr = lambda w: (point('fire', (RX - .30, WALL_Y - .76, .56), w, 'ff8a3a', .08), area('fire2', (RX - .30, WALL_Y - .72, .54), (RX - .5, -.5, .1), .34, w * .7, 'ff9a4c', .20)); oil = lambda w: point('oil', (LAMPS[0][0], LAMPS[0][1], DESK + .30), w, 'ffc27a', .05); lan = lambda w: point('lan', (LAMPS[1][0], LAMPS[1][1], LAMPS[1][2] - .10), w, 'ffcf94', .10); hoodl = lambda w: area('hl', (RX, WALL_Y - .35, 1.79), (RX, WALL_Y - .35, .9), .9, w, 'ffd29a', .3)
    if mode == 'day':
        winlight(WALL_Y, WIN, 74, 'eef6ff'); sun((.46, -1.0, -.66), 5.8, 'fff2d6'); area('front', (.3, -3.2, 2.5), (0, .4, .9), 2.4, 40, 'fbf8f2'); area('top', (0, .1, 2.76), (0, .1, 0), 2.6, 30, 'fdf9f2'); fr(3.); hoodl(3.)
    elif mode == 'dusk':
        winlight(WALL_Y, WIN, 34, 'ffb994'); sun((.60, -1.0, -.42), 5.6, 'ff985c', .03); area('front', (.2, -3.2, 2.4), (0, .3, .9), 2.4, 20, 'ffd9c2'); area('top', (0, .1, 2.76), (0, .1, 0), 2.6, 11, 'f4d0ba'); fr(5.); oil(1.2); lan(7.); hoodl(3.)
    elif mode == 'night':
        winlight(WALL_Y, WIN, 6, '7488da'); fr(7.); oil(2.6); lan(21.); hoodl(6.); area('front', (.2, -3.2, 2.3), (0, .3, 1.), 2.4, 18, 'ffdcb8')
    else:
        winlight(WALL_Y, WIN, 16, '8298ec'); sun((.42, -1.0, -.70), 1.1, '8fa6ff', .03); fr(4.5); oil(3.0); area('front', (.2, -3.2, 2.3), (0, .3, 1.), 2.4, 9, 'c4b4d0')
DECOR = {'desk': [0.77, 0.67], 'floor': [1.66, -0.8, 0.9], 'drop': 0.38}      # 过节的东西摆哪（页面坐标）：桌上 [x, z]，地上 [x, z, 大小]，见 assets/web/js/room-decor.js
info = lambda g3, P: info_of(globals(), g3, P)
