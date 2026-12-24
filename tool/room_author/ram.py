"""拉姆在宅邸会客厅：干完活（基本是蕾姆干的）坐下来喝红茶。壁炉、姐妹画像、落地窗外的喷泉花园。"""
from common import *
import common
ROOM_ID = 'ram'; WALL_Y, LEFT, RIGHT, TOP, DESK = 2.25, -2.75, 2.75, 3.05, .700
WINS = [(-1.02, 1.24, .16, 2.52)]; WIN = WINS[0]; SUN = [.40, -.44, 1]; BED_X = .30; SIZE = {'art': 2048}; CURTAIN_TOP = 2.61; SKIN = [.95, .875, .85]
FX = 1.02; FY = WALL_Y - .36; FIRE = (FX, WALL_Y - .20, .135, .56, .50)
BOUNDS = [-2.75, 2.75, 3.05, 2.7]          # 左墙、右墙、天花板、屋子朝镜头这边到哪（glTF 坐标）：镜头不许看到这外面
CHAIR = {"seat": 0.48, "half": 0.22, "front": 0.17, "back": -0.223, "slope": 0.1, "top": 1.3}          # 椅面、椅背在哪：长发搭在上面，不从中间穿过去
LAMPS = [(-.585, -.640, DESK + .300, .34), (FX, WALL_Y - .30, .34, 1.15)]; STEAMS = []; VIEW = views()
HABITS = dict(day={'sit_sip': 5, 'sit_nails': 3, 'sit_wind': 3, 'sit_chin': 3, 'sit_window': 2, 'sit_doze': 3, 'sit_stretch': 1}, dusk={'sit_sip': 5, 'sit_wind': 4, 'sit_window': 3, 'sit_chin': 3, 'sit_nails': 2, 'sit_doze': 1}, night={'sit_sip': 5, 'sit_wind': 3, 'sit_chin': 4, 'sit_nails': 3, 'sit_doze': 2, 'sit_stretch': 1, 'sit_yawn': 2}, late={'sit_doze': 6, 'sit_sip': 2, 'sit_chin': 3, 'sit_stretch': 1, 'sit_yawn': 4})
LIGHT = dict(day=dict(ambient=['#fbf2ee', .92], key=['#fff6ec', 1.72, [-1.0, 1.7, 2.7]], rim=['#ffe6cc', .85, [1.0, .8, -1.8]]), dusk=dict(rim=['#ff9a60', 1.0, [1.1, .6, -1.6]]), night=dict(ambient=['#c9aeb0', .64], key=['#ffd2a4', 1.70, [-1.6, 1.0, 2.1]], rim=['#ff9048', 1.05, [1.1, .5, -1.6]], edge=['#ffb87c', .22]), late=dict(ambient=['#a89cb8', .60], key=['#f0c4ac', 1.10, [1.2, .8, 2.0]], rim=['#ff8a48', .95, [1.1, .5, -1.6]], edge=['#ffac78', .18]))
LOOKS = looks(day=dict(dir=[-.6, .7, .5], oven=['#ff8a3c', .9], fire=['#ffb060', .55], lampGlow=['#ffc48a', .10], shaft=['#fff2d8', .13]), dusk=dict(oven=['#ff8030', 1], fire=['#ffa850', .85], lampGlow=['#ffb060', .30]), night=dict(oven=['#ff7a28', 1], fire=['#ffa24a', 1.], lampGlow=['#ffab5a', .42]), late=dict(oven=['#ff6a20', .9], fire=['#ff8c3c', .70], lampGlow=['#ff9a4a', .30], lampbulb=['#ffd9a0', 1], dir=[.7, .5, .5], lit=['#f2c4a0', .64], shade=['#84707c', .58]))
EDGE = .185; SKIRT = [[22, 14], [0], [0]]; NEAR_BOOST = 2.4; NEAR_CULL = lambda c, n: (c.y > -.50 and c.z < DESK - .09 and abs(c.x) < .9 and n.y > .25 and c.y < -.12) or (n.z > .98 and abs(c.z - (DESK - .0022)) < .0006)          # 桌布朝她那一侧、被蕾丝盖住的那层：看不见
SPOT = {'cup': (-.118, -.472)}
CAMS = {'l': ((.9, -1.5, 1.35), (-1.4, 1.6, 1.0)), 'r': ((-.9, -1.4, 1.3), (1.5, 1.7, .9)), 'd': ((.1, -1.45, 1.35), (0, -.45, .74)), 'p': ((-.25, -1.25, 1.05), (.05, -.5, .78)), 'z': ((.2, -.2, 1.0), (FX, WALL_Y, .75))}

