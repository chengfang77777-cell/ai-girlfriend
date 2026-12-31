"""苏晚的宿舍：大四，新闻传播，写论文、跑实习，爱热美式、旅行综艺、做饭烤点心，喂楼下的橘猫。"""
import os, sys, math
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
from kit import *
ART = lambda n: f'{HERE}/art/{n}.png'
BOUNDS = [-2.45, 2.45, 2.72, 2.85]          # 左墙、右墙、天花板、屋子朝镜头这边到哪（glTF 坐标）：镜头不许看到这外面
CHAIR = {"seat": 0.462, "half": 0.2, "front": 0.17, "back": -0.212, "slope": 0.1, "top": 0.9}          # 椅面、椅背在哪：长发搭在上面，不从中间穿过去
SKIN = [.965, .895, .865]          # 皮肤在这间屋子的灯光下要收一点才不过曝
WALL_Y, LEFT, RIGHT, TOP = 1.95, -2.45, 2.45, 2.72
DESK = .700
CAT = (.430, -.418, DESK + .0178); LAMP = (-.502, -.588, DESK + .350)
# 应用里的取景（glTF 坐标：x 右、y 上、z 朝镜头）
VIEW = dict(closeup=dict(pos=[-.04, 1.15, 1.25], target=[0, 1.07, 0]), half=dict(pos=[-.08, 1.17, 1.98], target=[.03, .995, 0]), full=dict(pos=[-.25, 1.34, 3.25], target=[.04, .98, -.1]))
# 每个时段里不靠贴图的那些颜色：[颜色, 强度]
LOOKS = dict(
    day=dict(bulb=['#ffe9c4', .95], lampbulb=['#f6ead2', .9], oven=['#3a231a', .8], sheer=['#ffffff', .42], glow=['#ffdca0', .12], lampGlow=['#ffe0b0', 0], dust=['#fff3d8', .55], shaft=['#fff0cc', .16], steam=['#ffffff', .10], lit=['#fff8ee', 1.0], shade=['#b9a99c', .80], dir=[-.6, .7, -.2]),
    dusk=dict(bulb=['#ffe2a8', 1], lampbulb=['#fff0cc', 1], oven=['#ff9a50', .55], sheer=['#ffd0a4', .40], glow=['#ffb765', .42], lampGlow=['#ffc27a', .34], dust=['#ffcf96', .60], shaft=['#ffab6a', .20], steam=['#ffe2c4', .12], lit=['#ffd9b0', 1.0], shade=['#93695c', .72], dir=[-.7, .6, .3]),
    night=dict(bulb=['#ffe6b4', 1], lampbulb=['#fff3d6', 1], oven=['#ff9440', .9], sheer=['#5d74b8', .30], glow=['#ffb052', .60], lampGlow=['#ffc075', .62], dust=['#ffcf96', .10], shaft=['#8fa8ee', .03], steam=['#ffd9b0', .13], lit=['#ffd2a0', 1.0], shade=['#4a3a44', .62], dir=[-.8, .6, .35]),
    late=dict(bulb=['#ffe6b4', 1], lampbulb=['#3b3430', .6], oven=['#3a231a', .3], sheer=['#7f98dc', .34], glow=['#ffb052', .72], lampGlow=['#ffc075', 0], dust=['#a9bff5', .14], shaft=['#8fa8ee', .10], steam=['#c8d2f0', .08], lit=['#c9b8c0', .72], shade=['#3a3a58', .60], dir=[.5, .7, -.3]),
)
WIN = (-1.18, 1.62, .92, 2.30)     # 窗：中心 x、宽、下沿、上沿

