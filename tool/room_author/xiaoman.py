"""林小满的宿舍：大一，羽毛球社主力，重辣外卖、奶茶、手游冲分。乱得很有生活气。"""
from common import *
ROOM_ID = 'xiaoman'; WALL_Y, LEFT, RIGHT, TOP, DESK = 1.95, -2.45, 2.45, 2.72, .700
WINS = [(1.36, 1.32, .95, 2.30)]; WIN = WINS[0]; LAMPS = [(-.522, -.626, DESK + .300)]; SUN = [-.42, -.46, 1]; BED_X = -.9; SIZE = {'art': 2048}
SKIRT = [[0], [0], [10]]; SKIN = [.955, .875, .845]; STEAMS = [(.440, -.545, DESK + .075, .8)]; VIEW = views()
BOUNDS = [-2.45, 2.45, 2.72, 3.05]          # 左墙、右墙、天花板、屋子朝镜头这边到哪（glTF 坐标）：镜头不许看到这外面
CHAIR = {"seat": 0.462, "half": 0.2, "front": 0.17, "back": -0.212, "slope": 0.1, "top": 0.9}          # 椅面、椅背在哪：长发搭在上面，不从中间穿过去
HABITS = dict(day={'sit_game': 5, 'sit_sip': 4, 'sit_shuttle': 4, 'sit_window': 2, 'sit_stretch': 2, 'sit_chin': 1}, dusk={'sit_shuttle': 4, 'sit_game': 4, 'sit_sip': 3, 'sit_window': 3, 'sit_stretch': 2}, night={'sit_game': 6, 'sit_sip': 4, 'sit_shuttle': 2, 'sit_chin': 2, 'sit_stretch': 1, 'sit_yawn': 1}, late={'sit_chin': 4, 'sit_game': 4, 'sit_stretch': 2, 'sit_window': 1, 'sit_yawn': 3})
LIGHT = dict(day=dict(key=['#fff8ec', 1.74, [.8, 1.7, 2.8]], rim=['#fff3d8', .75, [1.1, 1.0, -1.8]]), dusk=dict(rim=['#ffb482', .78, [1.1, .8, -1.7]]), night=dict(rim=['#8fa4e8', .80, [.9, 1.2, -1.5]]), late=dict(key=['#e6d2cc', 1.12, [-1.2, 1.5, 2.0]], rim=['#9db6ff', .95, [1.0, 1.2, -1.6]]))
LOOKS = looks(day=dict(dir=[.6, .7, .5]), late=dict(dir=[.6, .7, .3]))
SPOT = {'cup': (-.150, -.474), 'phone': (.085, -.455), 'shuttle': (-.335, -.395)}
CAMS = {'l': ((.9, -1.5, 1.35), (-1.3, 1.4, 1.0)), 'r': ((-.9, -1.4, 1.3), (1.2, 1.6, 1.0)), 'd': ((.1, -1.45, 1.35), (0, -.45, .74))}

def shell():
    planks(LEFT, RIGHT, WALL_Y, (('d8b88c', 'c39d6c'), ('cfad7e', 'b88f5f'), ('dfc299', 'caa678')))
    walls(LEFT, RIGHT, WALL_Y, TOP, 'eef0e4', 'e4e8d8', 'fbf9f2', WINS, 'f8f6ee', side=('cfe3da', 'c2d8ce')); window(WALL_Y, WIN, 'fbf9f2', 2, (.70,))
    box('rug', 'shell', mat('rug', 'f3c94f', .95, 'weave', 'e4b338', scale=.7), (.15, -.10, .006), (2.3, 1.8, .012), .005)
    for i in range(5): box('rugs', 'shell', mat('rugs', 'fbf4e2', .95, 'weave', 'eee2c6', scale=.7), (.15 - .92 + i * .46, -.10, .0126), (.10, 1.78, .0012), 0, 1)