def shell():
    herringbone(LEFT, RIGHT, WALL_Y, (('7a4f34', '64402a'), ('704830', '5a3926'), ('845839', '6d472e')), w=.105, ln=.52)
    walls(LEFT, RIGHT, WALL_Y, TOP, '6b3040', '612a3a', '4d3022', WINS, 'efe4d2', side=('64304a', '5a2a40')); window(WALL_Y, WIN, 'efe4d2', 2, (.24, .50, .76), sill=False, fw=.07, bar=.016)
    wal = mat('walnut', '5a3826', .42, 'wood', '482c1e', scale=.9); go = mat('gold', 'c79c54', .3); cr = mat('cream', 'efe4d2', .5)
    # 窗套和窗楣
    cx, ww, z0, z1 = WIN
    for s in (-1, 1): box('wcas', 'shell', cr, (cx + s * (ww / 2 + .05), WALL_Y - .02, (z1 + .1) / 2), (.10, .05, z1 + .1), .012, 3)
    box('wcas', 'shell', cr, (cx, WALL_Y - .03, z1 + .09), (ww + .30, .07, .10), .016, 3); box('wst', 'shell', cr, (cx, WALL_Y - .06, .08), (ww, .16, .16), .01)
    # 墙裙、金线、一格格的花纹墙纸
    segs = [(LEFT, cx - ww / 2 - .10), (cx + ww / 2 + .10, RIGHT)]
    for a, b in segs:
        box('wains', 'shell', wal, ((a + b) / 2, WALL_Y - .012, .46), (b - a, .024, .92), 0); box('rail', 'shell', wal, ((a + b) / 2, WALL_Y - .026, .94), (b - a, .052, .045), .012, 3); box('gl', 'shell', go, ((a + b) / 2, WALL_Y - .030, .972), (b - a, .022, .010), .003, 1); n = max(1, round((b - a) / .62))
        for i in range(n):
            w = (b - a) / n; x = a + (i + .5) * w; box('pan', 'shell', mat('walnut2', '654030', .42, 'wood', '523224', scale=.9), (x, WALL_Y - .030, .50), (w - .14, .014, .62), .010, 2)
            pw = w - .10; img('rm_damask', 'shell', (x, WALL_Y - .004, 1.90), pw, pw * 480 / 360 if pw * 4 / 3 < 1.72 else 1.72); hh = min(1.72, pw * 4 / 3) / 2
            for dz in (-hh, hh): box('gm', 'shell', go, (x, WALL_Y - .012, 1.90 + dz), (pw + .02, .018, .018), .005, 2)
            for dx in (-pw / 2, pw / 2): box('gm', 'shell', go, (x + dx, WALL_Y - .012, 1.90), (.018, .018, hh * 2 + .018), .005, 2)
    box('dent', 'shell', cr, (0, WALL_Y - .06, TOP - .06), (RIGHT - LEFT, .12, .12), .02, 3); [box('dt', 'shell', cr, (LEFT + .06 + i * .12, WALL_Y - .135, TOP - .10), (.055, .03, .05), .004, 1) for i in range(46)]
    for y in (-.4, .8, 2.0):
        for g, X, rz in ((-1, LEFT, 0), (1, RIGHT, 0)): box('swn', 'shell', wal, (X - g * .012, y - .3, .46), (.024, 1.2, .92), .002); box('swr', 'shell', wal, (X - g * .026, y - .3, .94), (.052, 1.2, .045), .01)
    o = img('rm_rug', 'shell', (.05, .20, .0125), 3.0, 3.0, (-math.pi / 2, 0, 0)); box('rugb', 'shell', mat('rugb', '5a2030', .95, 'weave'), (.05, .20, .006), (3.04, 3.04, .012), .004)

def fireplace():
    mar = mat('marble', 'ece2d6', .28, 'speck', 'd2c2b4', scale=2.2); go = mat('gold', 'c79c54', .3); bk = mat('brick', '4a3630', .95, 'speck', '34241f', scale=3); ir = mat('iron', '2a2628', .5); x, w, d = FX, 1.36, .36; y = WALL_Y - d / 2
    box('fh', 'back', mat('slate', '3d3a40', .4, 'speck', '2f2c32'), (x, WALL_Y - .42, .018), (w + .22, .84, .036), .01)
    for s in (-1, 1):
        box('fp', 'back', mar, (x + s * .555, y, .50), (.25, d, .93), .010, 3); box('fpb', 'back', mar, (x + s * .555, y - .012, .085), (.29, d + .03, .10), .012, 3); box('fpc', 'back', mar, (x + s * .555, y - .012, .925), (.29, d + .03, .06), .012, 3)
        for i in range(4): cylm('flu', 'back', mar, .017, .62, (x + s * .555 + (i - 1.5) * .046, FY - .002, .18), 14)
        lathe('ros', 'back', go, [(0, 0), (.030, 0), (.026, .010), (.012, .012), (.010, .018), (0, .02)], (x + s * .555, FY + .002, .865), 28, (math.pi / 2, 0, 0))
    box('fl', 'back', mar, (x, y, .885), (.88, d, .16), .008, 3); grid('swag', 'back', go, 60, 1, lambda u, v: (x + (u - .5) * .62, FY - .006, .905 - .055 * math.sin(math.pi * ((u * 3) % 1.)) + (v - .5) * .014), .006)
    box('fm', 'back', mar, (x, y - .035, 1.000), (w + .16, d + .09, .05), .014, 4); box('fm2', 'back', mar, (x, y - .012, .962), (w + .06, d + .03, .035), .010, 3)
    for X, Y, Z_, sx, sy, sz in ((x, WALL_Y - .02, .45, .88, .02, .75), (x - .435, y + .02, .45, .02, d - .06, .75), (x + .435, y + .02, .45, .02, d - .06, .75), (x, y + .02, .80, .88, d - .06, .02)): box('fb', 'back', bk, (X, Y, Z_), (sx, sy, sz), 0)
    for i in range(7): [box('br', 'back', mat('brick2', '5c4138', .95, 'speck', '452f28', scale=3), (x - .38 + (j + (i % 2) * .5) * .125, WALL_Y - .034, .09 + i * .105), (.116, .012, .096), .006, 1) for j in range(7 - i % 2)]
    lg = mat('log', '4b3226', .95, 'speck', '241814', scale=5)
    for i, (dx, dy, z, rz, l) in enumerate(((0, .02, .10, .05, .52), (-.02, -.08, .10, -.08, .48), (.01, -.03, .165, .12, .44))): cylm('lg', 'back', lg, .038, l, (x + dx - l / 2 * math.cos(rz), WALL_Y - .20 + dy - l / 2 * math.sin(rz), z), 16, (0, math.pi / 2, rz))
    for dx in (-.22, .22): tube('and', 'back', ir, [(x + dx, WALL_Y - .08, .075), (x + dx, WALL_Y - .30, .075), (x + dx, WALL_Y - .335, .19)], .010, 8); ball('andb', 'back', go, .020, (x + dx, WALL_Y - .338, .205))
    em = mat('ovin', 'ff6a20', .9, emit=1.)
    for i in range(38): a = i * 2.4; r = .20 * ((i + .5) / 38) ** .5; ball('ovin', 'glow', em, .014 + .008 * (i % 3) / 2, (x + 1.25 * r * math.cos(a), WALL_Y - .20 + .48 * r * math.sin(a), .058 + .006 * (i % 2)), (1.2, 1, .7), 6, 8)
    # 火钳架、铜炭桶
    tube('pk', 'back', ir, [(x + .82, FY + .10, .02), (x + .82, FY + .10, .35), (x + .82, FY + .10, .66)], .008, 8); cylm('pkb', 'back', go, .085, .022, (x + .82, FY + .10, 0), 32); [tube('pk2', 'back', go, [(x + .82 + s * .045, FY + .06, .60), (x + .82 + s * .045, FY + .06, .34), (x + .82 + s * .050, FY + .06, .10)], .0055, 8) for s in (-1, 0, 1)]; box('pk3', 'back', go, (x + .82, FY + .07, .60), (.12, .014, .012), .004)
    lathe('ckt', 'back', mat('copper', 'b8714a', .25), [(0, 0), (.095, 0), (.125, .06), (.130, .19), (.138, .20), (.126, .20), (.118, .06), (0, .02)], (x - .86, FY + .08, .0), 40); tube('ckth', 'back', go, [(x - .99, FY + .08, .19), (x - .95, FY + .08, .32), (x - .86, FY + .08, .36), (x - .77, FY + .08, .32), (x - .73, FY + .08, .19)], .006, 8); [ball('coal', 'back', ir, .032, (x - .86 + .06 * math.cos(q), FY + .08 + .06 * math.sin(q), .18), n=6, seg=8) for q in range(6)]
    return 1.025