def shell():
    wall = mat('wall', 'efe4d2', .9, 'speck', 'e6d8c2', scale=1.2); trim = mat('trim', 'f7f1e6', .6)
    fl = [mat(f'floor{i}', c, .42, 'wood', d, scale=.8) for i, (c, d) in enumerate((('c29468', 'a87a50'), ('b98a5e', '9d7048'), ('cba07a', 'b0845c')))]
    # 地板一条条拼，错缝
    w = .118; n = int((RIGHT - LEFT) / w) + 1
    for i in range(n):
        y = -2.9 - rng.uniform(0, .8)
        while y < WALL_Y:
            L = rng.uniform(.8, 1.3); y1 = min(y + L, WALL_Y)
            box('plank', 'shell', rng.choice(fl), (LEFT + (i + .5) * w, (y + y1) / 2, -.0105), (w - .0022, y1 - y - .0022, .02), .0018, 1); y = y1
    x, ww, z0, z1 = WIN; a, b = x - ww / 2, x + ww / 2; y = WALL_Y + .09; T = .18
    for (cx, cz, sx, sz) in (((LEFT + a) / 2, TOP / 2, a - LEFT, TOP), ((b + RIGHT) / 2, TOP / 2, RIGHT - b, TOP), (x, z0 / 2, ww, z0), (x, (z1 + TOP) / 2, ww, TOP - z1)):
        box('wallb', 'shell', wall, (cx, y, cz), (sx, T, sz), 0)
    for s, X in ((-1, LEFT - .06), (1, RIGHT + .06)): box('walls', 'shell', wall, (X, -.45, TOP / 2), (.12, 4.9, TOP), 0)
    box('ceil', 'shell', mat('ceil', 'f6f0e4', .9), (0, -.45, TOP + .05), (5.1, 4.9, .1), 0)
    box('skirtb', 'shell', trim, (0, WALL_Y - .008, .05), (RIGHT - LEFT, .016, .1), .004)
    for X in (LEFT + .008, RIGHT - .008): box('skirts', 'shell', trim, (X, -.45, .05), (.016, 4.8, .1), .004)
    box('crown', 'shell', trim, (0, WALL_Y - .02, TOP - .03), (RIGHT - LEFT, .04, .06), .012)
    # 窗框、窗台
    fw = .055
    for cx, cz, sx, sz in ((a + fw / 2, (z0 + z1) / 2, fw, z1 - z0), (b - fw / 2, (z0 + z1) / 2, fw, z1 - z0), (x, z0 + fw / 2, ww, fw), (x, z1 - fw / 2, ww, fw), (x, (z0 + z1) / 2, .05, z1 - z0)):
        box('wf', 'shell', trim, (cx, WALL_Y + .07, cz), (sx, .07, sz), .006)
    for s in (-1, 1): box('mull', 'shell', trim, (x + s * ww / 4, WALL_Y + .075, z0 + (z1 - z0) * .70), (ww / 2, .03, .022), .004)
    box('sill', 'shell', trim, (x, WALL_Y - .055, z0 - .018), (ww + .16, .27, .036), .009)
    # 地毯
    rug = mat('rug', 'c9b7a0', .95, 'weave', 'b39c84', scale=.7); rug2 = mat('rug2', 'a4644f', .95, 'weave', '8e5342', scale=.7)
    box('rug', 'shell', rug, (.1, -.15, .006), (2.5, 1.75, .012), .005); 
    for s in (-1, 1): box('rugs', 'shell', rug2, (.1, -.15 + s * .74, .0126), (2.46, .06, .0012), 0, 1)

