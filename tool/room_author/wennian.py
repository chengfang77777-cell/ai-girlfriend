"""温念的小房间：大一学前教育，在幼儿园实习，烤小熊饼干、养多肉、练电子琴。一屋子的阳光。"""
from common import *
import common
ROOM_ID = 'wennian'; WALL_Y, LEFT, RIGHT, TOP, DESK = 1.95, -2.45, 2.45, 2.72, .700
WINS = [(-.86, 1.56, .90, 2.30)]; WIN = WINS[0]; SUN = [.36, -.46, 1]; BED_X = .30; SIZE = {'art': 2048}
BOUNDS = [-2.45, 2.45, 2.72, 3.05]          # 左墙、右墙、天花板、屋子朝镜头这边到哪（glTF 坐标）：镜头不许看到这外面
CHAIR = {"seat": 0.462, "half": 0.2, "front": 0.17, "back": -0.212, "slope": 0.1, "top": 0.9}          # 椅面、椅背在哪：长发搭在上面，不从中间穿过去
LAMPS = [(-.600, -.660, DESK + .085, .42), (.98, .78, 2.02, .6)]; STEAMS = []; VIEW = views(((-.08, 1.15, 1.98), (.03, .975, 0)), ((-.04, 1.12, 1.25), (0, 1.045, 0))); SKIRT = [[28, 18], [4, 0], [45, 20]]; SKIN = [.96, .905, .88]; SLEEVE = [.12, -.006, .46, .03]
HABITS = dict(day={'sit_cookie': 5, 'sit_water': 5, 'sit_sip': 3, 'sit_window': 2, 'sit_chin': 3, 'sit_stretch': 2}, dusk={'sit_cookie': 4, 'sit_water': 4, 'sit_sip': 3, 'sit_window': 4, 'sit_chin': 3, 'sit_stretch': 2}, night={'sit_cookie': 5, 'sit_sip': 5, 'sit_chin': 4, 'sit_stretch': 2, 'sit_water': 1, 'sit_yawn': 2}, late={'sit_doze': 5, 'sit_yawn': 4, 'sit_sip': 3, 'sit_chin': 3, 'sit_stretch': 2})
LIGHT = dict(day=dict(ambient=['#fff6ec', .92], key=['#fff7ea', 1.74, [-.8, 1.7, 2.8]], rim=['#fff0cc', .85, [-1.0, 1.0, -1.8]]), night=dict(ambient=['#d8bcb4', .66], key=['#ffd8ac', 1.72, [1.2, 1.5, 2.2]]))
LOOKS = looks(day=dict(dir=[-.6, .7, .5]), night=dict(dir=[.6, .8, .5]), late=dict(lampbulb=['#ffe6bc', 1], lampGlow=['#ffc075', .42], dir=[-.6, .4, .6], lit=['#f2d2b2', .60], shade=['#8c7c84', .54]))
SPOT = {'cup': (-.160, -.468), 'cookie': (.032, -.452), 'can': (.300, -.400), 'water': (.3, -.4, .5)}
CAMS = {'l': ((.9, -1.5, 1.35), (-1.3, 1.4, 1.0)), 'r': ((-.9, -1.4, 1.3), (1.2, 1.6, 1.0)), 'd': ((.1, -1.45, 1.35), (0, -.45, .74)), 'p': ((.35, -1.15, 1.0), (.42, -.5, .75))}

def shell():
    planks(LEFT, RIGHT, WALL_Y, (('ead3ae', 'd8bc92'), ('e4cba2', 'd0b286'), ('f0dcba', 'dfc59c')), w=.10)
    walls(LEFT, RIGHT, WALL_Y, TOP, 'f8f3e6', 'f1ead8', 'fbfaf4', WINS, 'fbf9f2', side=('f4e8e0', 'ecddd4')); window(WALL_Y, WIN, 'fdf9f0', 2, (.36, .70), fw=.06)
    # 薄荷绿的半截护墙板
    mt = mat('mint', 'bfe0cc', .6); tr = mat('trim', 'fdf9f0'); cx, ww, z0, z1 = WIN
    n = int((RIGHT - LEFT) / .095)
    for i in range(n): x = LEFT + (i + .5) * (RIGHT - LEFT) / n; box('bead', 'shell', mt, (x, WALL_Y - .008, .47), ((RIGHT - LEFT) / n - .006, .016, .76), .005, 2)
    box('beadt', 'shell', tr, (0, WALL_Y - .014, .865), (RIGHT - LEFT, .030, .030), .008)
    rug = mat('rug', 'f3cfcc', .97, 'weave', 'eabfbd', scale=.8); lathe('rug', 'shell', rug, [(0, .012), (1.22, .012), (1.25, .008), (1.25, 0)], (.1, -.05, 0), 72)
    for i in range(20): a = i * math.pi / 10; lathe('rugs', 'shell', mat('rugw', 'fdf4e6', .97, 'weave', 'f2e4d0'), [(0, .0126), (.090, .0126), (.096, .010), (.096, 0)], (.1 + 1.27 * math.cos(a), -.05 + 1.27 * math.sin(a), 0), 20)