def back():
    met = mat('bedm', '6fb3a8', .45); white = mat('white', 'f6f3ea', .6); birch = mat('birch', 'e6cda2', .55, 'wood', 'd4b482', scale=.9); red = mat('red', 'd9503f', .6); dk = mat('dark', '2c2a30', .4); yl = mat('yl', 'f2bf3c', .6)
    # ---- 左边的上床下桌（薄荷绿铁架） ----
    X0, X1, Y0, Y1, Z = -2.42, -1.18, .02, 1.92, 1.58
    for x in (X0 + .03, X1):
        for y in (Y0, Y1 - .035): box('post', 'back', met, (x, y, 1.03), (.05, .05, 2.06), .010)
    for y in (Y0, Y1 - .035): box('beam', 'back', met, ((X0 + X1) / 2, y, Z - .06), (X1 - X0, .04, .11), .008)
    for x in (X0 + .03, X1): box('beams', 'back', met, (x, (Y0 + Y1) / 2, Z - .06), (.04, Y1 - Y0, .11), .008)
    box('deck', 'back', birch, ((X0 + X1) / 2, (Y0 + Y1) / 2, Z - .02), (X1 - X0 - .05, Y1 - Y0 - .05, .02), .002)
    for z in (Z + .19, Z + .35): tube('rail', 'back', met, [(X1, Y0 + .52, z), (X1, (Y0 + Y1) / 2, z), (X1, Y1 - .04, z)], .014, 12); tube('railf', 'back', met, [(X0, Y0, z), ((X0 + X1) / 2, Y0, z), (X1, Y0, z)], .014, 12)
    for y in (Y0 + .07, Y0 + .43): tube('lad', 'back', met, [(X1 + .10, y, .02), (X1 + .06, y, .95), (X1 + .02, y, 1.98)], .015, 12)
    for i in range(5): box('rung', 'back', birch, (X1 + .09 - i * .015, Y0 + .25, .30 + i * .30), (.055, .34, .026), .008)
    soft('mattress', 'back', mat('sheet', 'f7f1df', .95, 'weave', 'ebe2cb'), ((X0 + X1) / 2, (Y0 + Y1) / 2, Z + .07), (X1 - X0 - .1, Y1 - Y0 - .1, .15), .12, .004)
    soft('quilt', 'back', mat('quilt', '7fc4d2', .95, 'weave', '66adbd', scale=.6), ((X0 + X1) / 2 + .03, .62, Z + .19), (1.16, 1.10, .22), .40, .055, 13, (0, .05, .08)); soft('quilt2', 'back', mat('quiltin', 'f8d267', .95, 'weave', 'ecc04e'), ((X0 + X1) / 2 + .04, 1.16, Z + .24), (1.10, .30, .16), .5, .03, 15, (0, .06, .12))
    soft('pillow', 'back', mat('pillow', 'fbf7ea', .95, 'weave', 'eee6d2'), ((X0 + X1) / 2, 1.66, Z + .25), (.60, .40, .19), .55, .014, 8, (.35, 0, -.05))
    # 从床沿垂下来的卫衣（懒得收）
    hung('hood', 'back', mat('hood', 'f08a4b', .95, 'weave', 'e07a3a'), X1 + .035, 1.34, Z + .39, 1.02, .42, .09, 5, 4, 1.18); hung('hsl', 'back', mat('hood', 'f08a4b'), X1 + .05, 1.62, Z + .36, .98, .11, .07, 3, 9, 1.05)
    # 鲨鱼抱枕（趴在床沿）
    sh = mat('shark', '8fb4cf', .95, 'weave', '7ca3c0'); sw = mat('sharkw', 'f6f4ee', .95); cx, cy, cz = X1 - .10, .60, Z + .36
    ball('shk', 'back', sh, .11, (cx, cy, cz), (.85, 2.1, .78)); ball('shw', 'back', sw, .10, (cx + .008, cy - .02, cz - .020), (.86, 1.9, .70)); box('fin', 'back', sh, (cx - .01, cy + .02, cz + .10), (.025, .10, .09), .010, 3, (.35, 0, 0), .4)
    for s in (-1, 1): ball('she', 'back', dk, .011, (cx + .080 * (s > 0) - .070 * (s < 0), cy - .13, cz + .030)); box('shf', 'back', sh, (cx + s * .10, cy + .0, cz - .03), (.10, .07, .02), .008, 3, (0, s * .5, 0))
    # 床下：衣柜、乱塞的格子
    box('ward', 'back', white, (-2.10, 1.42, .74), (.64, .92, 1.44), .008)
    for i, y in enumerate((1.19, 1.65)): box('wd', 'back', mat('wd%d' % i, ('f6f3ea', '9fd0c6')[i], .55), (-1.773, y, .74), (.016, .45, 1.38), .006); lathe('knob', 'back', yl, [(0, 0), (.008, 0), (.008, .012), (.014, .018), (0, .028)], (-1.765, 1.38 + i * .08, .80), 16, (0, math.pi / 2, 0))
    # 羽毛球包靠着衣柜、两支拍子
    box('bag', 'back', mat('bag', '2f3f6a', .8, 'weave', '273558'), (-1.62, .86, .40), (.20, .34, .74), .06, 5, (-.10, .06, 0)); box('bagp', 'back', red, (-1.515, .83, .34), (.02, .22, .34), .012, 3, (-.10, .06, 0)); tube('bags', 'back', red, [(-1.52, .74, .66), (-1.46, .80, .45), (-1.52, .92, .16)], .013)
    # ---- 窗左边的墙：软木板、海报 ----
    box('cork', 'back', birch, (-.51, WALL_Y - .010, 1.42), (1.16, .020, .795), .006); img('xm_board', 'back', (-.51, WALL_Y - .0225, 1.42), 1.10, .733)
    img('xm_flag', 'back', (-.40, WALL_Y - .006, 1.93), .54, .156, (0, .06, 0))
    # 零食柜 + 小冰箱
    x0, x1, h = -1.10, -.10, .80; c = (x0 + x1) / 2; yb = WALL_Y - .02
    for x in (x0, c, x1): box('rk', 'back', birch, (x, yb - .17, h / 2), (.022, .34, h), .004)
    for z in (.05, .42, h): box('rk', 'back', birch, (c, yb - .17, z), (x1 - x0 + .022, .34, .022), .004)
    box('rkb', 'back', white, (c, yb - .004, h / 2), (x1 - x0, .008, h - .02), 0)
    def snack(x, z, c1, c2, w=.10, hh=.16, r=0.): soft('bagsn', 'back', mat('sn' + c1, c1, .45), (x, yb - .19, z + hh / 2), (w, .055, hh), .30, .006, int(abs(x * 100)), (.05, r, 0)); box('bagl', 'back', mat('sn' + c2, c2, .5), (x, yb - .2215, z + hh * .55), (w * .62, .004, hh * .30), .002, 1, (.05, r, 0))
    def cupn(x, z, c1): lathe('cupn', 'back', mat('cn' + c1, c1, .5), [(0, 0), (.036, 0), (.047, .098), (.050, .100), (.050, .104), (0, .104)], (x, yb - .18, z), 28); cylm('cupl', 'back', mat('cnl', 'f7f2e4', .4), .0505, .002, (x, yb - .18, z + .104)); lathe('cupb', 'back', white, [(.0395, .030), (.0445, .070)], (x, yb - .18, z), 28)
    for i, (a, b, w, hh) in enumerate((('e2574a', 'fff0c8', .11, .20), ('f2bf3c', 'd1392e', .10, .18), ('5fb08a', 'fff7dc', .11, .21), ('7a5bb5', 'ffd257', .10, .17))): snack(x0 + .075 + i * .108, .432, a, b, w, hh, (-.08, .06, -.03, .10)[i])
    for i, cc in enumerate(('d9503f', 'f08a4b', '4aa39a', 'd9503f')): cupn(c + .075 + (i % 3) * .125 + (.06 if i == 3 else 0), .432 + (.107 if i == 3 else 0), cc)
    for i, cc in enumerate(('8fc4c0', 'f2bf3c')): box('bin', 'back', mat('bin' + cc, cc, .95, 'weave', scale=1.3), (x0 + .25 + i * .50, yb - .18, .175), (.42, .28, .225), .018, 3)
    # 柜子上：奶茶空杯、奖杯、球筒、小音箱、养得半死不活的仙人掌
    z = h + .011; tro = mat('trophy', 'e0ac3e', .25); lathe('tro', 'back', tro, [(0, 0), (.040, 0), (.040, .022), (.014, .030), (.010, .070), (.022, .084), (.046, .118), (.055, .180), (.051, .180), (.040, .120), (0, .100)], (-.62, yb - .15, z), 36); [tube('troh', 'back', tro, [(-.62 + s * .052, yb - .15, z + .168), (-.62 + s * .088, yb - .15, z + .150), (-.62 + s * .070, yb - .15, z + .112), (-.62 + s * .042, yb - .15, z + .112)], .005) for s in (-1, 1)]; box('trob', 'back', dk, (-.62, yb - .15, z + .010), (.10, .10, .020), .004)
    for i, cc in enumerate(('2f6f5a', 'd9503f')): cylm('tubec', 'back', mat('tc' + cc, cc, .5), .035, .38, (-.90 + i * .085, yb - .13, z)); cylm('tubel', 'back', white, .0365, .022, (-.90 + i * .085, yb - .13, z + .372)); lathe('tubew', 'back', white, [(.0355, .15), (.0355, .25)], (-.90 + i * .085, yb - .13, z), 28)
    lathe('cac', 'back', mat('cpot', 'e2756a', .6), [(0, 0), (.036, 0), (.046, .06), (.049, .065), (.040, .062), (0, .055)], (-.36, yb - .16, z), 24); ball('cacb', 'back', mat('cact', '6fa36a', .7, 'speck', '588a55', scale=8), .042, (-.36, yb - .16, z + .100), (.9, .9, 1.25)); ball('cacf', 'back', mat('cacf', 'f79ab0', .6), .012, (-.352, yb - .17, z + .155)); [box('cacs', 'back', mat('cacs', 'eef0dc', .8), (-.36 + .038 * math.cos(a) * math.cos(b), yb - .16 + .038 * math.sin(a) * math.cos(b), z + .10 + .050 * math.sin(b)), (.0025, .0025, .010), 0, 1, (0, b, a)) for a in (i * .7 for i in range(9)) for b in (-.3, .3, .8)]
    box('spk', 'back', mat('spk', 'f2bf3c', .5), (-.20, yb - .16, z + .05), (.13, .08, .10), .022, 4); [lathe('spkd', 'back', dk, [(0, .002), (.018, .002), (.024, .004), (.027, .0), (0, 0)], (-.232 + i * .064, yb - .201, z + .05), 24, (math.pi / 2, 0, 0)) for i in range(2)]
    # 挂在墙上的球拍（在旗子旁边）
    def rk(px, pz, rot, col):
        P = lambda u, v: (px + u * math.cos(rot) - v * math.sin(rot), WALL_Y - .022, pz + u * math.sin(rot) + v * math.cos(rot)); m = mat('rc' + col, col, .35); st = mat('string', 'f8f8f4', .5)
        tube('rkr', 'back', m, [P(.098 * math.cos(a), .235 + .122 * math.sin(a)) for a in (i * math.pi / 8 for i in range(16))], .0055, 10, True); tube('rks', 'back', m, [P(0, .113), P(0, -.05), P(0, -.20)], .004, 8); tube('rkg', 'back', dk, [P(0, -.20), P(0, -.28), P(0, -.345)], .0125, 12)
        for i in range(-6, 7): u = i * .0145; q = .118 * math.sqrt(max(0, 1 - (u / .097) ** 2)); tube('rkn', 'back', st, [P(u, .235 - q), P(u, .235 + q)], .0009, 4, res=1)
        for i in range(-7, 8): v = i * .0155; q = .096 * math.sqrt(max(0, 1 - (v / .121) ** 2)); tube('rkn', 'back', st, [P(-q, .235 + v), P(q, .235 + v)], .0009, 4, res=1)
    rk(.215, 1.42, .20, 'd9503f'); rk(.235, 1.42, -.20, '3f7fb5')
    # 窗台下：书桌椅边的懒人豆袋、球鞋、洗衣篮、滑板
    soft('bean', 'back', mat('bean', 'ef7f6c', .95, 'weave', 'e06e5c'), (1.62, 1.18, .24), (.80, .76, .50), .82, .012, 21); soft('cush', 'back', mat('cush', '9fd0c6', .95, 'weave', '8cc0b5'), (1.60, 1.34, .50), (.40, .17, .38), .85, .010, 6, (-.55, .25, .2))
    for i, (sx, sy, a) in enumerate(((.62, 1.52, .3), (.80, 1.42, -.4))):
        Mw = M.Translation((sx, sy, 0)) @ M.Rotation(a, 4, 'Z')
        for o in (soft('shoe', 'back', white, (0, .0, .062), (.092, .27, .082), .55, .003, 3), box('sole', 'back', mat('sole', 'e2574a', .7), (0, 0, .014), (.098, .278, .028), .013, 3), soft('shoet', 'back', white, (0, .070, .092), (.082, .13, .095), .5, .003, 5), box('shoes1', 'back', mat('teal', '2f8f8a', .6), (0, -.01, .085), (.099, .030, .050), .012, 3, (.5, 0, 0)), ball('shoeh', 'back', dk, .030, (0, .070, .130), (.95, 1.5, .3))): o.matrix_world = Mw @ M.Translation(o.location) @ o.rotation_euler.to_matrix().to_4x4() @ M.Diagonal((*o.scale, 1))
    lathe('bask', 'back', mat('bask', 'e9dcc0', .95, 'weave', 'd2bf98', scale=1.4), [(0, 0), (.17, 0), (.205, .40), (.212, .405), (.196, .40), (.16, .02), (0, .02)], (.10, 1.60, 0), 40); soft('lau1', 'back', mat('hood', 'f08a4b'), (.06, 1.58, .42), (.28, .26, .14), .6, .03, 31); soft('lau2', 'back', mat('lau2', '6f8fc4', .95, 'weave', '5f7fb5'), (.17, 1.66, .45), (.22, .24, .12), .6, .03, 33)
    # 窗台：玻璃瓶里的羽毛球、小盆栽、公仔
    zs = WIN[2]; plant('back', .82, WALL_Y - .06, zs, .85, '7fb36f', '4f7a4c', 'f2bf3c', 14, .7, .26)
    lathe('jar', 'back', mat('jarg', 'cfe0e0', .2), [(0, 0), (.050, 0), (.055, .01), (.055, .02), (0, .02)], (1.62, WALL_Y - .07, zs), 28)
    for i in range(5): a = i * 1.3; k = lathe('shc', 'back', white, [(0, 0), (.010, .001), (.013, .012), (.030, .062), (.028, .062), (.010, .014)], (1.62 + .026 * math.cos(a), WALL_Y - .07 + .022 * math.sin(a), zs + .020 + i * .020), 16, (.9 * math.cos(a), .9 * math.sin(a), a)); ball('shq', 'back', red, .013, (1.62 + .026 * math.cos(a), WALL_Y - .07 + .022 * math.sin(a), zs + .020 + i * .020), (1, 1, .9), 8, 14)
    lathe('jarr', 'back', birch, [(.054, .13), (.058, .13), (.058, .142), (.054, .142)], (1.62, WALL_Y - .07, zs), 28); [tube('jarw', 'back', mat('jarg', 'cfe0e0'), [(1.62 + .055 * math.cos(a), WALL_Y - .07 + .055 * math.sin(a), zs + .01), (1.62 + .055 * math.cos(a), WALL_Y - .07 + .055 * math.sin(a), zs + .13)], .0012, 4, res=1) for a in (i * math.pi / 5 for i in range(10))]
    for i, cc in enumerate(('f6b7c8', 'f2bf3c')): X_ = 1.30 + i * .12; ball('toy', 'back', mat('toy' + cc, cc, .5), .040, (X_, WALL_Y - .07, zs + .036), (1, .9, .95)); ball('toyh', 'back', mat('toy' + cc, cc), .036, (X_, WALL_Y - .075, zs + .090)); [ball('toye', 'back', dk, .0042, (X_ + s * .014, WALL_Y - .109, zs + .094)) for s in (-1, 1)]; [ball('toyr', 'back', mat('toy' + cc, cc), .013, (X_ + s * .022, WALL_Y - .072, zs + .122), (.7, .6, 1.5 if i == 0 else .9)) for s in (-1, 1)]
    # 窗右边的墙：两张海报；右墙挂毛巾
    img('xm_smash', 'back', (2.205, WALL_Y - .004, 1.62), .37, .518); img('xm_game', 'back', (RIGHT - .004, 1.30, 1.55), .42, .588, FACE['right'])
    P = bulbs('back', [(-1.10, WALL_Y - .012, 2.12), (-.42, WALL_Y - .012, 2.20), (.26, WALL_Y - .012, 2.14)], .06, .10); P += bulbs('back', [(X1 + .02, Y0, Z + .39), (X1 + .02, (Y0 + Y1) / 2, Z + .39), (X1 + .02, Y1 - .05, Z + .39)], .05, .115)
    return [(p.x, p.y, p.z, .16, ('#ffd9a0', '#ff9f9f', '#9fe0d0', '#ffe48a')[i % 4]) for i, p in enumerate(P)]