def candelabra(g, x, y, z, s=1., arms=2):
    go = mat('gold', 'c79c54', .3); wx = mat('wax', 'f7efdf', .5); lathe('cn', g, go, [(0, 0), (.050 * s, 0), (.052 * s, .006 * s), (.030 * s, .018 * s), (.010 * s, .03 * s), (.008 * s, .09 * s), (.016 * s, .10 * s), (.008 * s, .11 * s), (.007 * s, .20 * s), (.018 * s, .206 * s), (.018 * s, .212 * s), (0, .212 * s)], (x, y, z), 28); P = [(x, y, z + .212 * s)]
    for a in ((-1, 1) if arms else ()): tube('cna', g, go, [(x, y, z + .13 * s), (x + a * .035 * s, y, z + .115 * s), (x + a * .075 * s, y, z + .14 * s), (x + a * .078 * s, y, z + .175 * s)], .0042 * s, 8); lathe('cnc', g, go, [(0, 0), (.016 * s, .004), (.016 * s, .008), (0, .008)], (x + a * .078 * s, y, z + .172 * s), 20); P.append((x + a * .078 * s, y, z + .180 * s))
    out = []
    for px, py, pz in P: cylm('wx', g, wx, .0085 * s, .075 * s, (px, py, pz), 16, bev=.002); lathe('lbulb', 'glow', mat('lampb', 'ffe2a4', .5, emit=8.), [(0, 0), (.0048 * s, .006 * s), (.0042 * s, .014 * s), (0, .030 * s)], (px, py, pz + .077 * s), 10); out.append((px, py, pz + .092 * s))
    return out

def rose(g, x, y, z, r, c, tilt=(0, 0)):
    m = mat('rose' + c, c, .7, 'weave', scale=2)
    for i in range(13):
        a = i * 2.4; k = (i + 1) / 13
        def f(u, v, a=a, k=k): q = a + (u - .5) * 1.9; rr = r * (.18 + .82 * k) * (.55 + .45 * v) + r * .12 * v * v * k; h = r * (.95 - .35 * k) * v; return (x + rr * math.cos(q) + tilt[0] * h, y + rr * math.sin(q) + tilt[1] * h, z + h - r * .1 * k)
        grid('pt', g, m, 6, 3, f)
def vase_roses(g, x, y, z, s, cs, vc='e9e2dc'):
    lathe('vs', g, mat('vase' + vc, vc, .2), [(0, 0), (.030 * s, 0), (.034 * s, .006 * s), (.054 * s, .06 * s), (.050 * s, .10 * s), (.026 * s, .145 * s), (.032 * s, .165 * s), (.028 * s, .165 * s), (0, .14 * s)], (x, y, z), 36); q = random.Random(int(x * 100)); lf = mat('rlf', '5a7a4c', .6, 'speck', '43603a')
    for i, c in enumerate(cs):
        a = i * 2.39996 + .4; rr = .065 * s * ((i + .3) / len(cs)) ** .5; hx_, hy_, hz_ = x + rr * math.cos(a) * 1.25, y + rr * math.sin(a), z + (.235 - .9 * rr / s * .7) * s + .012 * (i % 2); tube('st', g, lf, [(x, y, z + .13 * s), ((x + hx_) / 2, (y + hy_) / 2, z + .18 * s), (hx_, hy_, hz_)], .0016 * s, 5); rose(g, hx_, hy_, hz_, .026 * s, c, (math.cos(a) * .4, math.sin(a) * .4))
    for i in range(12): a = i * 2.4; L_ = .05 * s; bx, by, bz = x + .035 * s * math.cos(a), y + .035 * s * math.sin(a), z + (.165 + .010 * (i % 3)) * s; grid('lv', g, lf, 4, 5, lambda u, v, a=a, bx=bx, by=by, bz=bz: (bx + v * L_ * math.cos(a) - .022 * s * math.sin(math.pi * v) * (u - .5) * math.sin(a), by + v * L_ * math.sin(a) + .022 * s * math.sin(math.pi * v) * (u - .5) * math.cos(a), bz + .012 * s * math.sin(v * 2)))

