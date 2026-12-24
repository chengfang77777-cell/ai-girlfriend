"""沈知意的公寓：二十几层，落地窗外是江和一整座城。红酒、改到第七版的方案、英短年糕。"""
from common import *
import common, cat as _cat
_cat.breed('british')
ROOM_ID = 'zhiyi'; WALL_Y, LEFT, RIGHT, TOP, DESK = 2.10, -2.60, 2.60, 2.80, .700
WINS = [(.42, 3.30, .09, 2.52)]; WIN = WINS[0]; SUN = [-.34, -.40, 1]; BED_X = .60; SIZE = {'art': 2048}; CURTAIN_TOP = 2.61
CAT = (.430, -.418, DESK + .0178); CAT_YAW = _cat.YAW
BOUNDS = [-2.6, 2.6, 2.8, 3.05]          # 左墙、右墙、天花板、屋子朝镜头这边到哪（glTF 坐标）：镜头不许看到这外面
CHAIR = {"seat": 0.48, "half": 0.22, "front": 0.17, "back": -0.216, "slope": 0.0, "top": 0.86}          # 椅面、椅背在哪：长发搭在上面，不从中间穿过去
LAMPS = [(-.640, -.640, DESK + .270, .60), (1.02, .98, 1.66, .75)]; VIEW = views(); SKIRT = [[-12], [0], [10]]; SKIN = [.965, .905, .885]
HABITS = dict(day={'sit_pet': 5, 'sit_write': 5, 'sit_chin': 3, 'sit_window': 2, 'sit_sip': 1, 'sit_stretch': 2}, dusk={'sit_pet': 4, 'sit_sip': 4, 'sit_swirl': 3, 'sit_window': 3, 'sit_chin': 3, 'sit_write': 2}, night={'sit_sip': 5, 'sit_swirl': 4, 'sit_pet': 5, 'sit_write': 3, 'sit_chin': 4, 'sit_window': 2, 'sit_stretch': 1, 'sit_yawn': 1}, late={'sit_chin': 4, 'sit_swirl': 3, 'sit_pet': 5, 'sit_window': 3, 'sit_stretch': 1, 'sit_yawn': 2})
LIGHT = dict(day=dict(ambient=['#f4f4f6', .90], key=['#fbf8f4', 1.72, [-.6, 1.6, 2.8]], rim=['#e8f0fa', .85, [.8, 1.0, -1.8]], edge=['#eef4fc', .22]), dusk=dict(rim=['#ffae88', .95, [.9, .8, -1.7]]), night=dict(ambient=['#b8acc4', .62], key=['#ffd4a4', 1.70, [-1.9, .9, 2.0]], rim=['#8f9cf0', .95, [.8, 1.1, -1.6]], edge=['#c8b8f0', .20]), late=dict(ambient=['#a8a4c4', .62], key=['#e8ccc0', 1.10, [-1.4, 1.2, 2.0]], rim=['#96a8ff', 1.0, [.8, 1.2, -1.6]]))
LOOKS = looks(day=dict(dir=[.4, .8, .5], glow=['#ffdca0', 0], sheer=['#ffffff', .30], shaft=['#f4f6ff', .10]), dusk=dict(sheer=['#ffcdb0', .32], glow=['#ffb765', .34], shaft=['#ffab7a', .12]), night=dict(sheer=['#6a70b0', .20], glow=['#ffb052', .44], shaft=['#8fa8ee', .0], lampGlow=['#ffc58c', .52]), late=dict(sheer=['#7f98dc', .24], glow=['#ffb052', .40], lampbulb=['#8a6a50', .8], lampGlow=['#ffc075', .12]))
SPOT = {'glass': (-.130, -.430), 'pen': (.082, -.400)}
CAMS = {'l': ((.9, -1.5, 1.35), (-1.5, 1.3, 1.0)), 'r': ((-.9, -1.4, 1.3), (1.4, 1.5, 1.0)), 'd': ((.1, -1.45, 1.35), (0, -.45, .74)), 'c': ((.20, -1.45, 1.02), (.44, -.42, .775))}