def near():
    birch = mat('birch', 'e6cda2'); top = mat('topw', 'f0dfbd', .45, 'wood', 'dfc797', scale=.8); met = mat('bedm', '6fb3a8'); white = mat('white', 'f6f3ea'); red = mat('red', 'd9503f'); yl = mat('yl', 'f2bf3c'); dk = mat('dark', '2c2a30')
    table(top, met, DESK, leg=.045); chair(mat('seat', 'e6cda2', .5, 'wood', 'd0ae7c'), mat('cushion', 'ef7f6c', .95, 'weave', 'dd6c59'), slats=2)
    desklamp(yl, -.65, -.66, DESK, (.125, .032, .292), .24, 'd8d8d4')
    # 桌垫、作业本
    box('dmat', 'near', mat('dmat', '9fd0c6', .9, 'weave', '92c4ba', scale=.9), (.02, -.475, DESK + .0009), (.74, .36, .0018), .0006, 1)
    img('xm_home', 'near', (.225, -.665, DESK + .0125), .20, .143, up(-.16)); box('hw', 'near', mat('pages', 'f1e9d8', .9), (.225, -.665, DESK + .007), (.204, .147, .010), .001, 1, (0, 0, -.16)); box('hwc', 'near', mat('hwc', '5f8fc4', .6), (.225, -.665, DESK + .0012), (.207, .150, .0024), .001, 1, (0, 0, -.16))
    tube('hwp', 'near', red, [(.150, -.655, DESK + .017), (.225, -.690, DESK + .017), (.300, -.725, DESK + .016)], .0042, 10)
    # 麻辣烫外卖：红油汤、肉丸、青菜、宽粉、筷子
    bx, by = .440, -.545; bowl = mat('bowlb', '2b2628', .35); lathe('tbowl', 'near', bowl, [(0, 0), (.055, 0), (.060, .004), (.088, .062), (.092, .064), (.092, .068), (.086, .068), (.060, .012), (0, .010)], (bx, by, DESK), 48); cylm('soup', 'near', mat('soup', 'b5301c', .2, 'speck', '8a1f12', scale=14), .082, .004, (bx, by, DESK + .050), 48)
    rr = random.Random(5)
    for i in range(16):
        a = i * 2.4; r = .068 * math.sqrt((i + .5) / 16); p = (bx + r * math.cos(a), by + r * math.sin(a), DESK + .056); k = i % 4
        if k == 0: ball('meat', 'near', mat('meat', 'c98a5e', .5, 'speck', 'b0744a', scale=9), .0135, p)
        elif k == 1: soft('veg', 'near', mat('veg', '6f9f3e', .5, 'speck', '4c7a2c', scale=9), p, (.040, .024, .009), .5, .004, i, (rr.uniform(-.4, .4), rr.uniform(-.4, .4), a))
        elif k == 2: tube('nood', 'near', mat('nood', 'f0dfb8', .4), [(p[0] - .022, p[1], p[2] - .004), (p[0], p[1] + .012, p[2] + .006), (p[0] + .020, p[1] - .006, p[2] - .002)], .0036, 6)
        else: box('tofu', 'near', mat('tofu', 'e8b45a', .6), p, (.020, .022, .012), .004, 2, (rr.uniform(-.5, .5), .2, a))
    [ball('chi', 'near', red, .0035, (bx + rr.uniform(-.05, .05), by + rr.uniform(-.05, .05), DESK + .058)) for _ in range(9)]
    for i in (0, 1): tube('chop', 'near', mat('chopw', 'd9b27c', .5), [(bx - .105, by + .055 + i * .011, DESK + .0745), (bx + .02, by + .012 + i * .016, DESK + .0745), (bx + .145, by - .030 + i * .021, DESK + .0745)], .0026, 6)
    cylm('tlid', 'near', mat('tlid', 'd9d9d2', .3), .092, .006, (.655, -.455, DESK), 44); lathe('tlidr', 'near', mat('tlid', 'd9d9d2'), [(.070, .006), (.074, .010), (.078, .006)], (.655, -.455, DESK), 44)
    img('xm_receipt', 'near', (.645, -.450, DESK + .0112), .072, .101, up(.4)); lathe('vinc', 'near', mat('vinc', '3a2018', .3), [(0, 0), (.017, 0), (.018, .004), (.018, .030), (.0, .030)], (.575, -.690, DESK), 20)
    # 耳机
    hp = mat('hp', 'f6f3ea'); hx_, hy_ = -.405, -.615; tube('hpb', 'near', hp, [(hx_ - .078, hy_, DESK + .030), (hx_ - .066, hy_ + .085, DESK + .020), (hx_, hy_ + .122, DESK + .016), (hx_ + .066, hy_ + .085, DESK + .020), (hx_ + .078, hy_, DESK + .030)], .0095, 12)
    for s in (-1, 1): lathe('hpc', 'near', mat('teal', '2f8f8a', .6), [(0, 0), (.030, 0), (.036, .006), (.036, .020), (.030, .026), (0, .026)], (hx_ + s * .090, hy_, DESK + .037), 28, (0, -s * math.pi / 2, 0)); lathe('hpe', 'near', dk, [(.012, 0), (.030, .002), (.036, .010), (.030, .018), (.012, .018)], (hx_ + s * .064, hy_, DESK + .037), 28, (0, -s * math.pi / 2, 0))
    # 充电宝和线、薯片桶、发圈、便利贴杯
    box('pb', 'near', white, (.105, -.755, DESK + .008), (.068, .13, .015), .007, 3, (0, 0, 1.35)); tube('cable', 'near', mat('cable', 'f2bf3c'), [(.040, -.742, DESK + .008), (-.02, -.72, DESK + .003), (-.07, -.66, DESK + .003), (-.04, -.60, DESK + .003), (.01, -.575, DESK + .003)], .0022, 6)
    lathe('chipc', 'near', red, [(0, 0), (.036, 0), (.037, .003), (.037, .232), (0, .232)], (.735, -.72, DESK), 36); lathe('chipl', 'near', white, [(.0385, .226), (.0385, .238), (0, .240)], (.735, -.72, DESK), 36); lathe('chipw', 'near', yl, [(.0376, .075), (.0376, .165)], (.735, -.72, DESK), 36); star_ = lathe('chips', 'near', white, [(0, 0), (.020, 0), (.020, .0006), (0, .0006)], (.735, -.7582, DESK + .120), 24, (math.pi / 2, 0, 0))
    lathe('band', 'near', mat('band', 'f79ab0', .8), [(.019, 0), (.024, .003), (.024, .007), (.019, .010), (.015, .007), (.015, .003), (.019, 0)], (-.245, -.625, DESK + .0018), 32)
    lathe('coas', 'near', mat('cork', 'f7a08c', .9), [(0, 0), (.044, 0), (.045, .0014), (.044, .0026), (0, .0026)], (*SPOT['cup'], DESK), 36)