def back():
    pine = mat('pine', 'dcb98d', .55, 'wood', 'c69e6f', scale=.9); pine2 = mat('pine2', 'd1aa7c', .55, 'wood', 'ba8f60', scale=.9); white = mat('white', 'f3eee4', .6)
    # ---- 上床下桌的床架（右边）----
    X0, X1, Y0, Y1, Z = 1.02, 2.43, -.02, 1.94, 1.58
    for x in (X0, X1 - .03):
        for y in (Y0, Y1 - .035): box('post', 'back', pine, (x, y, 1.02), (.06, .06, 2.04), .008)
    for y in (Y0, Y1 - .035): box('beam', 'back', pine, ((X0 + X1) / 2, y, Z - .06), (X1 - X0, .045, .13), .008)
    for x in (X0, X1 - .03): box('beams', 'back', pine, (x, (Y0 + Y1) / 2, Z - .06), (.045, Y1 - Y0, .13), .008)
    box('deck', 'back', pine2, ((X0 + X1) / 2, (Y0 + Y1) / 2, Z - .02), (X1 - X0 - .05, Y1 - Y0 - .05, .02), .002)
    for z in (Z + .20, Z + .36):
        box('rail', 'back', pine, (X0, (Y0 + Y1) / 2 + .25, z), (.028, Y1 - Y0 - .5, .05), .008); box('railf', 'back', pine, ((X0 + X1) / 2, Y0, z), (X1 - X0, .028, .05), .008)
    # 梯子
    for y in (Y0 + .06, Y0 + .42): box('lad', 'back', pine, (X0 - .05, y, .98), (.035, .05, 1.96), .008)
    for i in range(5): box('rung', 'back', pine2, (X0 - .05, Y0 + .24, .30 + i * .30), (.034, .34, .045), .008)
    # 床品
    soft('mattress', 'back', mat('sheet', 'f2ead9', .95, 'weave', 'e6dcc8'), ((X0 + X1) / 2, (Y0 + Y1) / 2, Z + .07), (X1 - X0 - .1, Y1 - Y0 - .1, .15), .12, .004)
    soft('quilt', 'back', mat('quilt', 'c77f63', .95, 'weave', 'b56e54', scale=.6), (1.70, .62, Z + .17), (1.30, 1.22, .17), .34, .035, 3)
    soft('quilt2', 'back', mat('quiltin', 'efe2cc', .95, 'weave', 'e4d4ba'), (1.70, 1.20, Z + .20), (1.28, .26, .15), .45, .022, 5)
    soft('pillow', 'back', mat('pillow', 'f6efe1', .95, 'weave', 'eadfcb'), (1.74, 1.66, Z + .25), (.62, .40, .19), .55, .014, 8, (.35, 0, .05))
    # 小熊（坐在床头栏杆边）
    fur = mat('fur', 'b98a5c', .98, 'weave', 'a4764a', scale=1.6); fur2 = mat('fur2', 'e8cfa8', .98, 'weave', 'dcc093', scale=1.6); dk = mat('dark', '2e2622', .35)
    bx, by, bz = 1.17, .36, Z + .245; ball = lambda n, m, p, r, s=(1, 1, 1): lathe(n, 'back', m, [(math.sin(math.pi * i / 12) * r, -math.cos(math.pi * i / 12) * r) for i in range(13)], (bx + p[0], by + p[1], bz + p[2]), 20)
    for n, m, p, r in (('b', fur, (0, 0, .055), .078), ('h', fur, (-.012, -.01, .175), .064), ('e1', fur, (-.022, .040, .232), .023), ('e2', fur, (.005, -.056, .232), .023), ('sn', fur2, (-.066, -.012, .162), .028), ('nz', dk, (-.092, -.013, .170), .0085), ('y1', dk, (-.068, .016, .190), .0065), ('y2', dk, (-.063, -.040, .190), .0065), ('l1', fur, (-.075, .05, .02), .036), ('l2', fur, (-.07, -.062, .02), .036), ('a1', fur, (-.04, .075, .085), .030), ('a2', fur, (-.034, -.078, .085), .030)): ball(n, m, p, r)
    # 床架下面：衣柜 + 开放格
    box('ward', 'back', white, (2.08, 1.50, .74), (.66, .80, 1.44), .008); box('wdl', 'back', pine2, (1.742, 1.30, .74), (.016, .385, 1.38), .006); box('wdr', 'back', pine2, (1.742, 1.70, .74), (.016, .385, 1.38), .006)
    for y in (1.47, 1.53): lathe('knob', 'back', mat('brass', 'b08d4f', .35), [(0, 0), (.007, 0), (.007, .012), (.012, .018), (0, .026)], (1.733, y, .78), 16, (0, -math.pi / 2, 0))
    sx0, sx1, sy = 1.09, 1.70, 1.92
    for x in (sx0, sx1): box('sh', 'back', pine, (x, sy - .15, .74), (.022, .30, 1.44), .004)
    box('shb', 'back', white, ((sx0 + sx1) / 2, sy - .006, .74), (sx1 - sx0, .010, 1.42), 0)
    lv = (.06, .40, .74, 1.08, 1.45)
    for z in lv: box('shz', 'back', pine, ((sx0 + sx1) / 2, sy - .15, z), (sx1 - sx0, .30, .022), .003)
    books('back', sx0 + .02, sx1 - .16, sy - .29, lv[2] + .011, .18, .26, .18); books('back', sx0 + .02, sx1 - .05, sy - .29, lv[1] + .011, .2, .27, .19); books('back', sx0 + .16, sx1 - .04, sy - .29, lv[3] + .011, .17, .25, .17)
    for i, c in enumerate(('d8c6ab', 'c9b294')): box('bin', 'back', mat('bin' + c, c, .95, 'weave', scale=1.3), (sx0 + .16 + i * .29, sy - .16, lv[0] + .11), (.26, .25, .19), .012, 3)
    plant('back', sx1 - .085, sy - .16, lv[2] + .011, .75); 
    # 相机（跑采访用）
    cz = lv[3] + .011; cx = sx0 + .085; blk = mat('cam', '2b2a2c', .5, 'speck', '222123'); 
    box('cam', 'back', blk, (cx, sy - .20, cz + .035), (.115, .05, .07), .008, 3); box('camt', 'back', blk, (cx, sy - .20, cz + .076), (.042, .042, .018), .005); lathe('lens', 'back', blk, [(0, 0), (.028, 0), (.028, .03), (.031, .032), (.031, .05), (.024, .05), (.021, .044), (0, .042)], (cx, sy - .225, cz + .034), 28, (math.pi / 2, 0, 0))
    # ---- 窗和床架之间：烤点心的小柜子 ----
    cx0, cx1, cy0, ch = -.27, .86, 1.50, .82; c = (cx0 + cx1) / 2
    box('cab', 'back', white, (c, 1.725, ch / 2), (cx1 - cx0, .44, ch - .03), .008); box('cabt', 'back', pine, (c, 1.715, ch), (cx1 - cx0 + .04, .48, .032), .008)
    for i in range(3):
        x = cx0 + (i + .5) * (cx1 - cx0) / 3; box('door', 'back', mat('sage', 'a9b59c', .6, 'speck', 'a0ad92'), (x, cy0 + .002, ch / 2 - .005), ((cx1 - cx0) / 3 - .014, .016, ch - .11), .007); lathe('kb', 'back', mat('brass', 'b08d4f', .35), [(0, 0), (.006, 0), (.006, .012), (.011, .018), (0, .025)], (x + (.12 if i < 2 else -.12), cy0 - .006, ch - .16), 16, (math.pi / 2, 0, 0))
    z = ch + .016
    ov = mat('oven', 'd9c7a8', .45); box('oven', 'back', ov, (.60, 1.74, z + .115), (.38, .30, .22), .022, 4); box('ovg', 'back', mat('ovg', '3a302b', .25), (.565, 1.587, z + .112), (.245, .008, .145), .012, 3); box('ovin', 'glow', mat('ovin', '3a231a', .6, emit=.35), (.565, 1.5822, z + .108), (.205, .001, .105), 0, 1)
    tube('ovh', 'back', mat('brass', 'b08d4f', .35), [(.47, 1.565, z + .195), (.565, 1.560, z + .195), (.66, 1.565, z + .195)], .0045)
    for i in range(2): lathe('kn', 'back', mat('white', 'f3eee4', .6), [(0, 0), (.015, 0), (.013, .016), (0, .017)], (.735, 1.588, z + .075 + i * .07), 20, (math.pi / 2, 0, 0))
    # 水壶
    lathe('ket', 'back', mat('ket', '8fa9a3', .35), [(0, 0), (.066, 0), (.072, .012), (.062, .09), (.046, .135), (.042, .142), (.044, .148), (.02, .160), (.008, .163), (.010, .178), (0, .182)], (.24, 1.72, z), 36); tube('keth', 'back', mat('pine2', 'd1aa7c'), [(.302, 1.72, z + .125), (.345, 1.72, z + .115), (.350, 1.72, z + .06), (.309, 1.72, z + .035)], .007); tube('kets', 'back', mat('ket', '8fa9a3', .35), [(.185, 1.72, z + .05), (.150, 1.72, z + .085), (.128, 1.72, z + .128)], .008)
    for i, (x, h, col) in enumerate(((.02, .15, 'c98d5a'), (.105, .12, 'f0e2c4'), (-.07, .13, '6b4a35'))): 
        lathe('jar', 'back', mat('jar' + col, col, .35, 'speck', scale=6), [(0, 0), (.036, 0), (.038, .006), (.038, h - .02), (.033, h - .012), (0, h - .012)], (x, 1.78, z), 24); lathe('jl', 'back', pine2, [(0, h - .012), (.036, h - .012), (.036, h + .006), (0, h + .006)], (x, 1.78, z), 24)
    lathe('plate', 'back', white, [(0, 0), (.05, 0), (.088, .012), (.09, .016), (.05, .006), (0, .006)], (-.13, 1.62, z), 36)
    for i in range(6): a = i * 1.05; lathe('cookie', 'back', mat('cookie', 'cf9550', .9, 'speck', 'a96b33', scale=9), [(0, 0), (.021, .001), (.023, .006), (.017, .011), (0, .012)], (-.13 + .036 * math.cos(a) * (i < 5), 1.62 + .036 * math.sin(a) * (i < 5), z + .008 + (i == 5) * .010), 18)
    # 挂板：照片、海报、剪报
    picture('poster_a', 'back', ART('poster_a'), (.70, WALL_Y - .004, 1.70), .40, .5625); picture('poster_b', 'back', ART('poster_b'), (.72 - .47, WALL_Y - .004, 1.83), .30, .422, (0, .0, 0))
    ph = (('photo_cat', -.20, 1.60, .04), ('photo_sea', -.045, 1.52, -.06), ('photo_food', -.21, 1.375, -.03), ('photo_friends', .115, 1.40, .05), ('photo_night', -.03, 1.29, .03)); 
    for n, x, zz, r in ph: picture(n, 'back', ART(n), (x, WALL_Y - .006, zz), .125, .142, (0, r, 0))
    picture('clip_a', 'back', ART('clip_a'), (.29, WALL_Y - .005, 1.29), .19, .15, (0, -.03, 0)); 
    for x, zz in ((-.20, 1.664), (-.045, 1.584), (-.21, 1.440), (.115, 1.464), (-.03, 1.354), (.29, 1.358)): lathe('pin', 'back', mat('pin', 'c2573f', .4), [(0, 0), (.004, 0), (.006, .004), (0, .009)], (x, WALL_Y - .007, zz), 12, (math.pi / 2, 0, 0))
    # ---- 窗台 ----
    z0 = WIN[2]; plant('back', -1.72, WALL_Y - .06, z0, 1.15, '6c9a5a', '456f42', 'c98f6d', 20); plant('back', -.52, WALL_Y - .06, z0, .85, '7fa36f', '54784c', 'e3dccd', 14, .9, .22); stack('back', -.78, WALL_Y - .07, z0, 3, .13, .18, .2)
    # ---- 左墙：挂钩、帆布袋、外套、海报 ----
    box('hook', 'back', pine, (LEFT + .012, .95, 1.62), (.022, .80, .07), .006)
    for y in (.66, .95, 1.24): tube('hk', 'back', mat('brass', 'b08d4f', .35), [(LEFT + .02, y, 1.61), (LEFT + .065, y, 1.60), (LEFT + .07, y, 1.635)], .005)
    coat = mat('coat', 'b98f6a', .95, 'weave', 'a97f5b'); hung('coat', 'back', coat, LEFT + .095, 1.22, 1.60, .74, .36, .15, 7, 2)
    for s in (-1, 1): hung('sleeve', 'back', coat, LEFT + .13, 1.22 + s * .165, 1.46, .90, .105, .10, 4, 5 + s, 1.05)
    soft('tote', 'back', mat('tote', 'ece2cd', .95, 'weave', 'dfd2b8'), (LEFT + .055, .70, 1.17), (.055, .33, .35), .16, .004, 4)
    for s in (-.08, .08): tube('strap', 'back', mat('tote', 'ece2cd'), [(LEFT + .07, .70 + s, 1.34), (LEFT + .066, .68 + s * .4, 1.50), (LEFT + .066, .665, 1.615)], .006)
    # 落地小书堆、懒人靠垫（左后角）
    soft('bean', 'back', mat('bean', '8fa08a', .95, 'weave', '82937d'), (-1.86, 1.28, .23), (.74, .70, .48), .82, .010, 21); soft('cush', 'back', mat('cush', 'e2b264', .95, 'weave', 'd3a252'), (-1.86, 1.42, .53), (.40, .16, .38), .5, .012, 6, (-.35, 0, .15))
    stack('back', -1.36, 1.62, 0, 7, .17, .24, .1)
    # 行李箱（一到假期就想出去走）
    sc_ = mat('case', 'd9a441', .5); sx, sy2, sz = 1.98, .78, .36
    box('case', 'back', sc_, (sx, sy2, sz), (.40, .235, .60), .035, 5, (0, 0, -.18))
    for i in range(6): box('rib', 'back', mat('case2', 'c99233', .5), (sx + (i - 2.5) * .058 * math.cos(.18), sy2 - .0 - (i - 2.5) * .058 * math.sin(.18), sz), (.012, .245, .52), .005, 2, (0, 0, -.18))
    for s in (-1, 1): tube('ch', 'back', mat('metal', '3b3836', .4), [(sx + s * .075, sy2 + .07, .64), (sx + s * .075, sy2 + .07, .98)], .006); lathe('cw', 'back', mat('dark', '2e2622', .35), [(0, -.012), (.026, -.012), (.028, 0), (.026, .012), (0, .012)], (sx + s * .14, sy2 - .02 * s, .028), 20, (0, math.pi / 2, 0))
    tube('chh', 'back', mat('metal', '3b3836', .4), [(sx - .085, sy2 + .07, .985), (sx, sy2 + .07, .99), (sx + .085, sy2 + .07, .985)], .011)
    # 灯串：沿床架、沿墙
    P = bulbs('back', [(X0 - .005, Y0 - .02, Z + .40), (X0 - .005, (Y0 + Y1) / 2, Z + .40), (X0 - .005, Y1 - .05, Z + .43)], .045); P += bulbs('back', [(-.30, WALL_Y - .012, 2.12), (.32, WALL_Y - .012, 2.18), (.98, WALL_Y - .012, 2.10)], .05); P += bulbs('back', [(X0, Y0 - .02, Z + .40), (X1 - .02, Y0 - .02, Z + .40)], .05)
    return P