def shell():
    planks(LEFT, RIGHT, WALL_Y, (('8c6f58', '765b46'), ('826650', '6d533f'), ('967861', '7f634d')), w=.16, rough=.35)
    walls(LEFT, RIGHT, WALL_Y, TOP, 'd3cdd0', 'c9c2c6', 'e6e1e0', WINS, 'eeeae8', side=('8d8796', '837d8c'), crown=False, scale=.8)
    blk = '2f2d34'; cx, ww, z0, z1 = WIN; window(WALL_Y, WIN, blk, 3, (), sill=False, fw=.045, bar=.020); box('sillz', 'shell', mat('wf' + blk, blk), (cx, WALL_Y - .03, z0 - .02), (ww, .16, .035), .004)
    rug = mat('rug', 'cfc6c8', .97, 'weave', 'bdb3b8', scale=.7); lathe('rug', 'shell', rug, [(0, .012), (1.42, .012), (1.45, .008), (1.45, 0)], (.15, -.05, 0), 72); lathe('rugs', 'shell', mat('rugz', '8f86a0', .97, 'weave', '837a94', scale=.7), [(1.26, .0132), (1.32, .0132)], (.15, -.05, 0), 72)
    # 吊顶的灯槽
    box('coveb', 'shell', mat('trim', 'e6e1e0'), (0, WALL_Y - .24, TOP - .045), (RIGHT - LEFT, .05, .09), .006)