def props():
    # 奶茶：原点在杯底，吸管斜插
    tea = mat('tea', 'cf9a6a', .35); pearl = mat('pearl', '3a201a', .3); film = mat('film', 'f6efe2', .3); lab = mat('lab', 'f6f3ea', .6); red = mat('red', 'd9503f'); H_ = .125
    r = lambda z: .0290 + (.0405 - .0290) * z / H_
    cup = [lathe('c', 'p', tea, [(0, 0), (r(0) - .002, 0), (r(0), .002), (r(.108), .108)], (0, 0, 0), 44), lathe('c', 'p', mat('teat', 'f0dcc0', .35), [(r(.108), .108), (r(H_), H_), (0, H_)], (0, 0, 0), 44), lathe('c', 'p', film, [(r(H_) + .0022, H_ - .003), (r(H_) + .0030, H_), (r(H_) + .0010, H_ + .0014), (0, H_ + .0012)], (0, 0, 0), 44), lathe('c', 'p', lab, [(r(.045) + .0005, .045), (r(.092) + .0005, .092)], (0, 0, 0), 44), lathe('c', 'p', red, [(r(.050) + .0009, .050), (r(.055) + .0009, .055)], (0, 0, 0), 44)]
    q = random.Random(4)
    for i in range(46): a = i * 2.39996; z = .005 + .034 * (i / 46) ** 1.2 + q.uniform(-.002, .002); cup.append(ball('c', 'p', pearl, .0052, ((r(z) - .0038) * math.cos(a), (r(z) - .0038) * math.sin(a), z + .003), (1, 1, 1), 6, 10))
    [cup.append(ball('c', 'p', red, .0046, (.0405 * math.sin(a) * .93, -.0405 * math.cos(a) * .93, .074 + dz), (1, .4, 1), 6, 10)) for a, dz in ((-.16, 0), (.16, 0), (0, -.008))]
    cup.append(tube('c', 'p', mat('straw', '4aa39a', .4), [(.006, .004, .10), (.006, .007, .150), (.006, .010, .192)], .0048, 14)); as_prop('cup', cup)
    # 手机：横着平放，屏幕朝上，正在打游戏
    dk = mat('dark', '2c2a30'); case = mat('case', 'f2bf3c', .5); u = lambda x, y, w, h, c, z=.0086, e=.0002: box('c', 'p', mat('ui' + c, c, .5, emit=1.), (x, y, z), (w, h, e), 0, 1)
    ph = [box('c', 'p', case, (0, 0, .0036), (.156, .077, .0072), .0032, 3), box('c', 'p', dk, (0, 0, .0076), (.150, .071, .0016), .0007, 2), u(0, 0, .144, .066, '4f7fc4', .0085), u(0, .013, .144, .040, '6fb36a'), u(0, .026, .144, .014, '8fc8ea', .0087), u(-.03, .010, .05, .010, 'd9b27c', .0088), u(.034, .016, .03, .012, 'b5694f', .0088), u(0, -.004, .012, .018, 'e2574a', .0089), u(0, -.016, .009, .006, 'fbe0cd', .0089), u(.055, .026, .020, .010, '2c2a30', .0089), u(-.05, -.027, .034, .005, 'fff4c0', .0089)]
    ph += [cylm('c', 'p', mat('uiw', 'f8f8f0', .5, emit=1.), .0085, .0003, (.053, .010, .0088), 20), cylm('c', 'p', mat('uio', 'f08a4b', .5, emit=1.), .0055, .0003, (.036, .020, .0088), 18), cylm('c', 'p', mat('uiw2', 'dfe6ea', .5, emit=1.), .0095, .0003, (-.052, .010, .0088), 20)]
    for o in ph: o.matrix_world = M.Rotation(math.pi, 4, 'Z') @ M.Translation(o.location)          # 横过来以后上边朝外，她看是正的
    as_prop('phone', ph)
    # 羽毛球：球头朝上立着
    cork = mat('corkb', 'f4ead6', .6); fe = mat('fea', 'fbfaf6', .8); sh = [lathe('c', 'p', cork, [(.0125, .064), (.0130, .074), (.0115, .083), (.0065, .089), (0, .0905)], (0, 0, 0), 24), lathe('c', 'p', red, [(.0129, .063), (.0134, .066), (.0133, .070), (.0126, .071)], (0, 0, 0), 24)]
    for i in range(16):
        a = i * math.pi / 8; g = grid('c', 'p', fe, 2, 6, lambda x, v, a=a: ((lambda r_, b: (r_ * math.cos(b), r_ * math.sin(b), .064 * (1 - v)))(.0118 + .0215 * v - .0012 * abs(x - .5), a + (x - .5) * (.30 + .16 * math.sin(math.pi * v) - .04 * v) * 1.35 + (.05 if v > .4 else 0)))); sh.append(g)
        sh.append(tube('c', 'p', mat('quill', 'e6e2d6', .6), [(.0118 * math.cos(a), .0118 * math.sin(a), .064), (.0220 * math.cos(a), .0220 * math.sin(a), .034), (.0320 * math.cos(a), .0320 * math.sin(a), .004)], .0007, 4, res=1))
    for z in (.044, .032): R_ = .0118 + .0215 * (1 - z / .064) + .0004; sh.append(tube('c', 'p', red if z > .04 else mat('teal', '2f8f8a'), [(R_ * math.cos(b), R_ * math.sin(b), z) for b in (j * math.pi / 8 for j in range(16))], .0007, 4, True, 2))
    as_prop('shuttle', sh)