def near():
    oak = mat('oak', 'd2a878', .45, 'wood', 'b98c5c', scale=.8); oakd = mat('oakd', 'b98c5c', .5, 'wood', 'a07549', scale=.9); white = mat('white', 'f3eee4', .6); blk = mat('metal', '3b3836', .4)
    box('top', 'near', oak, (0, -.52, DESK - .016), (1.62, .64, .032), .008, 3)
    for x in (-.74, .74):
        for y in (-.26, -.78): box('leg', 'near', oakd, (x, y, (DESK - .03) / 2), (.05, .05, DESK - .03), .006)
    box('apr', 'near', oakd, (0, -.79, DESK - .07), (1.44, .022, .075), .004)
    for x in (-.74, .74): box('aps', 'near', oakd, (x, -.52, DESK - .07), (.022, .48, .075), .004)
    # 椅子
    seat = mat('seat', 'c9a27a', .5, 'wood', 'b1885f'); cu = mat('cushion', '9aa88f', .95, 'weave', '86957b')
    box('seat', 'near', seat, (0, .03, .405), (.44, .42, .028), .012, 3); soft('cush2', 'near', cu, (0, .02, .437), (.42, .40, .05), .3, .004)
    for x in (-.19, .19):
        for y in (-.15, .21): box('cl', 'near', seat, (x, y, .20), (.034, .034, .40), .008)
        box('cb', 'near', seat, (x, .225, .66), (.032, .026, .52), .008, 2, (-.10, 0, 0))
    for z in (.62, .74, .86): box('slat', 'near', seat, (0, .225 + (z - .66) * .10, z), (.38, .016, .055), .007, 3, (-.10, 0, 0))
    # 台灯（画面左前）
    lx, ly = -.63, -.62; g = mat('lampg', '4d6b5c', .35)
    lathe('lb', 'near', g, [(0, 0), (.072, 0), (.075, .006), (.068, .016), (.016, .022), (.0085, .03), (.0085, .05)], (lx, ly, DESK), 40)
    tube('ls', 'near', mat('brass', 'b08d4f', .35), [(lx, ly, DESK + .04), (lx - .02, ly + .01, DESK + .22), (lx + .02, ly + .02, DESK + .36), (lx + .10, ly + .03, DESK + .405)], .0062, 12)
    lathe('lsd', 'near', g, [(.018, .075), (.022, .070), (.036, .050), (.078, .0), (.0765, .0), (.034, .047), (.0, .062)], (lx + .125, ly + .032, DESK + .342), 44, (0, .22, 0)); lathe('lbulb', 'glow', mat('lampb', 'ffdf9e', .5, emit=14.), [(0, -.018), (.016, -.012), (.022, .004), (.014, .024), (0, .028)], (lx + .128, ly + .032, DESK + .362), 20)
    # 论文、笔、便利贴
    picture('paper_a', 'near', ART('paper_a'), (.075, -.42, DESK + .0052), .21, .297, (-math.pi / 2, 0, math.pi + .10)); 
    for i in range(4): box('sheet', 'near', mat('sheet_', 'faf8f2', .9), (.075 + i * .003, -.42 - i * .002, DESK + .0006 + i * .0011), (.21, .297, .0009), 0, 1, (0, 0, .10 + i * .012))
    for n, x, y, r in (('note_a', -.345, -.70, .15), ('note_c', -.28, -.735, -.1)): picture(n, 'near', ART(n), (x, y, DESK + .0016), .062, .062, (-math.pi / 2, 0, math.pi + r))
    # 笔筒
    lathe('ph', 'near', mat('cer', 'd98e6f', .5, 'speck', 'cc7f5f', scale=5), [(0, 0), (.034, 0), (.036, .004), (.036, .092), (.0325, .092), (.032, .008), (0, .008)], (-.46, -.73, DESK), 32)
    for i, c in enumerate(('3f5f73', 'c2573f', 'e2b264', '2e2622', '7fa36f')): a = i * 1.3; tube('pen', 'near', mat('pen' + c, c, .4), [(-.46 + .012 * math.cos(a), -.73 + .012 * math.sin(a), DESK + .012), (-.46 + .034 * math.cos(a), -.73 + .034 * math.sin(a), DESK + .150 + .008 * (i % 3))], .0038, 8)
    # 右边：一摞书、合上的电脑（猫睡在上面）
    lap = mat('lap', 'b9bcc0', .35); box('lap', 'near', lap, (.458, -.408, DESK + .009), (.315, .222, .017), .007, 3, (0, 0, math.pi / 2 - .62)); 
    z = stack('near', .67, -.745, DESK, 3, .15, .20, .5)
    # 手机
    box('phone', 'near', mat('phone', '2d3036', .25), (-.375, -.44, DESK + .0045), (.074, .152, .008), .0035, 3, (0, 0, .22)); 
    lathe('coas', 'near', mat('cork', 'c49a6c', .9, 'speck', 'ab7f50', scale=9), [(0, 0), (.046, 0), (.047, .002), (.046, .004), (0, .004)], (-.150, -.474, DESK), 36)
    plant('near', .74, -.60, DESK, .62, '7fa36f', '54784c', 'efe7d8', 12, .4, .34)