def back():
    wal = mat('walnut', '6f4e3a', .45, 'wood', '5a3d2c', scale=.9); wal2 = mat('walnut2', '7d5a44', .45, 'wood', '66473400'[:6]); br = mat('brass', 'c4a05a', .28); blk = mat('blk', '2a282e', .45); cre = mat('cream', 'ece5dc', .6)
    # ---- 左后：一整面带灯带的壁龛柜 ----
    X0, X1, D = LEFT + .02, -1.30, .36; y = WALL_Y - D / 2; lv = [.52, .98, 1.40, 1.82, 2.24]; xm = -1.93
    box('nback', 'back', mat('nback', '4d4452', .8, 'speck', '443c49'), ((X0 + X1) / 2, WALL_Y - .010, 1.30), (X1 - X0, .02, 2.5), 0)
    for x in (X0 + .015, xm, X1 - .015): box('np', 'back', wal, (x, y, 1.40), (.030, D, 2.72), .004)
    for z in lv: box('ns', 'back', wal, ((X0 + X1) / 2, y, z), (X1 - X0, D, .030), .004); box('lbulbs', 'glow', mat('strip', 'ffd9a4', .5, emit=6.), ((X0 + X1) / 2, WALL_Y - .055, z - .019), (X1 - X0 - .08, .010, .006), .002, 1)
    box('nc', 'back', wal, ((X0 + X1) / 2, y - .01, .25), (X1 - X0, D + .02, .50), .006)
    for i in range(2): xx = (X0 + xm) / 2 if i == 0 else (xm + X1) / 2; box('ncd', 'back', wal2, (xx, WALL_Y - D - .012, .26), (.60, .016, .44), .004); box('nch', 'back', br, (xx + (.24 if i == 0 else -.24), WALL_Y - D - .026, .34), (.010, .014, .16), .003)
    zz = [z + .016 for z in lv]; yf = WALL_Y - .30; GREY = ['d8cfc4', 'b4a49c', '6f6a7a', '3f4a5c', '8f6a5c', 'c9b28a', '4a4048', 'a7a4b0', 'e9e2d6', '5f7480']
    spines('back', X0 + .05, X0 + .40, yf, zz[0], .24, .34, .22, GREY, seed=3, lean=.0, gild=.7); spines('back', xm + .20, X1 - .05, yf, zz[1], .22, .31, .22, GREY, seed=8, lean=.05); spines('back', X0 + .05, xm - .20, yf, zz[2], .24, .32, .22, GREY, seed=5, lean=.04)
    lathe('v1', 'back', mat('vz1', 'cfc0b8', .5, 'speck', 'b9a8a0'), [(0, 0), (.045, 0), (.080, .060), (.070, .130), (.028, .180), (.026, .215), (.036, .230), (.030, .230), (.020, .20), (0, .19)], (X0 + .53, y, zz[0]), 36)
    for i in range(7): a = i * .9; tube('dry', 'back', mat('dry', 'c9a07a', .8), [(X0 + .53, y, zz[0] + .21), (X0 + .53 + .04 * math.cos(a), y + .03 * math.sin(a), zz[0] + .30), (X0 + .53 + .09 * math.cos(a), y + .05 * math.sin(a), zz[0] + .37 + .02 * (i % 3))], .0016, 5); soft('dryt', 'back', mat('dryt', 'e6cfb0', .95), (X0 + .53 + .09 * math.cos(a), y + .05 * math.sin(a), zz[0] + .385 + .02 * (i % 3)), (.018, .018, .055), .6, .003, i, (0, .3 * math.cos(a), 0), 6)
    # 唱机
    px = (xm + X1) / 2; box('tt', 'back', wal2, (px, y, zz[0] + .045), (.44, .33, .07), .008, 3); cylm('ttp', 'back', blk, .145, .012, (px - .04, y, zz[0] + .082), 48); lathe('ttr', 'back', mat('vinyl', '1c1a20', .2), [(0, .004), (.050, .004), (.138, .003), (.142, 0)], (px - .04, y, zz[0] + .094), 48); cylm('ttl', 'back', mat('ttl', 'c98a7a', .5), .044, .002, (px - .04, y, zz[0] + .0975), 32); tube('tta', 'back', br, [(px + .17, y + .10, zz[0] + .11), (px + .165, y - .02, zz[0] + .115), (px + .075, y - .075, zz[0] + .104)], .0042, 8); [cylm('ttk', 'back', br, .010, .012, (px + .16 + i * .03, y - .13, zz[0] + .080)) for i in range(2)]
    for i in range(12): box('lp', 'back', mat('lp' + GREY[i % 10], GREY[i % 10], .6), (X0 + .06 + i * .0085, y - .02, zz[1] + .158), (.006, .30, .310), .001, 1, (0, .04, 0))
    # 相框、小雕塑、酒
    img('zy_photo', 'back', (X0 + .42, WALL_Y - .20, zz[1] + .105), .17, .17, (-.08, 0, .1)); box('pf', 'back', br, (X0 + .421, WALL_Y - .192, zz[1] + .105), (.19, .010, .19), .003, 1, (-.08, 0, .1))
    o = tube('scu', 'back', cre, [(xm + .09, y, zz[1] + .02), (xm + .05, y, zz[1] + .13), (xm + .11, y, zz[1] + .19), (xm + .13, y, zz[1] + .10), (xm + .09, y, zz[1] + .02)], .017, 16, True, 10); box('scb', 'back', blk, (xm + .09, y, zz[1] + .006), (.09, .07, .014), .003)
    def bottle(g, x, yy, z, col, lab, cap='8c2f3a', s=1.):
        lathe('bt', g, mat('bt' + col, col, .12), [(0, 0), (.036 * s, 0), (.0375 * s, .004), (.0375 * s, .190 * s), (.030 * s, .222 * s), (.0145 * s, .245 * s), (.0135 * s, .305 * s), (0, .305 * s)], (x, yy, z), 36); lathe('btl', g, mat('btl' + lab, lab, .7), [(.0379 * s, .060 * s), (.0379 * s, .140 * s)], (x, yy, z), 36); lathe('btc', g, mat('btc' + cap, cap, .3), [(.0142 * s, .250 * s), (.0142 * s, .307 * s), (0, .308 * s)], (x, yy, z), 24)
    for i, (c, l) in enumerate((('2a3a2c', 'efe6d2'), ('3a1f24', 'e0d2b0'), ('24302e', 'f3ede0'), ('4a2a20', 'c9b28a'))): bottle('back', xm + .10 + i * .115, y + (i % 2) * .05, zz[2], c, l)
    [lathe('wg', 'back', mat('wgl', 'b9c4cc', .1), [(0, .003), (.030, .001), (.031, .004), (.005, .009), (.004, .085), (.012, .095), (.036, .130), (.037, .160), (.029, .205)], (X0 + .08 + i * .095, y - .02, zz[3]), 28) for i in range(3)]; box('bx', 'back', mat('bxg', '6f6a7a', .8, 'weave'), (xm + .25, y, zz[3] + .10), (.40, .26, .20), .01, 3); stack('back', X0 + .45, y, zz[3], 4, .19, .25, .1)
    # ---- 左墙：大幅抽象画、下面的长条柜 ----
    frame('back', 'zy_abs', (LEFT + .012, .35, 1.62), .90, 1.10, 'left', 'c4a05a', .018)
    # ---- 窗前：单人沙发、毯子、弧形落地灯、小圆几 ----
    vel = mat('vel', '6a6f9a', .85, 'weave', '5c6189', scale=1.3); cx, cy, a = 1.30, 1.20, -.42; Mw = M.Translation((cx, cy, 0)) @ M.Rotation(a, 4, 'Z'); st = [soft('ch', 'back', vel, (0, 0, .30), (.74, .70, .24), .30, .006, 3), soft('chc', 'back', vel, (0, -.05, .45), (.58, .58, .16), .38, .006, 5)]
    def shell_(u, v): t = (u - .5) * math.pi * 1.12; r = .395 + .02 * v; hh = .30 + (.34 + .20 * math.cos(t * .9) ** 2) * v; return (r * math.sin(t), .02 + r * math.cos(t) * .95, hh)
    st.append(grid('chb', 'back', vel, 44, 14, shell_, .085)); st += [cylm('chl', 'back', br, .012, .20, (sx * .26, sy * .24, 0), 14) for sx in (-1, 1) for sy in (-1, 1)]; st.append(soft('chp', 'back', mat('chp', 'd9a184', .95, 'weave', 'cc9276'), (.06, .16, .66), (.40, .14, .36), .55, .010, 7, (-.32, .1, .1))); st.append(soft('thr', 'back', mat('thr', 'e4dcd2', .95, 'weave', 'd4cabf', scale=1.4), (-.36, -.02, .62), (.11, .50, .07), .5, .014, 9)); st.append(grid('thr2', 'back', mat('thr', 'e4dcd2'), 20, 20, lambda u, v: (-.425 - .012 * math.sin(u * 22), -.27 + .50 * u, .62 - .40 * v + .01 * math.sin(u * 15))))
    for o in st: o.matrix_world = Mw @ M.Translation(o.location) @ o.rotation_euler.to_matrix().to_4x4()
    lathe('arcb', 'back', mat('marb', 'e4dfdc', .25, 'speck', 'b9b2b4', scale=4), [(0, 0), (.15, 0), (.155, .01), (.155, .06), (.145, .07), (0, .07)], (2.12, 1.42, 0), 44); tube('arc', 'back', br, [(2.12, 1.42, .06), (2.12, 1.42, 1.10), (1.98, 1.35, 1.80), (1.58, 1.18, 2.08), (1.18, 1.02, 1.96), (1.03, .98, 1.80)], .011, 14, res=14); lathe('arcs', 'back', br, [(.020, .135), (.060, .120), (.128, .055), (.150, 0), (.146, 0), (.122, .053), (.05, .113), (0, .12)], (1.02, .98, 1.66), 44); ball('lbulb', 'glow', mat('lampb', 'ffe0ac', .5, emit=8.), .036, (1.02, .98, 1.70))
    lathe('tb', 'back', br, [(0, 0), (.13, 0), (.13, .008), (.010, .012), (.010, .46), (0, .46)], (.70, 1.36, 0), 36); lathe('tbt', 'back', mat('marb', 'e4dfdc'), [(0, .46), (.195, .46), (.20, .466), (.20, .48), (.195, .485), (0, .485)], (.70, 1.36, 0), 48); zt = stack('back', .72, 1.38, .485, 2, .18, .24, .3); lathe('can', 'back', mat('can', 'b5684f', .5), [(0, 0), (.030, 0), (.031, .003), (.031, .055), (.028, .055), (.027, .046), (0, .046)], (.60, 1.30, .485), 28)
    # 琴叶榕
    fx, fy = 2.18, .62; lathe('fp', 'back', mat('fpot', '4d4a55', .5, 'speck', '43404a'), [(0, 0), (.13, 0), (.165, .28), (.170, .30), (.155, .30), (.14, .26), (0, .26)], (fx, fy, 0), 40); tube('ft', 'back', mat('bark', '7a604c', .8), [(fx, fy, .26), (fx + .02, fy + .01, .80), (fx - .03, fy, 1.30), (fx - .01, fy + .02, 1.72)], .014, 10); lm = mat('fig', '4f7a52', .4, 'speck', '3a5f42', scale=6)
    for i in range(34):
        a = i * 2.39996; zq = .72 + 1.08 * i / 34; up = .15 + .9 * (i / 34); L_ = .20 + .05 * math.sin(i * 1.7); bx, by = fx + (.02 if zq < 1 else -.02), fy
        def f(u, v, a=a, zq=zq, up=up, L_=L_): r = .03 + v * L_ * math.cos(up * (1 - .35 * v)); hh = v * L_ * math.sin(up * (1 - .6 * v)) - .05 * v * v; w = .155 * math.sin(math.pi * min(1, .10 + v * .86)) ** .7 * (1 + .25 * math.sin(math.pi * v * 1.6 - 1)) * (u - .5); return (bx + r * math.cos(a) - w * math.sin(a), by + r * math.sin(a) + w * math.cos(a), zq + hh + abs(u - .5) * .035)
        grid('lf', 'back', lm, 6, 9, f)
    # 右墙：展览海报；窗边地上的猫抓板、毛线老鼠
    frame('back', 'zy_show', (RIGHT - .012, 1.18, 1.55), .50, .714, 'right', '2a282e', .016)
    box('cs', 'back', mat('cs', 'c9a27c', .9, 'weave', 'b48c66', scale=2), (.02, 1.66, .035), (.52, .24, .06), .012, 3, (0, 0, .12)); ball('mou', 'back', mat('mou', 'b9a4b4', .9), .030, (-.02, 1.60, .088), (1, 1.6, .8)); tube('mout', 'back', mat('mou', 'b9a4b4'), [(-.02, 1.64, .085), (.02, 1.69, .078), (.07, 1.68, .070)], .003, 5)
    # 猫爬架（窗左边）
    sis = mat('sis', 'd8c4a4', .95, 'weave', 'c4ad88', scale=2.4); gy = mat('gyf', 'a7a0ac', .95, 'weave', '9891a0'); cylm('cat1', 'back', gy, .24, .04, (-.88, 1.55, 0), 40); cylm('cat2', 'back', sis, .045, .72, (-.94, 1.60, .04), 24); cylm('cat3', 'back', gy, .19, .05, (-.90, 1.56, .76), 40); cylm('cat2', 'back', sis, .040, .42, (-.82, 1.64, .81), 24); lathe('cat4', 'back', gy, [(0, 0), (.15, 0), (.19, .03), (.20, .10), (.18, .11), (.165, .05), (0, .04)], (-.86, 1.62, 1.23), 40); tube('catr', 'back', cre, [(-1.03, 1.42, .76), (-1.03, 1.42, .66), (-1.02, 1.42, .57)], .0022, 5); ball('catrb', 'back', mat('can', 'b5684f'), .022, (-1.02, 1.42, .55))
    return []