def back():
    go = mat('gold', 'c79c54', .3); wal = mat('walnut', '5a3826', .42); vel = mat('vel', '7a2f42', .85, 'weave', '6a2738', scale=1.3); P = []; zm = fireplace()
    # 壁炉上：姐妹画像、座钟、烛台、玫瑰
    frame('back', 'rm_sisters', (FX, WALL_Y - .03, 1.80), .82, .937, 'back', 'c79c54', .055); y = WALL_Y - .20
    box('clk', 'back', wal, (FX, y, zm + .02), (.22, .10, .04), .008); box('clk', 'back', wal, (FX, y, zm + .125), (.155, .085, .17), .016, 4); lathe('clkr', 'back', go, [(.050, 0), (.058, .004), (.050, .010)], (FX, y - .043, zm + .135), 36, (math.pi / 2, 0, 0)); lathe('clkf', 'back', mat('ivory', 'f7efdc', .3), [(0, .003), (.050, .003)], (FX, y - .043, zm + .135), 36, (math.pi / 2, 0, 0)); [box('clkh', 'back', mat('iron', '2a2628'), (FX + l / 2 * math.sin(a), y - .0475, zm + .135 + l / 2 * math.cos(a)), (.0035, .001, l), 0, 1, (0, a, 0)) for a, l in ((.9, .026), (-.5, .038))]; ball('clkt', 'back', go, .014, (FX, y, zm + .222))
    for s in (-1, 1): P += candelabra('back', FX + s * .40, y, zm, 1.05)
    vase_roses('back', FX + .62, y + .01, zm, .95, ['d9738a', 'f3dcd8', '7fa6dc', 'd9738a', 'f3dcd8', 'c4566e', '9dbbe4'], 'dfe3ea')
    # 窗和壁炉之间：壁灯
    sx, sz = -.02, 1.92; box('scb', 'back', go, (sx, WALL_Y - .016, sz - .02), (.07, .022, .20), .010, 3)
    for s in (-1, 1): tube('sca', 'back', go, [(sx, WALL_Y - .03, sz - .05), (sx + s * .04, WALL_Y - .10, sz - .08), (sx + s * .085, WALL_Y - .12, sz - .03), (sx + s * .085, WALL_Y - .12, sz)], .0055, 8); lathe('scc', 'back', go, [(0, 0), (.022, .004), (.022, .009), (0, .009)], (sx + s * .085, WALL_Y - .12, sz), 20); cylm('scw', 'back', mat('wax', 'f7efdf'), .010, .09, (sx + s * .085, WALL_Y - .12, sz + .009), 16); lathe('lbulb', 'glow', mat('lampb', 'ffe2a4', .5, emit=8.), [(0, 0), (.0055, .007), (.0048, .016), (0, .034)], (sx + s * .085, WALL_Y - .12, sz + .10), 10); P.append((sx + s * .085, WALL_Y - .12, sz + .118))
    # 左后：贵妃榻靠窗 + 靠垫；左墙：书柜；右边：落地钟
    cx, cy = -1.95, 1.05; Mw = M.Translation((cx, cy, 0)) @ M.Rotation(1.12, 4, 'Z'); st = [soft('sf', 'back', vel, (0, 0, .38), (1.25, .62, .20), .35, .004, 3), box('sfb', 'back', wal, (0, 0, .25), (1.28, .64, .09), .02, 3), soft('sfk', 'back', vel, (0, .26, .72), (1.20, .15, .62), .35, .005, 8, (-.10, 0, 0)), soft('sfa', 'back', vel, (-.58, -.02, .58), (.15, .60, .34), .5, .004, 5), soft('sfa', 'back', vel, (.58, -.02, .58), (.15, .60, .34), .5, .004, 6), soft('sfc', 'back', mat('cuA', 'e6d2b0', .95, 'weave', 'd4be98'), (-.30, .08, .62), (.40, .16, .36), .55, .008, 4, (-.35, .1, .1)), soft('sfc', 'back', mat('cuB', '3f4a70', .95, 'weave', '353f62'), (.28, .09, .62), (.38, .16, .34), .55, .008, 7, (-.35, -.1, -.1)), tube('sfg', 'back', go, [(-.62, .30, .98), (-.3, .33, 1.05), (0, .34, 1.10), (.3, .33, 1.05), (.62, .30, .98)], .014, 10)] + [lathe('sfl', 'back', go, [(0, 0), (.016, 0), (.026, .05), (.018, .12), (.03, .20), (0, .20)], (x, yy, 0), 18) for x in (-.55, .55) for yy in (-.24, .24)]
    for o in st: o.matrix_world = Mw @ M.Translation(o.location) @ o.rotation_euler.to_matrix().to_4x4()
    gx, gy = 2.32, 1.98; box('gc', 'back', wal, (gx, gy, .20), (.46, .32, .40), .014, 3); box('gc', 'back', wal, (gx, gy + .02, 1.05), (.34, .24, 1.35), .010, 3); box('gc', 'back', wal, (gx, gy, 1.90), (.46, .32, .44), .014, 3); lathe('gct', 'back', wal, [(0, 0), (.23, 0), (.20, .07), (.10, .12), (0, .13)], (gx, gy, 2.12), 4, (0, 0, math.pi / 4)); box('gcg', 'back', mat('dkg', '2a1c18', .15), (gx, gy - .102, 1.05), (.22, .008, 1.10), .01); lathe('gcp', 'back', go, [(0, 0), (.058, 0), (.062, .005), (.058, .010), (0, .012)], (gx, gy - .108, .70), 32, (math.pi / 2, 0, 0)); tube('gcr', 'back', go, [(gx, gy - .112, .74), (gx, gy - .112, 1.1), (gx, gy - .112, 1.55)], .005, 8); [tube('gch', 'back', go, [(gx + s * .06, gy - .11, 1.55), (gx + s * .06, gy - .11, 1.3), (gx + s * .06, gy - .11, 1.16)], .003, 6) for s in (-1, 1)]; [cylm('gcw', 'back', go, .020, .15, (gx + s * .06, gy - .115, 1.02), 20) for s in (-1, 1)]
    lathe('gcf', 'back', mat('ivory', 'f7efdc'), [(0, .004), (.135, .004), (.140, 0)], (gx, gy - .163, 1.90), 44, (math.pi / 2, 0, 0)); lathe('gcf2', 'back', go, [(.138, 0), (.152, .006), (.138, .013)], (gx, gy - .163, 1.90), 44, (math.pi / 2, 0, 0)); [box('gct2', 'back', mat('iron', '2a2628'), (gx + .112 * math.sin(a), gy - .1685, 1.90 + .112 * math.cos(a)), (.005, .001, .022 if i % 3 else .030), 0, 1, (0, a, 0)) for i, a in ((i, i * math.pi / 6) for i in range(12))]; [box('gch2', 'back', mat('iron', '2a2628'), (gx + l / 2 * math.sin(a), gy - .170, 1.90 + l / 2 * math.cos(a)), (.008, .0014, l), 0, 1, (0, a, 0)) for a, l in ((1.9, .068), (.2, .105))]
    # 左墙：风景和花的油画；右墙书柜
    frame('back', 'rm_mansion', (LEFT + .035, 1.18, 1.80), .90, .63, 'left', 'c79c54', .045); frame('back', 'rm_flowers', (RIGHT - .035, 1.02, 1.80), .48, .61, 'right', 'c79c54', .040)
    bx = RIGHT - .19; [box('bk', 'back', wal, (bx, yy, .45), (.36, .03, .90), .004) for yy in (.45, 1.55)]; [box('bk', 'back', wal, (bx, 1.0, z), (.36, 1.10, .028), .004) for z in (.06, .46, .90)]; spines('back', .48, 1.52, RIGHT - .34, .476, .24, .34, .2, ['6d2838', '2f3a58', '4a5a44', '8a6a3a', '5a3a4a', '33424a'], axis='yr', seed=4); spines('back', .48, 1.52, RIGHT - .34, .076, .26, .33, .2, ['4a2a30', '2f3a58', '6a5230', '3a4a44'], axis='yr', seed=9); P += candelabra('back', bx, .75, .914, 1.1); vase_roses('back', bx, 1.25, .914, 1.2, ['7fa6dc', 'f3dcd8', '9dbbe4', 'e8c4cc', '7fa6dc'], 'c9a24e')
    # 水晶吊灯
    lx, ly, lz = .35, .95, 2.42; tube('chn', 'back', go, [(lx, ly, lz), (lx, ly, (lz + TOP) / 2), (lx, ly, TOP)], .007, 8); lathe('chb', 'back', go, [(0, -.20), (.022, -.18), (.045, -.12), (.018, -.06), (.030, 0), (.012, .05), (0, .06)], (lx, ly, lz), 28); cry = mat('cry', 'e6ecf4', .1)
    for i in range(8):
        a = i * math.pi / 4 + .2; c_, s_ = math.cos(a), math.sin(a); tube('cha', 'back', go, [(lx, ly, lz - .10), (lx + .14 * c_, ly + .14 * s_, lz - .17), (lx + .28 * c_, ly + .28 * s_, lz - .12), (lx + .30 * c_, ly + .30 * s_, lz - .05)], .0065, 8); lathe('chc', 'back', go, [(0, 0), (.028, .006), (.030, .012), (0, .012)], (lx + .30 * c_, ly + .30 * s_, lz - .05), 18); cylm('chw', 'back', mat('wax', 'f7efdf'), .010, .07, (lx + .30 * c_, ly + .30 * s_, lz - .038), 12); lathe('lbulb', 'glow', mat('lampc', 'ffe2a4', .5, emit=8.), [(0, 0), (.0060, .008), (.0052, .018), (0, .036)], (lx + .30 * c_, ly + .30 * s_, lz + .034), 10); ball('chd', 'back', cry, .012, (lx + .30 * c_, ly + .30 * s_, lz - .085), (.8, .8, 1.7), 8, 8); ball('chd', 'back', cry, .010, (lx + .16 * c_, ly + .16 * s_, lz - .20), (.8, .8, 1.7), 8, 8)
    ball('chd', 'back', cry, .022, (lx, ly, lz - .225), (1, 1, 1.3), 10, 12); return P