def bear(g, at, s=1., rz=0., c='c99a68', c2='ecd0a4', bow=None):
    fur, fur2, dk = mat('fur' + c, c, .98, 'weave', scale=1.6), mat('fur' + c2, c2, .98, 'weave', scale=1.6), mat('dark', '3a2a26', .35); Mw = M.Translation(at) @ M.Rotation(rz, 4, 'Z') @ M.Scale(s, 4)
    for n, m, p, r, k in (('b', fur, (0, 0, .085), .085, (1, .9, 1.05)), ('bt', fur2, (0, -.028, .080), .060, (1, 1, 1.05)), ('h', fur, (0, -.006, .215), .078, (1.08, .95, .95)), ('e1', fur, (.058, .004, .278), .029, (1, .6, 1)), ('e2', fur, (-.058, .004, .278), .029, (1, .6, 1)), ('i1', fur2, (.058, -.010, .278), .018, (1, .6, 1)), ('i2', fur2, (-.058, -.010, .278), .018, (1, .6, 1)), ('sn', fur2, (0, -.068, .198), .032, (1.15, .8, .9)), ('nz', dk, (0, -.092, .208), .0095, (1.2, .8, .9)), ('y1', dk, (.030, -.072, .230), .0075, (1, .7, 1.1)), ('y2', dk, (-.030, -.072, .230), .0075, (1, .7, 1.1)), ('l1', fur, (.060, -.080, .030), .038, (.9, 1.3, .9)), ('l2', fur, (-.060, -.080, .030), .038, (.9, 1.3, .9)), ('f1', fur2, (.060, -.128, .032), .024, (1, .4, 1)), ('f2', fur2, (-.060, -.128, .032), .024, (1, .4, 1)), ('a1', fur, (.084, -.030, .120), .030, (.9, .9, 1.6)), ('a2', fur, (-.084, -.030, .120), .030, (.9, .9, 1.6))): o = ball('bear', g, m, r, p, k, 10, 18); o.matrix_world = Mw @ M.Translation(p) @ M.Diagonal((*k, 1))
    if bow:
        bm = mat('bow' + bow, bow, .6)
        for sx in (-1, 1): o = ball('bow', g, bm, .022, (sx * .024, -.066, .150), (1.2, .5, .8), 8, 14); o.matrix_world = Mw @ M.Translation((sx * .024, -.066, .150)) @ M.Diagonal((1.2, .5, .8, 1))
        o = ball('bow', g, bm, .009, (0, -.074, .150)); o.matrix_world = Mw @ M.Translation((0, -.074, .150))

def succ(g, x, y, z, kind, s=1., pot='e8a48a'):
    '多肉：0 莲座 1 玉露串 2 小仙人球带花 3 垂盆'
    pm = mat('pot' + pot, pot, .55, 'speck', scale=5); lathe('pot', g, pm, [(0, 0), (.026 * s, 0), (.034 * s, .044 * s), (.037 * s, .046 * s), (.037 * s, .053 * s), (.033 * s, .053 * s), (.031 * s, .044 * s), (0, .044 * s)], (x, y, z), 28); lathe('soil', g, mat('soil', '7a5c48', .95, 'speck', '5c4334', scale=12), [(0, .0455 * s), (.031 * s, .0455 * s)], (x, y, z), 20); zz = z + .046 * s
    if kind == 0:
        m, m2 = mat('suA', 'a9cba0', .5, 'speck', '86b08a', scale=9), mat('suB', 'd9a8a8', .5, 'speck', 'b9c4a4', scale=9)
        for i in range(26):
            a = i * 2.39996; k = (i + 1) / 26; r = .036 * s * k ** .8; up = 1.25 - .95 * k; L_ = .020 * s * (.45 + .75 * k)
            grid('sul', g, m if i < 18 else m2, 4, 5, lambda u, v, a=a, r=r, up=up, L_=L_: (lambda q, h, w: (x + q * math.cos(a) - w * math.sin(a), y + q * math.sin(a) + w * math.cos(a), zz + h))(r * .35 + v * L_ * math.cos(up) * 1.5, .004 * s + v * L_ * math.sin(up) * 1.5 + .006 * s * (1 - k), .017 * s * (.5 + .8 * k) * math.sin(math.pi * min(1, .15 + v * .8)) ** .6 * (u - .5)), .0022 * s)
    elif kind == 1:
        m = mat('suC', '9cc48c', .4, 'speck', '78a870', scale=9)
        for i in range(30): a = i * 2.39996; r = .024 * s * math.sqrt((i + .5) / 30); h = (.030 - 14 * r * r) * s + .004; ball('suc', g, m, .0068 * s, (x + r * math.cos(a), y + r * math.sin(a), zz + max(.004, h) - .011 * s), (1, 1, 1.35), 6, 10)
    elif kind == 2:
        m = mat('suD', '7fae7a', .6, 'speck', '5f9060', scale=9); ball('sud', g, m, .030 * s, (x, y, zz + .024 * s), (1, 1, 1.05), 12, 24); w = mat('spine', 'fbf6e4', .8)
        for i in range(70): a = i * 2.39996; b = 1.45 - 1.7 * (i / 70); p = V((math.cos(a) * math.cos(b), math.sin(a) * math.cos(b), math.sin(b))); c = V((x, y, zz + .024 * s)); tube('spn', g, w, [c + p * .029 * s, c + p * .033 * s, c + p * .037 * s], .0004, 4, res=1)
        for i in range(8): a = i * .785; ball('sufl', g, mat('sufl', 'f7a0b8', .6), .0052 * s, (x + .006 * s * math.cos(a), y + .006 * s * math.sin(a), zz + .057 * s), (1, 1, .6), 6, 8)
        ball('sufc', g, mat('sufc', 'fbe08a', .6), .0040 * s, (x, y, zz + .060 * s), n=6, seg=8)
    else:
        m = mat('suE', '8fc0a8', .5, 'speck', '6fa48c', scale=9)
        for i in range(9):
            a = i * .7 + .2; L_ = (.022 + .010 * (i % 3)) * s; pts = [V((x, y, zz)), V((x + .032 * s * math.cos(a), y + .032 * s * math.sin(a), zz + .012 * s)), V((x + .043 * s * math.cos(a), y + .043 * s * math.sin(a), zz - L_ * .4)), V((x + .043 * s * math.cos(a), y + .043 * s * math.sin(a), zz - L_))]; tube('sue', g, m, pts, .0012 * s, 5)
            for j in range(9): t = .25 + j * .085; k = t * 3; q = int(min(k, 2)); p = pts[q].lerp(pts[q + 1], k - q); ball('sueb', g, m, .0048 * s, p, (1, 1, 1), 6, 8)