def near():
    top = mat('topz', '7a5844', .32, 'wood', '624432', scale=.7); br = mat('brass', 'c4a05a'); blk = mat('blk', '2a282e'); mar = mat('marb', 'e4dfdc'); cre = mat('cream', 'ece5dc')
    box('top', 'near', top, (0, -.52, DESK - .015), (1.72, .66, .030), .010, 4)
    for s in (-1, 1): tube('leg', 'near', br, [(s * .76, -.25, 0), (s * .74, -.27, .34), (s * .72, -.29, DESK - .03)], .013, 12); tube('leg', 'near', br, [(s * .76, -.79, 0), (s * .74, -.77, .34), (s * .72, -.75, DESK - .03)], .013, 12)
    box('drw', 'near', top, (0, -.50, DESK - .070), (1.36, .50, .080), .008); box('drk', 'near', br, (0, -.756, DESK - .070), (.16, .010, .012), .004)
    # 餐椅式的软包椅
    vel = mat('velc', '8f7f9c', .85, 'weave', '82728f', scale=1.3); soft('seat', 'near', vel, (0, .02, .425), (.50, .46, .10), .40, .004)
    grid('sb', 'near', vel, 32, 12, lambda u, v: (lambda t: (.265 * math.sin(t), .02 + .245 * math.cos(t), .46 + (.40 - .10 * (abs(t) / 1.3) ** 2) * v))((u - .5) * 2.3), .045); [tube('sl', 'near', br, [(x * .20, .02 + y * .17, .38), (x * .225, .02 + y * .195, .19), (x * .24, .02 + y * .21, 0)], .009, 10) for x in (-1, 1) for y in (-1, 1)]
    # 蘑菇灯
    lx, ly = -.640, -.640; lathe('lb', 'near', br, [(0, 0), (.062, 0), (.064, .004), (.055, .014), (.014, .024), (.011, .05), (.011, .215), (0, .22)], (lx, ly, DESK), 40); lathe('lbulb', 'glow', mat('shadeg', 'ffe6c0', .5, emit=3.), [(.117, .212), (.1205, .214), (.1215, .220)] + [(.1215 * math.cos(q) ** .92 if i_ < 12 else 0, .220 + .107 * math.sin(q)) for i_ in range(1, 13) for q in (i_ * math.pi / 24,)], (lx, ly, DESK), 48); lathe('lsi', 'near', cre, [(.117, .212), (.04, .215), (0, .216)], (lx, ly, DESK), 48); ball('lsf', 'near', br, .008, (lx, ly, DESK + .332))
    # 方案、样册、色卡
    img('zy_plan', 'near', (.097, -.432, DESK + .0052), .300, .210, up(.10)); [box('sheet', 'near', mat('sheet_', 'fbfaf7', .9), (.097 + i * .002, -.432 - i * .001, DESK + .0006 + i * .0011), (.300, .210, .0009), 0, 1, (0, 0, .10 + i * .008)) for i in range(4)]
    img('zy_brief', 'near', (-.270, -.700, DESK + .0036), .16, .226, up(-.30)); box('brs', 'near', mat('sheet_', 'fbfaf7'), (-.268, -.702, DESK + .0016), (.16, .226, .0030), 0, 1, (0, 0, -.27))
    for i, c in enumerate(('3d5a4c', 'c9a45c', 'e8ded0', '6b7a8c', 'b5684f', '8f7f9c')): r = -.5 + i * .17; Mx_ = M.Translation((.205, -.752, DESK + .001 + i * .0009)) @ M.Rotation(r, 4, 'Z') @ M.Translation((0, .055, 0)); o = box('sw', 'near', mat('sw' + c, c, .6), (0, 0, 0), (.036, .100, .0008), 0, 1); o.matrix_world = Mx_; o = box('sww', 'near', cre, (0, 0, 0), (.036, .022, .00085), 0, 1); o.matrix_world = Mx_ @ M.Translation((0, .044, .0001))
    # 年糕的小垫子
    soft('pad', 'near', mat('pad', 'd9c6c8', .97, 'weave', 'c9b4b8', scale=1.4), (.455, -.408, DESK + .0088), (.42, .32, .0205), .30, .0008, 4, (0, 0, math.pi / 2 - .62)); [None]
    # 红酒瓶、醒酒器、眼镜、杂志、香薰
    bx, by = .735, -.735; wine = mat('btw', '2c1a22', .12); lathe('bt', 'near', wine, [(0, 0), (.0365, 0), (.038, .004), (.038, .190), (.030, .222), (.0145, .245), (.0135, .305), (0, .305)], (bx, by, DESK), 40); lathe('btl', 'near', mat('btlab', 'efe6d6', .7), [(.0384, .055), (.0384, .145)], (bx, by, DESK), 40); lathe('btg', 'near', br, [(.0387, .062), (.0387, .066)], (bx, by, DESK), 40); lathe('btg', 'near', br, [(.0387, .134), (.0387, .138)], (bx, by, DESK), 40); lathe('btc', 'near', mat('btcap', '7a2f3c', .3), [(.0142, .245), (.0142, .306), (0, .307)], (bx, by, DESK), 28)
    lathe('ck', 'near', mat('corkz', 'c9a27c', .9, 'speck', 'a8825c', scale=9), [(0, 0), (.0105, .001), (.0110, .004), (.0110, .038), (0, .040)], (.640, -.770, DESK + .011), 16, (0, math.pi / 2, .7))
    img('zy_mag', 'near', (-.440, -.455, DESK + .0062), .150, .200, up(.22)); box('mg', 'near', mat('sheet_', 'fbfaf7'), (-.440, -.455, DESK + .0030), (.152, .202, .0058), .001, 1, (0, 0, .22)); gl_ = mat('glas', '3a3038', .25)
    for s in (-1, 1): tube('gls', 'near', gl_, [(-.445 + s * .034 + .025 * math.cos(q), -.420 + .020 * math.sin(q), DESK + .0085) for q in (i * math.pi / 5 for i in range(10))], .0016, 6, True, 4); tube('glt', 'near', gl_, [(-.445 + s * .058, -.418, DESK + .0085), (-.445 + s * .058, -.445, DESK + .0085), (-.445 + s * .030, -.468, DESK + .0085)], .0014, 5)
    tube('glb', 'near', gl_, [(-.454, -.420, DESK + .009), (-.445, -.415, DESK + .0095), (-.436, -.420, DESK + .009)], .0014, 5)
    lathe('cnd', 'near', mat('cndg', 'b98a7c', .25), [(0, 0), (.032, 0), (.034, .004), (.034, .062), (.031, .062), (.030, .044), (0, .044)], (.615, -.650, DESK), 36); tube('cndw', 'near', blk, [(.615, -.650, DESK + .044), (.615, -.650, DESK + .050), (.616, -.650, DESK + .054)], .0010, 4); lathe('lbulbf', 'glow', mat('flame', 'ffcf80', .5, emit=8.), [(0, 0), (.0038, .005), (.0030, .012), (0, .022)], (.616, -.650, DESK + .054), 12)
    lathe('coas', 'near', mar, [(0, 0), (.044, 0), (.046, .002), (.045, .0042), (0, .0042)], (*SPOT['glass'], DESK), 40)