def near():
    lace = mat('lace', 'f6efe4', .9, 'weave', 'ebe2d4', scale=1.4); wine = mat('cloth', '6d2438', .85, 'weave', '5f1e30', scale=1.1); go = mat('gold', 'c79c54', .3); wal = mat('walnut', '5a3826'); sil = mat('silver', 'dcdde2', .15); po = mat('porc', 'fbf6ee', .15); pk = mat('porp', 'e0899e', .3); cy = -.54; W_, D_ = .80, .36
    # 椭圆茶桌：酒红桌布垂到地，上面再铺一层白色蕾丝
    E = lambda a, k: (W_ * k * math.cos(a), cy + D_ * k * math.sin(a))
    def cloth(name, m, drop, k0, folds, amp, dz):
        def f(u, v):
            a = -u * 2 * math.pi
            if v < .34: x, y = E(a, v / .34 * k0); return (x, y, DESK - dz)
            q = (v - .34) / .66; w = amp * q ** .8 * math.sin(a * folds) + .3 * amp * q * math.sin(a * folds * 2.3 + 1); r = 1 + .02 * math.sin(min(1, q * 9) * math.pi / 2); x, y = E(a, k0 * r); n = V((math.cos(a) / W_, math.sin(a) / D_, 0)).normalized(); o_ = w + .03 * q; return (x + n.x * o_, y + n.y * o_, DESK - dz - .004 * min(1, q * 9) - drop * q)
        return grid(name, 'near', m, 150, 26, f)
    cloth('cl1', wine, .60, 1., 22, .022, .0022); cloth('cl2', lace, .125, 1.006, 26, .006, 0)
    for i in range(60): a = i * math.pi / 30; x, y = E(a, 1.035); lathe('lc', 'near', lace, [(0, .0006), (.020, .0006), (.022, 0)], (x, y - .014 * (1 if math.sin(a) < 0 else -1), DESK - .131), 12, (math.pi / 2, 0, a + math.pi / 2))
    # 高背丝绒椅
    vel = mat('velr', '7a2f42', .85, 'weave', '6a2738', scale=1.3); box('sb', 'near', wal, (0, .02, .385), (.56, .50, .07), .02, 3); soft('seat', 'near', vel, (0, .01, .435), (.52, .46, .085), .35, .003); bt = [(x + (.055 if j % 2 else 0), .58 + j * .105) for j in range(6) for x in ((-.11, 0, .11) if j % 2 == 0 else (-.165, -.055, .055))]
    def tuft(u, v): x = (u - .5) * .47; top_ = 1.17 + .07 * math.cos(x / .235 * math.pi / 2); z = .47 + (top_ - .47) * v; e_ = min(1, 9 * min(u, 1 - u, v, 1 - v)) ** .5; d = .046 * e_ - sum(.026 * math.exp(-((x - bx_) ** 2 + (z - bz_) ** 2) / .00075) for bx_, bz_ in bt); return (x, .262 + (z - .47) * .085 - d, z)
    grid('bk', 'near', vel, 56, 70, tuft); box('bkb', 'near', wal, (0, .305, .82), (.47, .03, .72), .01, 2, (-.085, 0, 0)); [ball('btn', 'near', go, .0065, (bx_, .262 + (bz_ - .47) * .085 - .022, bz_), (1, .5, 1), 6, 10) for bx_, bz_ in bt if bz_ < 1.14]; tube('bkf', 'near', go, [(-.245, .255, .44), (-.262, .285, .80), (-.250, .315, 1.13), (-.16, .325, 1.20), (0, .330, 1.27), (.16, .325, 1.20), (.250, .315, 1.13), (.262, .285, .80), (.245, .255, .44)], .015, 12, res=10); ball('bkt', 'near', go, .024, (0, .330, 1.292), (1, .6, 1.1)); [lathe('cl', 'near', wal, [(0, 0), (.016, 0), (.028, .06), (.020, .16), (.030, .35), (0, .35)], (sx * .23, .02 + sy * .20, 0), 18) for sx in (-1, 1) for sy in (-1, 1)]
    # 杯碟、糖罐、奶罐、茶壶（放在银托盘上）
    x, y = SPOT['cup']; sauc = [(0, .0050), (.024, .0046), (.027, .0022), (.030, .0022), (.056, .0098), (.061, .0112), (.0605, .0126), (.054, .0114), (.030, .0044), (.028, .0056), (0, .0062)]; lathe('sc', 'near', po, [(0, .0008), (.030, .0008)] + sauc[4:6] + sauc[6:9] + [(.026, .0050), (0, .0050)], (x, y, DESK), 52); lathe('scr', 'near', go, [(.0600, .0128), (.0618, .0118), (.0604, .0108)], (x, y, DESK), 52); spoon('near', sil, (x + .046, y - .030, DESK + .0125), 1.15, .62)
    tx, ty = .470, -.560; lathe('ty', 'near', sil, [(0, .003), (.128, .003), (.136, .009), (.140, .009), (.141, .006), (.130, .0), (0, 0)], (tx, ty, DESK + .001), 64); T = DESK + .005
    prof = [(0, 0), (.030, 0), (.033, .005), (.050, .024), (.057, .048), (.052, .074), (.034, .090), (.030, .094), (0, .094)]; lathe('tp', 'near', po, prof, (tx, ty + .015, T), 52); lathe('tpr', 'near', pk, [(.0575, .044), (.0585, .048), (.0575, .052)], (tx, ty + .015, T), 52); lathe('tpl', 'near', po, [(.033, .093), (.026, .103), (.010, .109), (.006, .113), (.010, .121), (.007, .128), (0, .130)], (tx, ty + .015, T), 36); lathe('tpg', 'near', go, [(.0315, .0925), (.0345, .0935), (.0325, .0955)], (tx, ty + .015, T), 40)
    a = 2.7; c_, s_ = math.cos(a), math.sin(a); P2 = lambda r, z: (tx + r * c_, ty + .015 + r * s_, T + z); tube('tps', 'near', po, [P2(.048, .036), P2(.076, .044), P2(.086, .072), P2(.104, .092)], .0085, 14); tube('tph', 'near', po, [P2(-.050, .074), P2(-.082, .080), P2(-.088, .050), P2(-.054, .028)], .0052, 12)
    for bx, by, r, c, lid in ((tx + .082, ty - .062, .026, po, 1), (tx - .050, ty - .088, .021, po, 0)): lathe('sg', 'near', c, [(0, 0), (r * .7, 0), (r * 1.05, r * .7), (r * .95, r * 1.45), (r * .82, r * 1.5), (r * .85, r * 1.42), (0, r * 1.3)], (bx, by, T), 32); lathe('sgr', 'near', pk, [(r * 1.05, r * .66), (r * 1.09, r * .74), (r * 1.05, r * .82)], (bx, by, T), 32); (lathe('sgl', 'near', po, [(r * .95, r * 1.46), (r * .5, r * 1.75), (r * .16, r * 1.8), (r * .2, r * 2.05), (0, r * 2.15)], (bx, by, T), 28) if lid else [box('cube', 'near', mat('sugar', 'fffdf6', .8), (bx + dx, by + dy, T + r * 1.5), (.010, .010, .010), .0015, 1, (.2, .3, dx * 90)) for dx, dy in ((-.006, 0), (.007, .004), (.001, -.008))])
    # 三层点心架
    sx, sy = -.440, -.590; tube('sta', 'near', go, [(sx, sy, DESK), (sx, sy, DESK + .16), (sx, sy, DESK + .315)], .0036, 10); o = lathe('star', 'near', go, [(.016, -.0028), (.0188, 0), (.016, .0028), (.0132, 0), (.016, -.0028)], (sx, sy, DESK + .332), 28, (math.pi / 2, 0, 0))
    for z, r in ((.012, .105), (.118, .084), (.218, .062)): lathe('stp', 'near', po, [(0, 0), (r - .018, 0), (r - .004, .007), (r, .009), (r - .003, .0105), (r - .02, .0035), (0, .0035)], (sx, sy, DESK + z), 52); lathe('stg', 'near', go, [(r - .001, .0085), (r + .0008, .0095), (r - .002, .0112)], (sx, sy, DESK + z), 52)
    lathe('stb', 'near', go, [(0, 0), (.030, 0), (.032, .003), (.012, .012), (0, .012)], (sx, sy, DESK), 32); sco = mat('scone', 'd9a666', .85, 'speck', 'b97f42', scale=9); cr = mat('cream2', 'fff6e8', .6); ber = mat('berry', 'c2304a', .3); cho = mat('choc', '4a2c20', .4); mac = ['f0a0b4', 'a8cbe8', 'cfe0a8', 'e8d0a0']
    for i in range(5): q = i * 1.2566 + .3; px, py = sx + .066 * math.cos(q), sy + .066 * math.sin(q); lathe('scn', 'near', sco, [(0, 0), (.018, 0), (.021, .006), (.019, .012), (.021, .016), (.018, .022), (0, .024)], (px, py, DESK + .0160), 20)
    for i in range(6):
        q = i * 1.0472; px, py = sx + .052 * math.cos(q), sy + .052 * math.sin(q); c = mac[i % 4]; m = mat('mac' + c, c, .6); z = DESK + .1220; lathe('mc', 'near', m, [(0, 0), (.0125, 0), (.0145, .004), (.0135, .0062), (0, .0062)], (px, py, z), 20); lathe('mcf', 'near', cr, [(.0120, .0062), (.0130, .0078), (.0120, .0094)], (px, py, z), 20); lathe('mc', 'near', m, [(0, .0094), (.0135, .0094), (.0145, .0116), (.0110, .0156), (0, .0164)], (px, py, z), 20)
    for i in range(3): q = i * 2.094 + .5; px, py = sx + .032 * math.cos(q), sy + .032 * math.sin(q); z = DESK + .2220; box('ck', 'near', cho if i == 1 else cr, (px, py, z + .008), (.024, .024, .015), .002, 2, (0, 0, q)); box('ck2', 'near', cr if i == 1 else mat('mac' + mac[0], mac[0]), (px, py, z + .0172), (.0236, .0236, .0036), .0012, 1, (0, 0, q)); ball('bry', 'near', ber, .0062, (px, py, z + .0245), (1, 1, 1.1), 8, 12)
    # 她最拿手的：蒸土豆。黄油在上面化开
    px, py = .150, -.590; lathe('pp', 'near', po, [(0, .0012), (.045, .0012), (.052, 0), (.080, .010), (.0835, .0125), (.080, .0135), (.052, .0050), (0, .0046)], (px, py, DESK), 52); lathe('ppr', 'near', pk, [(.0795, .0136), (.0832, .0130), (.0800, .0144)], (px, py, DESK), 52); pot = mat('potato', 'd9b070', .8, 'speck', 'b98a4e', scale=7); pin = mat('potin', 'fbe9b0', .8, 'speck', 'f3d98c', scale=8)
    for dx, dy, r, rz in ((-.026, .012, .030, .4), (.030, .020, .027, -.5), (.006, -.028, .029, 1.2)):
        ball('po', 'near', pot, r, (px + dx, py + dy, DESK + .0046 + r * .68), (1.22, .95, .72), 12, 20, (0, 0, rz)); ball('poi', 'near', pin, r * .78, (px + dx, py + dy, DESK + .0046 + r * 1.02), (1.05, .42, .52), 10, 18, (0, 0, rz)); box('but', 'near', mat('butter', 'ffdf6a', .3), (px + dx, py + dy, DESK + .0046 + r * 1.44), (.012, .010, .005), .0016, 2, (0, .1, rz))
    globals()['STEAMS'][:] = [(px, py, DESK + .055, 1.0)]
    # 单支银烛台、一枝躺着的玫瑰、拆开的信
    fx, fy = -.625, -.500; lathe('fk', 'near', sil, [(0, 0), (.040, 0), (.042, .004), (.018, .014), (.007, .03), (.006, .10), (.012, .108), (.006, .116), (.006, .17), (.017, .176), (.017, .182), (0, .182)], (LAMPS[0][0], LAMPS[0][1], DESK), 36); cylm('fkw', 'near', mat('wax', 'f7efdf'), .0095, .085, (LAMPS[0][0], LAMPS[0][1], DESK + .182), 18); lathe('lbulb', 'glow', mat('lampb', 'ffe2a4', .5, emit=8.), [(0, 0), (.0050, .007), (.0044, .015), (0, .032)], (LAMPS[0][0], LAMPS[0][1], DESK + .268), 12)
    lx, ly = -.095, -.735; box('let', 'near', mat('paperc', 'f3e8d0', .9), (lx, ly, DESK + .0012), (.150, .100, .0016), 0, 1, (0, 0, .16)); common._faces('letf', 'near', mat('paperd', 'e9dbbc', .9), [(lx + dx * math.cos(.16) - dy * math.sin(.16), ly + dx * math.sin(.16) + dy * math.cos(.16), DESK + z) for dx, dy, z in ((-.075, .050, .0024), (.075, .050, .0024), (0, -.012, .0032))], [(0, 2, 1)]); lathe('seal', 'near', mat('seal', '9c2438', .35), [(0, 0), (.0115, 0), (.012, .002), (.009, .0034), (.007, .0026), (0, .0026)], (lx + .001, ly - .008, DESK + .0030), 20)