def back():
    wh = mat('white', 'fdf8ee', .55); bi = mat('birch', 'ecd5ae', .55, 'wood', 'dcc094', scale=.9); pk = mat('pink', 'f3b8b0', .55); mt = mat('mintd', 'b4d4bc', .55); br = mat('brass', 'd0a860', .3); dk = mat('dark', '3a2a26', .35)
    # ---- 左边：绘本玩具架 ----
    X0, X1, D = -2.42, -1.80, .30; lv = [.05, .40, .76, 1.10, 1.44]; shelf('back', X0, X1, WALL_Y - .015, D, lv, wh, mat('shb', 'f7e3cf', .8)); yf = WALL_Y - .28; PB = ['f2a08a', 'f7cf6a', '9cc8dc', 'b4d4a0', 'f3b8c4', 'c8b4e4', 'fdf0d0', '7fb8b0', 'e8785f']
    spines('back', X0 + .03, X1 - .16, yf, lv[2] + .012, .20, .28, .2, PB, seed=2, gild=.4); spines('back', X0 + .20, X1 - .03, yf, lv[1] + .012, .19, .28, .2, PB, seed=7, gild=.4); bear('back', (X0 + .16, yf + .10, lv[3] + .012), .82, .15, bow='e2574a'); bear('back', (X0 + .40, yf + .11, lv[3] + .012), .66, -.1, 'f1e2cc', 'fffaf0', '8fb8dc')
    for i, c in enumerate(('f3b8b0', 'b4d4bc')): box('bin', 'back', mat('bin' + c, c, .95, 'weave', scale=1.3), (X0 + .17 + i * .29, WALL_Y - .17, lv[0] + .12), (.26, .26, .21), .02, 3)
    for i, (c, x, z, r) in enumerate((('e8785f', 0, 0, .1), ('7fb8b0', .062, 0, -.05), ('f7cf6a', .031, .05, .3))): box('blk', 'back', mat('blk' + c, c, .5), (X0 + .06 + x, yf + .06, lv[1] + .037 + z), (.048, .048, .048), .004, 2, (0, 0, r))
    for i in range(5): c = ('e8785f', 'f7cf6a', 'b4d4a0', '9cc8dc', 'c8b4e4')[i]; lathe('ring', 'back', mat('blk' + c, c, .5), [(.010, 0), (.046 - i * .006, .002), (.050 - i * .006, .012), (.046 - i * .006, .022), (.010, .024)], (X1 - .085, yf + .08, lv[2] + .012 + i * .024), 28)
    ball('ringt', 'back', mat('blke8785f', 'e8785f'), .017, (X1 - .085, yf + .08, lv[2] + .150)); stack('back', X0 + .30, WALL_Y - .16, lv[4] + .012, 3, .18, .24, .1); lathe('jarp', 'back', mat('jarp', 'cfe0dc', .15), [(0, 0), (.042, 0), (.045, .006), (.045, .10), (.040, .112), (0, .112)], (X1 - .10, WALL_Y - .15, lv[4] + .012), 28)
    for i in range(26): a = i * 2.4; r = .036 * ((i % 7) / 7) ** .5; box('star', 'back', mat('blk' + PB[i % 5] if False else 'str%d' % (i % 5), PB[i % 9], .5), (X1 - .10 + r * math.cos(a), WALL_Y - .15 + r * math.sin(a) * .9 - .004, lv[4] + .118 + .004 * (i % 4)), (.012, .012, .008), .003, 1, (a, a * .5, a))
    # ---- 窗台：一排多肉 ----
    zs = WIN[2]; x = WIN[0] - .62
    for i, (k, s_, c) in enumerate(((0, 1.25, 'e8a48a'), (2, 1.15, 'fdf0d8'), (3, 1.2, 'b4d4bc'), (1, 1.2, 'f3b8b0'), (0, 1.1, '9cc8dc'), (2, 1.0, 'e8a48a'), (3, 1.05, 'f7d98a'))): succ('back', x + i * .205, WALL_Y - .10 + .02 * (i % 2), zs, k, s_, c)
    # ---- 右边：烤饼干的小台子 ----
    cx0, cx1, ch = .26, 1.66, .84; c = (cx0 + cx1) / 2; box('cab', 'back', wh, (c, 1.72, ch / 2), (cx1 - cx0, .44, ch - .03), .008); box('cabt', 'back', bi, (c, 1.71, ch), (cx1 - cx0 + .04, .48, .034), .010)
    for i in range(3): w = (cx1 - cx0) / 3; x = cx0 + (i + .5) * w; box('door', 'back', pk if i != 1 else mt, (x, 1.500, ch / 2 - .005), (w - .016, .016, ch - .11), .007); box('doori', 'back', wh, (x, 1.4925, ch / 2 - .005), (w - .11, .006, ch - .23), .003); lathe('kb', 'back', br, [(0, 0), (.007, 0), (.007, .012), (.013, .018), (0, .026)], (x + (.17 if i < 2 else -.17), 1.490, ch - .20), 16, (math.pi / 2, 0, 0))
    z = ch + .017; ox = 1.40; box('oven', 'back', pk, (ox, 1.74, z + .125), (.40, .30, .235), .030, 5); box('ovg', 'back', dk, (ox - .035, 1.587, z + .120), (.255, .008, .150), .012, 3); box('ovin', 'glow', mat('ovin', '3a231a', .6, emit=.35), (ox - .035, 1.5822, z + .116), (.215, .001, .110), 0, 1); tube('ovh', 'back', br, [(ox - .14, 1.563, z + .206), (ox - .035, 1.556, z + .208), (ox + .07, 1.563, z + .206)], .005); [lathe('kn', 'back', wh, [(0, 0), (.017, 0), (.015, .018), (0, .019)], (ox + .150, 1.588, z + .075 + i * .080), 20, (math.pi / 2, 0, 0)) for i in range(2)]
    # 厨师机、面粉罐、擀面杖、晾饼干的网架
    mx = .98; m = mat('mixer', 'b4d4bc', .3); box('mxb', 'back', m, (mx, 1.75, z + .016), (.15, .25, .032), .014, 4); box('mxn', 'back', m, (mx, 1.835, z + .13), (.085, .080, .22), .030, 5); soft('mxh', 'back', m, (mx, 1.735, z + .262), (.115, .285, .105), .55, 0, 2); lathe('mxw', 'back', mat('steel', 'd4d6d4', .2), [(0, .006), (.04, .008), (.070, .050), (.078, .120), (.080, .122), (.076, .122), (.066, .050), (0, .012)], (mx, 1.685, z + .030), 36); tube('mxs', 'back', mat('steel', 'd4d6d4'), [(mx, 1.665, z + .21), (mx, 1.665, z + .17), (mx, 1.665, z + .12)], .012, 12); lathe('mxk', 'back', br, [(0, 0), (.011, 0), (.011, .012), (0, .013)], (mx + .056, 1.80, z + .255), 14, (0, math.pi / 2, 0))
    for i, (cc, h, r) in enumerate((('fdf0d8', .19, .058), ('f7d98a', .15, .050), ('f3b8b0', .12, .044))): X_ = .345 + i * .125; lathe('can', 'back', mat('can' + cc, cc, .4), [(0, 0), (r - .004, 0), (r, .005), (r, h - .02), (0, h - .02)], (X_, 1.80, z), 32); lathe('canl', 'back', bi, [(0, h - .02), (r + .002, h - .02), (r + .002, h), (.010, h + .002), (.010, h + .014), (0, h + .015)], (X_, 1.80, z), 32); box('canb', 'back', wh, (X_, 1.80 - r - .0004, z + h * .45), (r * 1.0, .002, h * .28), .001, 1)
    tube('rpn', 'back', bi, [(.36, 1.585, z + .024), (.50, 1.570, z + .024), (.64, 1.555, z + .024)], .024, 18); [tube('rph', 'back', pk, [(a, b, z + .024), ((a + a2) / 2, (b + b2) / 2, z + .024), (a2, b2, z + .024)], .0095, 12) for a, b, a2, b2 in ((.300, 1.592, .36, 1.585), (.64, 1.555, .700, 1.548))]
    ck = mat('ck', 'd9a868', .85, 'speck', 'c08a4c', scale=9)
    for i in range(6): x, y = .800 + (i % 3) * .001, 1.62; 
    img('wn_recipe', 'back', (.42, WALL_Y - .008, 1.13), .12, .16, (0, .04, 0)); 
    for i in range(4): x = .90 + i * .06 if False else 0
    # 墙上：小朋友的画夹在绳子上、小红花表、照片
    rope = [(.30, WALL_Y - .014, 1.745), (.98, WALL_Y - .014, 1.690), (1.68, WALL_Y - .014, 1.745)]; tube('rope', 'back', mat('rope', 'c9a878', .9), rope, .0022, 5)
    for n, x, zz, w, h, r in (('wn_kid_a', .445, 1.595, .250, .190, .03), ('wn_kid_b', .735, 1.575, .180, .225, -.03), ('wn_kid_c', 1.040, 1.580, .250, .190, .02), ('wn_kid_d', 1.340, 1.590, .195, .195, -.04)): img(n, 'back', (x, WALL_Y - .010, zz), w, h, (0, r, 0)); [box('peg', 'back', (pk, mt)[i], (x + s * w * .32, WALL_Y - .020, zz + h / 2 + .004), (.010, .012, .036), .002, 1) for i, s in enumerate((-1, 1))]
    img('wn_stars', 'back', (.735, WALL_Y - .008, 1.255), .30, .231, (0, -.02, 0)); img('wn_ph_a', 'back', (1.075, WALL_Y - .008, 1.285), .125, .121, (0, .05, 0)); img('wn_ph_b', 'back', (1.235, WALL_Y - .008, 1.265), .125, .121, (0, -.06, 0))
    # 围裙挂在右边
    box('hook', 'back', bi, (2.06, WALL_Y - .012, 1.66), (.50, .022, .06), .006); [tube('hk', 'back', br, [(x, WALL_Y - .02, 1.655), (x, WALL_Y - .06, 1.645), (x, WALL_Y - .065, 1.675)], .005) for x in (1.90, 2.06, 2.22)]
    ap = mat('apr', 'f7d98a', .95, 'weave', 'eec974'); f = lambda u, v: (2.06 + (u - .5) * (.20 + .26 * min(1, (1 - v) * 1.7)), WALL_Y - .050 - .012 * math.sin(u * 19) * (1 - v) - .010 * math.sin(math.pi * u), .86 + .66 * v); grid('apron', 'back', ap, 40, 20, f); box('aprp', 'back', mat('aprp', 'fdf8ee', .95, 'weave'), (2.06, WALL_Y - .078, 1.14), (.17, .006, .13), .010, 2); tube('apst', 'back', ap, [(1.975, WALL_Y - .052, 1.51), (2.04, WALL_Y - .062, 1.60), (2.06, WALL_Y - .062, 1.655), (2.08, WALL_Y - .062, 1.60), (2.145, WALL_Y - .052, 1.51)], .005)
    # 彩旗
    fl = [(-1.72, 2.46), (-.40, 2.40), (.95, 2.36), (2.40, 2.46)]; k = 0; zr = lambda x: 2.44 - .11 * (1 - ((x - .34) / 2.05) ** 2)
    tube('flr', 'back', mat('rope', 'c9a878'), [(x, WALL_Y - .015, zr(x)) for x in (-1.70, -.70, .34, 1.40, 2.40)], .0024, 5)
    for i in range(17): x = -1.62 + i * .245; c = PB[(i * 2) % 9]; me = [(x - .060, WALL_Y - .018, zr(x - .06)), (x + .060, WALL_Y - .018, zr(x + .06)), (x, WALL_Y - .022, zr(x) - .15)]; common._faces('flag', 'back', mat('flag' + c, c, .8, 'weave'), me, [(0, 2, 1)])
    # ---- 右墙：电子琴 ----
    kx, ky, L_ = 2.18, .42, 1.18; box('kbd', 'back', wh, (kx, ky, .74), (.30, L_, .075), .014, 3)
    for i in range(29): box('wk', 'back', mat('ivory', 'fffcf2', .35), (kx - .085, ky - L_ / 2 + .06 + i * .0372, .782), (.125, .0352, .014), .002, 1)
    for i in range(28):
        if i % 7 not in (2, 6): box('bkk', 'back', mat('ebony', '2a2628', .3), (kx - .060, ky - L_ / 2 + .06 + (i + .5) * .0372, .793), (.080, .018, .014), .002, 1)
    for y in (ky - L_ * .36, ky + L_ * .36): [box('kl', 'back', bi, (kx + s * .10, y, .35), (.030, .030, .70), .006, 2, (0, 0, 0)) for s in (-1, 1)]; box('klb', 'back', bi, (kx, y, .10), (.22, .026, .026), .005)
    img('wn_score', 'back', (kx + .060, ky, .925), .17, .231, (-.22, 0, -math.pi / 2)); box('scs', 'back', wh, (kx + .068, ky, .925), (.008, .34, .24), .003, 1, (0, .22, 0)); cylm('stl', 'back', bi, .17, .035, (1.72, ky, .42), 36); [tube('stll', 'back', bi, [(1.72 + .10 * math.cos(a), ky + .10 * math.sin(a), .42), (1.72 + .13 * math.cos(a), ky + .13 * math.sin(a), .2), (1.72 + .15 * math.cos(a), ky + .15 * math.sin(a), 0)], .012, 10) for a in (i * math.pi / 2 + .4 for i in range(4))]; soft('stlc', 'back', mat('stlc', 'f3b8b0', .95, 'weave', 'e8a6a0'), (1.72, ky, .475), (.33, .33, .06), .5, .004, 3)
    # 地上的大熊、云朵靠垫；吊灯
    bear('back', (-1.50, 1.30, 0), 2.35, .25, 'd9b48a', 'f7ead2', 'e8785f'); soft('cush', 'back', mat('cush', 'fdf4e6', .95, 'weave', 'f2e6d2'), (-2.05, 1.18, .13), (.52, .40, .24), .8, .012, 9, (.1, 0, .3))
    sh = mat('lsh', 'f7dcc8', .8, 'weave', 'efccb4'); tube('cord', 'back', mat('cord', 'e4d2b8', .6), [(.98, .78, 2.22), (.98, .78, 2.45), (.98, .78, TOP)], .003); lathe('shade', 'back', sh, [(.045, .22), (.10, .19), (.185, .0), (.188, -.006), (.181, .0), (.096, .185), (.04, .21)], (.98, .78, 2.00), 40); ball('lbulb', 'glow', mat('lampb', 'ffe6b8', .5, emit=8.), .038, (.98, .78, 2.05))
    P = bulbs('back', [(-1.72, WALL_Y - .02, 2.41), (-1.70, WALL_Y - .03, 1.90), (-1.71, WALL_Y - .03, 1.30)], .0, .12); P += bulbs('back', [(.26, WALL_Y - .02, 1.86), (.98, WALL_Y - .02, 1.93), (1.72, WALL_Y - .02, 1.86)], .035, .105)
    return P