import kit, cat as _cat
def cat(): _cat.build(CAT)        # 橘猫：趴在合上的电脑上打盹

from common import over_sill
def curtains():
    m = mat('curt', 'fdf4e4', .9, 'weave', 'f7e8d0', scale=.8); x, ww, z0, z1 = WIN; rod = mat('brass', 'b08d4f', .35)
    tube('rod', 'shell', rod, [(x - ww / 2 - .22, WALL_Y - .085, z1 + .10), (x, WALL_Y - .085, z1 + .10), (x + ww / 2 + .20, WALL_Y - .085, z1 + .10)], .009)
    for s, X in ((-1, x - ww / 2 - .02), (1, x + ww / 2 + .0)):
        def f(u, v, s=s, X=X):
            wd = .40 + .05 * (1 - v); p = u * 2 * math.pi * 5.5; d = .026 + .012 * (1 - v)
            z = .30 + (z1 + .09 - .30) * v; return (X + (u - .5) * wd + .008 * math.sin(p * .5), WALL_Y - .085 - over_sill(z, z0, z1 + .09) + d * math.sin(p) + .010 * math.sin(p * .37 + s), .30 + (z1 + .09 - .30) * v)
        grid('curt', 'curtain', m, 66, 24, f)
    # 薄纱
    sh = mat('sheer', 'fffaf0', .9)
    grid('sheer', 'curtain', sh, 60, 20, lambda u, v: (x - ww / 2 + u * ww * .46, WALL_Y - .035 + .013 * math.sin(u * 2 * math.pi * 8) + .006 * math.sin(u * 23), z0 + .02 + (z1 + .07 - z0) * v)).name = 'sheer'