def spoon(g, m, p, rz, s=1.):
    x, y, z = p; c_, s_ = math.cos(rz), math.sin(rz); L_ = .125 * s; tube('spn', g, m, [(x, y, z), (x + L_ * .5 * c_, y + L_ * .5 * s_, z + .002), (x + L_ * c_, y + L_ * s_, z + .001)], .0019 * s ** .5, 8); ball('spb', g, m, .015 * s, (x + (L_ + .012 * s) * c_, y + (L_ + .012 * s) * s_, z + .001), (1.35, .85, .28), 8, 16, (0, 0, rz))

def props():
    # 红茶杯：杯口微微外翻，粉色描边、金耳
    po, pk, go = mat('porc', 'fbf6ee', .15), mat('porp', 'e0899e', .3), mat('gold', 'c79c54', .3); tea = mat('tea', 'a8491c', .15); pr = [(0, .0030), (.014, .0030), (.0165, 0), (.0190, .0005), (.0190, .0040), (.0285, .0130), (.0350, .0270), (.0385, .0430), (.0420, .0540), (.0425, .0550), (.0410, .0546), (.0368, .0430), (.0330, .0270), (.0262, .0140), (0, .0075)]
    cup = [lathe('c', 'p', po, pr, (0, 0, 0), 56), lathe('c', 'p', tea, [(0, .0452), (.0374, .0452)], (0, 0, 0), 48), lathe('c', 'p', go, [(.0418, .0545), (.0430, .0553), (.0414, .0556)], (0, 0, 0), 56), lathe('c', 'p', pk, [(.0362, .0300), (.0372, .0335), (.0376, .0370)], (0, 0, 0), 56), tube('c', 'p', go, [(-.0375, 0, .0450), (-.0480, 0, .0480), (-.0565, 0, .0400), (-.0535, 0, .0270), (-.0430, 0, .0190), (-.0318, 0, .0195)], .0025, 10)]
    cup += [ball('c', 'p', mat('porr', 'c9566e', .4), .0045, (math.cos(a) * .0352, math.sin(a) * .0352, .0215), (1, 1, .8), 6, 10) for a in (i * math.pi / 3 - math.pi / 2 for i in range(6)) if abs(math.cos(a) + 1) > .3]; as_prop('cup', cup)
    # 风卷起来的花瓣：一圈，绕着自己的中心
    pet = []; q = random.Random(4); cs = ['f08aa6', 'f7b4c4', 'e2607f', '9cc0ee']
    for i in range(16):
        a = i * 2.39996; h = -.055 + .115 * i / 15; r = .020 + .034 * (i / 15) ** .8; e = M.Rotation(q.uniform(-1, 1), 3, 'X') @ M.Rotation(q.uniform(-1, 1), 3, 'Y') @ M.Rotation(a, 3, 'Z'); c0 = V((r * math.cos(a), r * math.sin(a), h)); s = q.uniform(.0060, .0092)
        pet.append(grid('c', 'p', mat('pt' + cs[i % 4], cs[i % 4], .7), 4, 5, lambda u, v, e=e, c0=c0, s=s: tuple(c0 + e @ V((s * 1.5 * (u - .5) * math.sin(math.pi * min(1, .12 + v * .88)) ** .6 * 1.3, s * 1.8 * (v - .5), s * .5 * ((u - .5) ** 2 * 2 + (v - .5) ** 2))))))
    as_prop('petal', pet)