def props():
    # 高脚杯：玻璃和酒分开（玻璃看得穿）
    prof = [(0, .0030), (.028, .0012), (.0325, .0014), (.0325, .0024), (.012, .0052), (.0046, .0110), (.0036, .040), (.0036, .078), (.0060, .090), (.0180, .100), (.0330, .120), (.0395, .145), (.0385, .172), (.0320, .206), (.0314, .206), (.0378, .172), (.0388, .145), (.0322, .1208), (.0175, .1012), (0, .0965)]
    g = lathe('c', 'p', mat('wgp', 'dfe8f0', .05), prof, (0, 0, 0), 56); w = lathe('c', 'p', mat('wine', '6a1428', .12), [(0, .0975), (.0172, .1022), (.0316, .1215), (.0372, .136), (.0370, .1364), (0, .1364)], (0, 0, 0), 48); as_prop('glass', [w], [(g, 'dfe8f2', .07)])
    bd = mat('penz', '25232a', .25); go = mat('goldz', 'd4b06a', .2); as_prop('pen', [lathe('c', 'p', go, [(0, 0), (.0008, .0005), (.0034, .014)], (0, 0, 0), 20), lathe('c', 'p', bd, [(.0036, .014), (.0046, .022), (.0048, .070), (.0046, .118), (.0040, .124), (0, .125)], (0, 0, 0), 20), lathe('c', 'p', go, [(.0051, .066), (.0051, .072)], (0, 0, 0), 20), tube('c', 'p', go, [(0, .0050, .120), (0, .0068, .110), (0, .0056, .086)], .0010, 5)])