def near():
    wh = mat('white', 'fdf8ee'); bi = mat('birch', 'ecd5ae'); pk = mat('pink', 'f3b8b0'); mt = mat('mintd', 'b4d4bc'); br = mat('brass', 'd0a860'); top = mat('topw', 'f7ead0', .5, 'wood', 'ecd9b6', scale=.8)
    table(top, wh, DESK, w=1.60, leg=.05); chair(wh, mat('cushp', 'f3b8b0', .95, 'weave', 'e8a6a0'), slats=2)
    # 格子桌布：斜铺一块，前面垂下来一点
    ca, cb, cc = mat('gA', 'fdf8ee', .95, 'weave', 'f5ecdc'), mat('gB', 'f8d4cc', .95, 'weave', 'f0c6be'), mat('gC', 'f0aca4', .95, 'weave', 'e69e96'); X0, X1, Y0, Y1, s = -.42, .56, -.845, -.345, .049
    nx, ny = round((X1 - X0) / s), round((Y1 - Y0) / s)
    for i in range(nx):
        for j in range(ny): m = (ca, cb, cb, cc)[(i % 2) + 2 * (j % 2)]; x, y = X0 + (i + .5) * (X1 - X0) / nx, Y0 + (j + .5) * (Y1 - Y0) / ny; common._faces('chk', 'near', m, [(x + a * .0245, y + b * .025, DESK + .0011) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1))], [(0, 1, 2, 3)])
    for j in range(5):
        for i in range(nx): m = (ca, cb, cb, cc)[(i % 2) + 2 * ((j + 1) % 2)]; x = X0 + (i + .5) * (X1 - X0) / nx; w = lambda xx, zz: -.850 - .004 * math.sin(xx * 30) * (.703 - zz) / .15; z1, z0 = DESK - j * .030 - (0 if j else -.0011), DESK - (j + 1) * .030; common._faces('chk', 'near', m, [(x - .0245, w(x - .0245, z0), z0), (x + .0245, w(x + .0245, z0), z0), (x + .0245, w(x + .0245, z1), z1), (x - .0245, w(x - .0245, z1), z1)], [(0, 1, 2, 3)])
    # 小房子夜灯
    hx_, hy_ = -.600, -.660; box('hs', 'near', wh, (hx_, hy_, DESK + .055), (.105, .085, .11), .005, 2); common._faces('hr', 'near', mat('roof', 'e8785f', .6), [(hx_ + a * .064, hy_ + b * .052, DESK + z) for a, b, z in ((-1, -1, .106), (1, -1, .106), (1, 1, .106), (-1, 1, .106), (0, -1, .165), (0, 1, .165))], [(0, 4, 5, 3), (1, 2, 5, 4), (0, 1, 4), (2, 3, 5), (0, 3, 2, 1)]); box('hch', 'near', wh, (hx_ + .030, hy_ + .01, DESK + .160), (.018, .018, .040), .002, 1)
    for a, z in ((-.026, .066), (.026, .066), (-.026, .030)): box('lbulb', 'glow', mat('winl', 'ffdf9a', .5, emit=5.), (hx_ + a, hy_ - .0432, DESK + z), (.024, .002, .024), .001, 1); [box('hm', 'near', wh, (hx_ + a, hy_ - .0448, DESK + z), sz, 0, 1) for sz in ((.0026, .002, .026), (.026, .002, .0026))]
    box('hd', 'near', mat('roof', 'e8785f'), (hx_ + .026, hy_ - .0435, DESK + .024), (.024, .003, .044), .002, 1); cylm('hbase', 'near', mat('grass', 'b4d4a0', .9, 'weave'), .085, .004, (hx_, hy_, DESK), 40)
    # 一盘小熊饼干
    px, py = .022, -.462; lathe('plate', 'near', mat('plw', 'fffaf0', .2), [(0, .002), (.050, .002), (.054, 0), (.060, .002), (.088, .011), (.091, .013), (.088, .014), (.060, .0065), (0, .006)], (px, py, DESK + .0012), 56); lathe('plr', 'near', mat('plr', 'f3b8b0', .3), [(.0885, .0140), (.0915, .0136), (.0885, .0146)], (px, py, DESK + .0012), 56)
    for i, (x, y, r, burnt) in enumerate(((-.034, -.026, .4, 0), (.030, -.036, -.3, 1), (-.048, .022, 1.2, 0), (.004, .004, -.1, 0))): z = DESK + .0085 + (.009 if i == 3 else 0); _place(cookie_parts('near', burnt), M.Translation((px + x, py + y, z)) @ M.Rotation(r, 4, 'Z'))
    # 右边：一小片多肉
    for x, y, k, s_, c in ((.425, -.500, 0, 1.15, 'e8a48a'), (.515, -.448, 1, 1.05, 'b4d4bc'), (.515, -.555, 2, 1.05, 'fdf0d8'), (.610, -.540, 0, .95, '9cc8dc')): succ('near', x, y, DESK + .009, k, s_, c)
    box('tray', 'near', bi, (.520, -.515, DESK + .0045), (.310, .215, .009), .006, 2); [box('trl', 'near', bi, (.520, -.515 + s * .104, DESK + .011), (.310, .008, .020), .003, 1) for s in (-1, 1)]
    # 手工：彩纸、剪刀、纸鹤、蜡笔、绘本
    for i, (c, r) in enumerate((('9cc8dc', .3), ('f7cf6a', .15), ('f3b8b0', -.05))): box('cp', 'near', mat('cp' + c, c, .9), (-.385, -.470, DESK + .0016 + i * .0008), (.13, .13, .0007), 0, 1, (0, 0, r))
    crane((-.395, -.455, DESK + .005), 'fdf8ee', .6); crane((-.470, -.560, DESK + .001), 'f3b8b0', -.9)
    img('wn_book', 'near', (.205, -.735, DESK + .0125), .215, .150, up(-.10)); box('wbk', 'near', mat('wbk', '7fb8b0', .5), (.205, -.735, DESK + .0062), (.224, .158, .0118), .002, 1, (0, 0, -.10))
    for i, c in enumerate(('e8785f', 'f7cf6a', '9cc8dc', 'b4d4a0')): a = -.55 + i * .22; x, y = -.200 + i * .028, -.690 + (i % 2) * .014; tube('cr', 'near', mat('blk' + c, c, .5), [(x - .036 * math.cos(a), y - .036 * math.sin(a), DESK + .0062), (x, y, DESK + .0062), (x + .026 * math.cos(a), y + .026 * math.sin(a), DESK + .0062)], .0050, 10); tube('crt', 'near', mat('blk' + c, c), [(x + .026 * math.cos(a), y + .026 * math.sin(a), DESK + .0062), (x + .036 * math.cos(a), y + .036 * math.sin(a), DESK + .0062)], .0026, 8)
    lathe('coas', 'near', mat('coasw', 'b4d4bc', .95, 'weave'), [(0, 0), (.044, 0), (.046, .0016), (.044, .0030), (0, .0030)], (*SPOT['cup'], DESK), 36)