def sky(img=None):
    x, ww, z0, z1 = WIN
    m = mat('sky', 'cfe6f5', 1, 'image' if img else None, image=img, emit=1.) 
    o = grid('sky', 'sky', m, 1, 1, lambda u, v: (x - .6 + (u - .5) * 7.4, 5.2, 2.05 + (v - .5) * 4.6)); o.visible_shadow = False; return o

def build(img=None):
    shell(); P = back(); next(i for i in bsdf(kit._mats['ovin']).inputs if i.identifier == 'Emission Color').default_value = srgb('ff9440'); near(); cat(); curtains(); sky(img); return P

# ---------------------------------------------------------------- 三套光
def area(name, loc, target, size, power, color, size_y=None, spread=None):
    l = bpy.data.lights.new(name, 'AREA'); l.shape = 'RECTANGLE'; l.size = size; l.size_y = size_y or size; l.energy = power; l.color = srgb(color)[:3]
    if spread: l.spread = spread
    o = bpy.data.objects.new(name, l); bpy.context.scene.collection.objects.link(o); o.location = loc; o.rotation_euler = (V(target) - V(loc)).to_track_quat('-Z', 'Y').to_euler(); o['light'] = 1; return o
def point(name, loc, power, color, r=.03):
    l = bpy.data.lights.new(name, 'POINT'); l.energy = power; l.color = srgb(color)[:3]; l.shadow_soft_size = r; o = bpy.data.objects.new(name, l); bpy.context.scene.collection.objects.link(o); o.location = loc; o['light'] = 1; return o