def build(im=None):
    shell(); P = back(); near(); props(); _cat.build(CAT); drapes(WALL_Y, WIN, '7f7690', '726983', w=.46, folds=6, rod='c4a05a', z0=.03, out=.02); sheer(WALL_Y, WIN, .0, .20); sky('sky_zhiyi_day', .85, 6.4, 10.4, 6.46, 1.55); return P

def lights(mode, P):
    begin(mode, 'sky_zhiyi', dict(day=('dfe8f2', .55), dusk=('8a7391', .34), night=('2a2f60', .20), late=('2b3768', .20)))
    glow('lampb', day=.6, dusk=6., night=9., late=.0)(mode); glow('shadeg', day=.72, dusk=1.7, night=2.4, late=.35)(mode); glow('strip', day=1.2, dusk=6., night=8., late=2.2)(mode); glow('flame', day=6., dusk=9., night=10., late=9.)(mode); glow('sky', day=1.6, dusk=1.15, night=.95, late=.80)(mode)
    X0, X1 = LEFT + .02, -1.30; nic = lambda w: [area('nic', ((X0 + X1) / 2, WALL_Y - .06, z - .028), ((X0 + X1) / 2, WALL_Y - .10, 0), X1 - X0 - .1, w, 'ffd09a', .02) for z in (.98, 1.40, 1.82, 2.24)]
    mush = lambda w: point('mush', (-.640, -.640, DESK + .185), w, 'ffcf9a', .06); arc = lambda w: area('arc', (1.02, .98, 1.655), (1.02, .98, 0), .24, w, 'ffd2a0')
    if mode == 'day':
        winlight(WALL_Y, WIN, 120, 'eaf2fc'); sun((-.38, -1.0, -.62), 3.6, 'fff4e2'); area('front', (.3, -3.2, 2.3), (0, .4, .7), 2.4, 40, 'f8f2ee'); area('top', (0, .1, 2.72), (0, .1, 0), 2.6, 26, 'f8f4f2'); nic(.35)
    elif mode == 'dusk':
        winlight(WALL_Y, WIN, 62, 'ffb79a'); sun((-.55, -1.0, -.30), 4.6, 'ff9a68', .03); area('front', (.2, -3.2, 2.2), (0, .3, .7), 2.4, 17, 'f0cfc4'); nic(1.0); mush(1.3); arc(5.)
    elif mode == 'night':
        winlight(WALL_Y, WIN, 13, '7f8ce0'); nic(2.0); mush(3.3); arc(17.); area('cove', (0, WALL_Y - .32, 2.70), (0, WALL_Y - .5, 0), 4.6, 8, 'ffd8ac', .05); area('front', (.2, -3.2, 2.1), (0, .3, .8), 2.4, 15, 'ecd0c4'); point('can', (.616, -.650, DESK + .085), .12, 'ffb060', .02)
    else:
        winlight(WALL_Y, WIN, 20, '8898ee'); sun((-.40, -1.0, -.60), .8, '93a8ff', .03); nic(.55); mush(.45); area('front', (.2, -3.2, 2.1), (0, .3, .8), 2.4, 7.5, 'b4acd4'); point('can', (.616, -.650, DESK + .085), .22, 'ffb060', .02)
DECOR = {'desk': [-0.84, 0.46], 'floor': [-1.55, -0.8, 0.92]}      # 过节的东西摆哪（页面坐标）：桌上 [x, z]，地上 [x, z, 大小]，见 assets/web/js/room-decor.js
info = lambda g3, P: info_of(globals(), g3, P)