def crane(p, c, rz):
    m = mat('crane' + c, c, .8); Mw = M.Translation(p) @ M.Rotation(rz, 4, 'Z'); V_ = [(-.012, 0, .004), (.012, 0, .004), (0, -.010, .022), (0, .010, .022), (-.040, 0, .040), (.040, 0, .043), (.046, 0, .036), (.004, -.045, .046), (.004, .045, .046), (0, 0, .030)]
    common._faces('crn', 'near', m, [Mw @ V(v) for v in V_], [(0, 1, 2), (0, 3, 1), (0, 2, 4), (0, 4, 3), (1, 5, 2), (1, 3, 5), (5, 6, 2), (2, 9, 7), (9, 2, 3), (3, 8, 9), (0, 7, 2), (1, 2, 7), (0, 3, 8), (1, 8, 3)])
def cookie_parts(g, burnt=0):
    'tiny 小熊饼干：平放，脸朝上，耳朵在 +Y'
    m = mat('ck', 'd9a868', .85, 'speck', 'c08a4c', scale=9); e = mat('ckb', '6b4028', .9) if burnt else m; dk = mat('choc', '4a2c20', .5); c2 = mat('ckl', 'eccb94', .85); F = lambda r, h: [(0, 0), (r - .002, 0), (r, .002), (r, h - .003), (r - .003, h), (0, h + .0006)]
    o = [lathe('ck', g, m, F(.0225, .009), (0, 0, 0), 32)] + [lathe('cke', g, e, F(.0088, .008), (s * .0165, .0180, 0), 20) for s in (-1, 1)] + [ball('ckn', g, c2, .0085, (0, -.0055, .0092), (1.15, .9, .28), 6, 16)] + [ball('cky', g, dk, .0021, (s * .0085, .0035, .0096), (1, 1, .6), 6, 10) for s in (-1, 1)] + [ball('ckz', g, dk, .0024, (0, -.0035, .0116), (1.3, 1, .5), 6, 10)]; return o