def build(im=None):
    shell(); P = back(); near(); props(); drapes(WALL_Y, WIN, '7a2436', '6b1e2e', w=.42, folds=5, rod='c79c54', z0=.03, out=.10, tie=True); sheer(WALL_Y, WIN, .0, .30, 'f6efe2'); cx = WIN[0]
    v = mat('curt', '7a2436'); grid('curtv', 'back', v, 60, 8, lambda u, q: (cx + (u - .5) * 1.86, WALL_Y - .175 + .014 * math.sin(u * 60), 2.68 - q * (.16 + .09 * abs(math.sin(u * math.pi * 3)) ** .7))); grid('curtg', 'back', mat('gold', 'c79c54'), 60, 1, lambda u, q: (cx + (u - .5) * 1.86, WALL_Y - .180 + .014 * math.sin(u * 60), 2.68 - (.16 + .09 * abs(math.sin(u * math.pi * 3)) ** .7) - q * .018)); box('corn', 'back', mat('gold', 'c79c54'), (cx, WALL_Y - .15, 2.70), (1.92, .10, .045), .012, 3)
    sky('sky_ram_day', -1.35, 6.0, 8.4, 5.22, 1.62); face_viewer(); return P

def lights(mode, P):
    begin(mode, 'sky_ram', dict(day=('e8e6ea', .50), dusk=('8a6a72', .32), night=('2a2a50', .14), late=('2b3060', .13)))
    glow('lampb', day=6., dusk=9., night=10., late=8.)(mode); glow('lampc', day=2., dusk=9., night=10., late=.0)(mode); glow('ovin', day=2.5, dusk=4., night=5., late=4.)(mode); glow('sky', day=1.7, dusk=1.15, night=.75, late=.70)(mode)
    def fire(w): point('fire', (FX, WALL_Y - .22, .34), w, 'ff8a3a', .10); area('fire2', (FX, WALL_Y - .34, .42), (FX - .3, 0, .35), .62, w * .9, 'ff9a4c', .46)
    cand = lambda w: [point('cd', (q[0], q[1] - .02, q[2] + .01), w, 'ffc27a', .03) for q in P]; tab = lambda w: point('tab', (LAMPS[0][0], LAMPS[0][1], DESK + .315), w, 'ffc880', .03); chan = lambda w: (point('ch', (.35, .95, 2.44), w, 'ffd29a', .26), area('chd', (.35, .95, 2.20), (.35, .95, 0), .6, w * .5, 'ffd29a'))
    if mode == 'day':
        winlight(WALL_Y, WIN, 92, 'eef4fc'); sun((.44, -1.0, -.60), 5.4, 'fff0d2'); area('front', (.3, -3.2, 2.3), (0, .4, .7), 2.4, 46, 'fdf2ea'); area('top', (0, .1, 2.96), (0, .1, 0), 2.8, 34, 'fff4ea'); fire(6.); cand(.10)
    elif mode == 'dusk':
        winlight(WALL_Y, WIN, 40, 'ffb490'); sun((.60, -1.0, -.36), 5.6, 'ff955a', .03); area('front', (.2, -3.2, 2.2), (0, .3, .7), 2.4, 22, 'ffd2bc'); area('top', (0, .1, 2.96), (0, .1, 0), 2.8, 12, 'f4ccb4'); fire(11.); cand(.45); tab(.35); chan(9.)
    elif mode == 'night':
        winlight(WALL_Y, WIN, 7, '7488da'); fire(15.); cand(.8); tab(.6); chan(24.); area('front', (.2, -3.2, 2.1), (0, .3, .8), 2.4, 20, 'ffd6b0')
    else:
        winlight(WALL_Y, WIN, 14, '8298ec'); sun((.42, -1.0, -.62), .9, '8fa6ff', .03); fire(12.); cand(.16); tab(.7); area('front', (.2, -3.2, 2.1), (0, .3, .8), 2.4, 9, 'd0b4c0')
TOUCH = [['stand', 'sit_wind', [-0.55, 0.7, 0.48], [-0.33, 1.03, 0.7]]]      # 点了这块地方她会去做的动作：[名字, 动作, 盒子两角（页面坐标）]
DECOR = {'desk': [-0.3, 0.72], 'floor': [1.78, -0.8, 0.92]}      # 过节的东西摆哪（页面坐标）：桌上 [x, z]，地上 [x, z, 大小]，见 assets/web/js/room-decor.js
info = lambda g3, P: info_of(globals(), g3, P)