def build(im=None):
    shell(); P = back(); near(); props(); drapes(WALL_Y, WIN, 'f7d879', 'eec65c', w=.36, folds=5, rod='f6f3ea'); sheer(WALL_Y, WIN, .52, 1.0); sky('sky_xiaoman_day', 1.55, 5.2, 7.4, 4.6, 1.95); return P

def lights(mode, P):
    begin(mode, 'sky_xiaoman', dict(day=('dcebf7', .50), dusk=('8a7391', .32), night=('27305a', .13), late=('2b3768', .13)))
    glow('lampb', day=.8, dusk=9., night=16., late=.0)(mode); glow('bulb', day=2., dusk=8., night=10., late=8.)(mode); glow('sky', day=1.7, dusk=1.15, night=.75, late=.70)(mode)
    lx, ly, lz = LAMPS[0]; bl = lambda p, r=.06: [point('fb', (q[0], q[1] - .03, q[2] - .02), p, ('ffd9a0', 'ffb0a0', 'b8e8d8', 'ffe48a')[i % 4], r) for i, q in enumerate(P) if i % 3 == 1]
    if mode == 'day':
        winlight(WALL_Y, WIN, 62, 'eaf4ff'); sun((-.42, -1.02, -.62), 5.2, 'fff1d6'); area('front', (.3, -2.7, 2.3), (0, .4, .7), 2.4, 34, 'fff4e6'); area('top', (0, .1, 2.64), (0, .1, 0), 2.6, 26, 'fff6ea')
    elif mode == 'dusk':
        winlight(WALL_Y, WIN, 30, 'ffb58a'); sun((-.62, -1.0, -.36), 5.4, 'ff9a5e', .03); area('front', (.2, -2.7, 2.2), (0, .3, .7), 2.4, 15, 'ffd9c4'); area('top', (0, .1, 2.64), (0, .1, 0), 2.6, 9, 'f0c8b8'); point('lamp', (lx, ly, lz - .02), 2.6, 'ffbf78', .035); bl(.55)
    elif mode == 'night':
        winlight(WALL_Y, WIN, 5, '6f86d8'); point('lamp', (lx, ly, lz - .02), 5.4, 'ffc07c', .035); area('ceil', (.1, .2, 2.66), (.1, .2, 0), 1.0, 19, 'ffe3bc'); area('front', (.2, -2.7, 2.1), (0, .3, .8), 2.4, 10, 'ffdcb8'); bl(.9); point('scr', (.02, -.42, DESK + .08), .10, '9fc8ff', .05)
    else:
        winlight(WALL_Y, WIN, 11, '7f98ec'); sun((-.40, -1.0, -.66), .9, '8fa8ff', .03); area('front', (.2, -2.7, 2.1), (0, .3, .8), 2.4, 4.6, 'b8b4dc'); bl(1.25); point('scr', (.02, -.42, DESK + .08), .28, '9fc8ff', .05)
DECOR = {'desk': [-0.72, 0.44], 'floor': [-1.42, -0.55, 0.8]}      # 过节的东西摆哪（页面坐标）：桌上 [x, z]，地上 [x, z, 大小]，见 assets/web/js/room-decor.js
info = lambda g3, P: info_of(globals(), g3, P)