def _place(obs, Mw):
    for o in obs: o.matrix_world = Mw @ M.Translation(o.location) @ M.Diagonal((*o.scale, 1))

def props():
    # 热牛奶：矮胖的奶油色杯子，杯壁一只小熊
    ce = mat('mug', 'fdf3e0', .2); mk = mat('milk', 'fffdf6', .5); H_ = .088; r = lambda z: .0345 + .0025 * math.sin(math.pi * z / H_)
    cup = [lathe('c', 'p', ce, [(0, 0), (.031, 0), (r(0), .004), (r(.02), .02), (r(.045), .045), (r(.07), .07), (r(H_) - .0004, H_ - .0012), (r(H_) - .0016, H_), (r(H_) - .0036, H_ - .0014), (.0310, .070)], (0, 0, 0), 48), cylm('c', 'p', mk, .0325, .001, (0, 0, .0705), 40)]
    a0 = -math.pi / 2; w = lambda a, z, k=0.: ((r(z) + k) * math.cos(a0 + a), (r(z) + k) * math.sin(a0 + a), z); bn = mat('bmug', 'c99a68', .5); dk = mat('choc', '4a2c20')
    cup += [ball('c', 'p', bn, .0150, w(0, .043, -.0010), (1, .22, .92), 10, 18)] + [ball('c', 'p', bn, .0056, w(s * .36, .056, -.0006), (1, .3, 1), 8, 12) for s in (-1, 1)] + [ball('c', 'p', mat('ckl', 'eccb94'), .0062, w(0, .0385, .0018), (1.1, .3, .85), 8, 12)] + [ball('c', 'p', dk, .0016, w(s * .16, .0465, .0022), (1, .6, 1), 6, 8) for s in (-1, 1)] + [ball('c', 'p', dk, .0018, w(0, .0405, .0038), (1.2, .6, .9), 6, 8)]
    as_prop('cup', cup); as_prop('cookie', cookie_parts('p'))
    # 浇多肉的小水壶：壶嘴朝 +X，把手在 -X
    m = mat('wcan', '8fc4d4', .3); R_ = .031; o = [lathe('c', 'p', m, [(0, 0), (.029, 0), (R_, .003), (R_, .066), (.0285, .069), (.0265, .066), (.0265, .058), (0, .058)], (0, 0, 0), 44), lathe('c', 'p', mat('wcanw', 'fdf8ee', .4), [(R_ + .0005, .030), (R_ + .0005, .040)], (0, 0, 0), 44), tube('c', 'p', m, [(R_ - .003, 0, .014), (.052, 0, .030), (.070, 0, .064), (.083, 0, .078)], .0042, 12), lathe('c', 'p', m, [(.0045, 0), (.0100, .007), (.0100, .009), (0, .010)], (.082, 0, .0765), 20, (0, .85, 0)), tube('c', 'p', m, [(-R_ + .002, 0, .062), (-.052, 0, .066), (-.056, 0, .040), (-.048, 0, .020), (-R_ + .002, 0, .012)], .0034, 10)]
    as_prop('can', o)
    # 水：几股细细的水线，收起来的时候缩成一个点
    st = [tube('c', 'p', mat('wtr', 'dff2fa', .1), [(dx, dy, 0), (dx * 1.5 + .004, dy * 1.5, -.03), (dx * 2.0 + .006, dy * 2.0, -.075)], .0011, 6) for dx, dy in ((0, 0), (.004, .003), (-.003, .004), (.002, -.004))]; as_prop('water', [], [(q, 'e4f4fb', .45) for q in st])