def lights(mode, P):
    sc = bpy.context.scene
    for n in kit._mats['sky'].node_tree.nodes:
        if n.type == 'TEX_IMAGE': n.image = bpy.data.images.load(ART('sky_' + ('night' if mode == 'late' else mode)), check_existing=True)
    for o in [o for o in bpy.data.objects if o.get('light')]: bpy.data.objects.remove(o)
    x, ww, z0, z1 = WIN; zc = (z0 + z1) / 2; w = bpy.data.worlds.new('w'); sc.world = w; w.use_nodes = True
    bg = next((n for n in w.node_tree.nodes if n.type == 'BACKGROUND'), None)
    amb = {'day': ('dfeaf5', .30), 'dusk': ('e8c3b4', .16), 'night': ('5a6a9a', .035), 'late': ('4a5a90', .03)}[mode]; bg.inputs[0].default_value = srgb(amb[0]); bg.inputs[1].default_value = amb[1]
    W = lambda p, c: area('win', (x, WALL_Y + .20, zc), (x + .25, -1, .5), ww, p, c, z1 - z0)
    F = lambda p, c: area('fill', (.3, -3.3, 2.3), (0, .4, .9), 2.6, p, c, 1.8)
    def sun(dirv, e, c, a):
        l = bpy.data.lights.new('sun', 'SUN'); l.energy = e; l.color = srgb(c)[:3]; l.angle = a; o = bpy.data.objects.new('sun', l); sc.collection.objects.link(o); o.rotation_euler = V(dirv).to_track_quat('-Z', 'Y').to_euler(); o['light'] = 1
    lamp = LAMP
    if mode == 'day': W(125, 'eef5ff'); F(56, 'fff3e4'); sun((.40, -1, -.46), 7.5, 'ffeccb', .010)
    elif mode == 'dusk':
        W(46, 'ffc79a'); F(20, 'f6cdb8'); sun((.50, -1, -.30), 5., 'ff9a52', .02); point('lamp', lamp, 8, 'ffc98a', .02)
        for p in P[::2]: point('b', p + V((0, -.02, 0)), .16, 'ffbf73', .012)
    elif mode == 'late':         # 深夜：台灯关了，只留小灯串和月光
        W(20, '8aa6ea'); F(7, 'a3aade'); sun((.35, -1, -.62), .9, 'a9bff5', .02); point('ov', (.565, 1.50, .95), .15, 'ff9a4a', .05)
        for p in P: point('b', p + V((0, -.02, 0)), .75, 'ffb060', .012)
    else:
        W(11, '7f9ce0'); F(8.5, 'b3b6da'); point('lamp', lamp, 21, 'ffc98c', .02); area('lampd', (lamp[0] + .02, lamp[1], lamp[2] - .02), (-.10, -.44, DESK), .06, 5, 'ffcf96'); point('ov', (.565, 1.50, .95), .5, 'ff9a4a', .05)
        for p in P: point('b', p + V((0, -.02, 0)), .55, 'ffb866', .012)
    for n, k in (('bulb', {'day': 1.2, 'dusk': 6, 'night': 9, 'late': 9}), ('lampb', {'day': .8, 'dusk': 12, 'night': 14, 'late': 0}), ('ovin', {'day': .1, 'dusk': .5, 'night': .9, 'late': .1})):
        if n in kit._mats: next(i for i in bsdf(kit._mats[n]).inputs if i.identifier == 'Emission Strength').default_value = k[mode]