def build(im=None):
    shell(); P = back(); next(i for i in bsdf(kit._mats['ovin']).inputs if i.identifier == 'Emission Color').default_value = srgb('ff9440'); near(); props(); drapes(WALL_Y, WIN, 'f8e2de', 'f0d6d2', w=.36, folds=5, rod='fdf8ee', tie=True); sheer(WALL_Y, WIN, 0, .42, 'fffdf6'); sky('sky_wennian_day', -1.25, 5.2, 7.4, 4.6, 1.95); return P

def lights(mode, P):
    begin(mode, 'sky_wennian', dict(day=('e4ecf4', .55), dusk=('9a7a88', .34), night=('2a305a', .14), late=('2b3768', .14)))
    glow('lampb', day=.9, dusk=6., night=9., late=.0)(mode); glow('winl', day=1.1, dusk=5., night=7., late=6.)(mode); glow('bulb', day=2., dusk=8., night=10., late=8.)(mode); glow('ovin', day=.2, dusk=.8, night=1.1, late=.15)(mode); glow('sky', day=1.7, dusk=1.15, night=.75, late=.70)(mode)
    bl = lambda w: [point('fb', (q[0], q[1] - .04, q[2] - .02), w, 'ffcf87', .06) for q in P[::4]]; hs = lambda w: point('house', (-.600, -.745, DESK + .055), w, 'ffc880', .04); pend = lambda w: (area('pd', (.98, .78, 1.99), (.98, .78, 0), .30, w, 'ffdcb0'), point('pu', (.98, .78, 2.12), w * .10, 'ffdcb0', .08))
    ov = lambda w: area('ov', (1.365, 1.56, .97), (1.365, .5, .85), .20, w, 'ff9440', .10)
    if mode == 'day':
        winlight(WALL_Y, WIN, 64, 'eaf3fc'); sun((.42, -1.02, -.62), 4.8, 'fff5de'); area('front', (.3, -3.2, 2.3), (0, .4, .7), 2.4, 34, 'f4f6f8'); area('top', (0, .1, 2.64), (0, .1, 0), 2.6, 24, 'f6f7f8')
    elif mode == 'dusk':
        winlight(WALL_Y, WIN, 34, 'ffb98e'); sun((.62, -1.0, -.36), 5.6, 'ff9a5e', .03); area('front', (.2, -3.2, 2.2), (0, .3, .7), 2.4, 18, 'ffd9c4'); area('top', (0, .1, 2.64), (0, .1, 0), 2.6, 10, 'f4ccb8'); hs(.5); pend(7.); bl(.5); ov(1.2)
    elif mode == 'night':
        winlight(WALL_Y, WIN, 5, '6f86d8'); pend(24.); hs(.9); bl(.8); ov(2.); area('ceil', (-.6, .3, 2.66), (-.6, .3, 0), 1.0, 10, 'ffe3bc'); area('front', (.2, -3.2, 2.1), (0, .3, .8), 2.4, 17, 'ffdcb8')
    else:
        winlight(WALL_Y, WIN, 12, '7f98ec'); sun((.40, -1.0, -.66), .9, '8fa8ff', .03); hs(1.3); bl(1.1); area('front', (.2, -3.2, 2.1), (0, .3, .8), 2.4, 7, 'c4b4cc')
TOUCH = [['plants', 'sit_water', [0.375, 0.7, 0.4], [0.665, 0.9, 0.63]]]      # 点了这块地方她会去做的动作：[名字, 动作, 盒子两角（页面坐标）]
DECOR = {'desk': [0.745, 0.45], 'floor': [1.72, -0.85, 0.86]}      # 过节的东西摆哪（页面坐标）：桌上 [x, z]，地上 [x, z, 大小]，见 assets/web/js/room-decor.js
info = lambda g3, P: info_of(globals(), g3, P)
