"""夏柠的老位置：图书馆三楼东，靠窗。整墙的书、绿罩台灯、窗外一排银杏。"""
from common import *
import common
ROOM_ID = 'xianing'; WALL_Y, LEFT, RIGHT, TOP, DESK = 1.95, -2.45, 2.55, 2.90, .700
WINS = [(.62, 1.02, .62, 2.36), (1.86, 1.02, .62, 2.36)]; WIN = WINS[0]; SUN = [-.40, -.46, 1]; BED_X = -1.28; SIZE = {'art': 2048}
BOUNDS = [-2.45, 2.55, 2.9, 2.4]          # 左墙、右墙、天花板、屋子朝镜头这边到哪（glTF 坐标）：镜头不许看到这外面
CHAIR = {"seat": 0.462, "half": 0.2, "front": 0.17, "back": -0.212, "slope": 0.1, "top": 0.9}          # 椅面、椅背在哪：长发搭在上面，不从中间穿过去
LAMPS = [(-.640, -.655, DESK + .295, .56), (1.02, -.655, DESK + .295, .5)]; VIEW = views(); SKIRT = [[32, 20], [0], [45, 20]]
HABITS = dict(day={'sit_write': 5, 'sit_read': 5, 'sit_sip': 3, 'sit_window': 3, 'sit_chin': 3, 'sit_stretch': 2}, dusk={'sit_window': 4, 'sit_read': 4, 'sit_write': 4, 'sit_sip': 2, 'sit_chin': 3, 'sit_stretch': 2}, night={'sit_write': 5, 'sit_read': 5, 'sit_sip': 3, 'sit_chin': 3, 'sit_doze': 2, 'sit_stretch': 2, 'sit_yawn': 2}, late={'sit_doze': 6, 'sit_read': 3, 'sit_chin': 2, 'sit_stretch': 2, 'sit_yawn': 4})
LIGHT = dict(day=dict(key=['#fff8e8', 1.72, [.7, 1.7, 2.8]], rim=['#ffe9b8', .85, [1.0, 1.0, -1.8]], edge=['#ffeec4', .22]), dusk=dict(rim=['#ffb070', .85, [1.0, .8, -1.7]]), night=dict(ambient=['#c4b4a4', .62], key=['#ffdca6', 1.72, [-1.9, .8, 2.0]], rim=['#8fa4e8', .70, [.9, 1.2, -1.5]]), late=dict(ambient=['#b4a8b0', .62], key=['#f4d6b0', 1.24, [-1.6, 1.0, 2.0]], rim=['#9db6ff', .9, [1.0, 1.2, -1.6]]))
LOOKS = looks(day=dict(dir=[.6, .7, .5], glow=['#ffe0b0', 0]), dusk=dict(glow=['#ffb765', 0]), night=dict(lampbulb=['#fff0cc', 1], glow=['#ffb052', 0]), late=dict(lampbulb=['#fff0cc', 1], lampGlow=['#ffc075', .40], glow=['#ffb052', 0], dir=[-.8, .6, .5], lit=['#eed2b2', .94], shade=['#8c7c84', .84]))
SPOT = {'cup': (-.180, -.445), 'pen': (.09, -.418), 'page': (.300, -.392)}; BOOK = (.300, -.392, .108, .160)
CAMS = {'l': ((.9, -1.5, 1.35), (-1.3, 1.4, 1.1)), 'r': ((-.9, -1.4, 1.3), (1.2, 1.6, 1.0)), 'd': ((.1, -1.45, 1.35), (0, -.45, .74))}
OLD = ['7a3b32', '3a4d44', 'a8792f', '56412f', '2f3f55', '8c5a3a', '5d2f3a', '6f6a4a', 'b9a27a', '3d2c26', '94433a', '4a5f6a', 'c2ab80', '725035']

def shell():
    herringbone(LEFT, RIGHT, WALL_Y, (('9c6f48', '7f5636'), ('8f6440', '734c2e'), ('a87a50', '8a5f3c')), .095, .46, -2.2)
    walls(LEFT, RIGHT, WALL_Y, TOP, 'e9dfc8', 'dfd2b6', '5a3d29', WINS, 'f0e8d6', skirt=.14)
    wd = mat('trimw', '5a3d29', .5, 'wood', '472f1f'); lin = mat('blind', 'e6d6b0', .9, 'weave', 'd8c69c')
    for w in WINS:
        window(WALL_Y, w, '5a3d29', 2, (.34, .72), fw=.06, bar=.02); cx, ww, z0, z1 = w
        for s in (-1, 1): box('case', 'shell', wd, (cx + s * (ww / 2 + .045), WALL_Y - .012, (z0 + z1) / 2 + .02), (.09, .024, z1 - z0 + .14), .006)
        box('case', 'shell', wd, (cx, WALL_Y - .016, z1 + .06), (ww + .24, .032, .12), .010); box('case2', 'shell', wd, (cx, WALL_Y - .030, z1 + .128), (ww + .30, .06, .024), .008)
        box('blind', 'shell', lin, (cx, WALL_Y + .012, z1 - .13), (ww - .05, .006, .26), .002, 1); tube('blr', 'shell', lin, [(cx - ww / 2 + .02, WALL_Y + .010, z1 - .02), (cx, WALL_Y + .010, z1 - .02), (cx + ww / 2 - .02, WALL_Y + .010, z1 - .02)], .022, 12); box('blb', 'shell', wd, (cx, WALL_Y + .010, z1 - .262), (ww - .05, .012, .014), .003); tube('blc', 'shell', lin, [(cx, WALL_Y + .004, z1 - .265), (cx, WALL_Y + .004, z1 - .33), (cx, WALL_Y + .004, z1 - .37)], .0016, 4)
    for x0, x1 in ((-.02, .02), ): pass
    box('wains', 'shell', wd, (1.24, WALL_Y - .010, .30), (2.62, .020, .60), .004)          # 窗下的护墙板
    for i in range(5): box('wainp', 'shell', mat('trimw2', '66472f', .5, 'wood', '523624'), (.18 + i * .53, WALL_Y - .024, .35), (.42, .010, .34), .008, 2)
    box('rug', 'shell', mat('rug', '6d2f2e', .95, 'weave', '5c2627', scale=.7), (.1, -.25, .006), (3.0, 2.0, .012), .005)
    for a, b, c, d in ((.1, .66, 2.8, .035), (.1, -1.16, 2.8, .035), (-1.30, -.25, .035, 1.8), (1.50, -.25, .035, 1.8)): box('rugs', 'shell', mat('rugg', 'c9a45c', .95, 'weave', 'b8924a', scale=.7), (a, b, .0126), (c, d, .0012), 0, 1)

def back():
    wd = mat('trimw', '5a3d29'); wd2 = mat('trimw2', '66472f'); br = mat('brass', 'c09a4e', .3); dk = mat('dark', '2a2220', .5); bk = mat('shback', '3f2a1c', .8, 'wood', '33211650'[:6])
    # ---- 整面墙的书架 ----
    X = [-2.44, -1.70, -.96, -.18]; D = .30; Y0 = WALL_Y; lv = [.16, .50, .84, 1.16, 1.48, 1.80, 2.12, 2.42]
    box('shback', 'back', bk, ((X[0] + X[-1]) / 2, Y0 - .006, 1.30), (X[-1] - X[0], .012, 2.6), 0)
    for x in X: box('shp', 'back', wd, (x, Y0 - D / 2, 1.28), (.042, D, 2.56), .006); box('shpf', 'back', wd2, (x, Y0 - D - .004, 1.28), (.052, .012, 2.50), .004)
    for z in lv: box('shz', 'back', wd2, ((X[0] + X[-1]) / 2, Y0 - D / 2, z), (X[-1] - X[0], D, .026), .004)
    box('shb0', 'back', wd, ((X[0] + X[-1]) / 2, Y0 - D / 2 - .01, .075), (X[-1] - X[0] + .05, D + .03, .15), .008); box('shtop', 'back', wd, ((X[0] + X[-1]) / 2, Y0 - D / 2 - .01, 2.585), (X[-1] - X[0] + .10, D + .06, .06), .014); box('shtop2', 'back', wd2, ((X[0] + X[-1]) / 2, Y0 - D - .02, 2.53), (X[-1] - X[0] + .05, .03, .07), .010)
    for i, z in enumerate(lv[:-1]):
        for j in range(3):
            a, b = X[j] + .026, X[j + 1] - .026; hh = (lv[i + 1] - z) - .045
            if (i, j) == (2, 2): spines('back', a, a + .30, Y0 - D + .035, z + .013, hh * .66, hh * .94, .20, OLD, seed=i * 7 + j); continue
            if (i, j) == (4, 1): spines('back', a + .26, b, Y0 - D + .035, z + .013, hh * .70, hh * .96, .20, OLD, seed=i * 7 + j); continue
            spines('back', a, b - (.0 if (i + j) % 3 else rng.uniform(.03, .10)), Y0 - D + .035, z + .013, hh * .66, hh * .96, .20, OLD, seed=i * 7 + j)
    # 空出来的两格：地球仪、石膏像似的小花瓶
    zz = lv[2] + .013; gx = -.38; lathe('glb', 'back', wd, [(0, 0), (.055, 0), (.058, .008), (.020, .020), (.010, .050), (0, .050)], (gx, Y0 - .17, zz), 28); ball('glo', 'back', mat('globe', '5f8f9c', .4, 'speck', 'c2a468', scale=5), .080, (gx, Y0 - .17, zz + .145), n=16, seg=28); tube('glr', 'back', br, [(gx + .092 * math.cos(a), Y0 - .17, zz + .145 + .092 * math.sin(a)) for a in (math.radians(d) for d in range(-120, 70, 20))], .0036, 8)
    vx = X[1] + .13; zv = lv[4] + .013; lathe('vase', 'back', mat('vase', 'dfe4dc', .35), [(0, 0), (.032, 0), (.050, .040), (.046, .085), (.022, .120), (.020, .140), (.028, .150), (.024, .150), (.016, .135), (0, .12)], (vx, Y0 - .18, zv), 32)
    # 书架上的编号牌、滑轨、梯子
    for j in range(3): c = (X[j] + X[j + 1]) / 2; box('tag', 'back', br, (c, Y0 - D - .010, lv[-1] + .062), (.17, .006, .062), .003); box('tagp', 'back', mat('tagp', 'f1e8d2', .8), (c, Y0 - D - .0138, lv[-1] + .062), (.145, .002, .042), 0, 1)
    tube('rail', 'back', br, [(X[0], Y0 - D - .035, 2.32), ((X[0] + X[-1]) / 2, Y0 - D - .035, 2.32), (X[-1] + .02, Y0 - D - .035, 2.32)], .011, 12)
    lx = -1.52
    for s in (-.19, .19): box('lad', 'back', wd2, (lx + s, Y0 - D - .235, 1.18), (.030, .055, 2.40), .007, 2, (-.155, 0, 0)); tube('ladh', 'back', br, [(lx + s, Y0 - D - .050, 2.345), (lx + s, Y0 - D - .032, 2.362), (lx + s, Y0 - D - .015, 2.335)], .006); cylm('ladw', 'back', dk, .030, .022, (lx + s - .011, Y0 - D - .42, .032), 20, (0, math.pi / 2, 0))
    for i in range(7): z = .28 + i * .30; box('rung', 'back', wd, (lx, Y0 - D - .235 + (1.18 - z) * -.156, z), (.37, .060, .022), .006)
    # ---- 左墙：目录柜、挂图 ----
    cw = mat('cab', '7a5233', .5, 'wood', '65422a'); box('cab', 'back', cw, (LEFT + .21, .30, .48), (.40, .92, .96), .010); box('cabt', 'back', wd, (LEFT + .21, .30, .975), (.44, .98, .030), .008)
    for i in range(5):
        for j in range(5): y = -.075 + j * .1875; z = .14 + i * .172; box('drw', 'back', wd2, (LEFT + .414, y, z), (.012, .172, .155), .004); box('drl', 'back', br, (LEFT + .422, y, z + .028), (.004, .075, .036), .002); box('drp', 'back', mat('tagp', 'f1e8d2'), (LEFT + .4245, y, z + .028), (.002, .062, .026), 0, 1); ball('drk', 'back', br, .009, (LEFT + .428, y, z - .030))
    z = stack('back', LEFT + .20, .02, .99, 4, .17, .24, 1.4); stack('back', LEFT + .22, .55, .99, 2, .16, .22, 1.7)
    frame('back', 'xn_map', (LEFT + .012, .32, 1.62), .82, .56, 'left', '5a3d29', .035); frame('back', 'xn_ginkgo', (1.24, WALL_Y, 1.62), .125, .170, 'back', '5a3d29', .010)
    # ---- 窗边：窗台上的绿萝、书车、她的书包搭在旁边椅子上 ----
    zs = WINS[0][2]; plant('back', .27, WALL_Y - .06, zs, 1.05, '6f9f58', '47713f', 'c98f6d', 18, 1.0, .30); plant('back', 2.18, WALL_Y - .06, zs, 1.25, '7da85e', '4d7a44', 'e6ddc8', 20, .8, .28); stack('back', .92, WALL_Y - .07, zs, 4, .14, .19, .15); stack('back', 1.62, WALL_Y - .07, zs, 2, .15, .21, -.2)
    cx, cy = 1.52, 1.18; tm = mat('troll', '3d5a4c', .45)
    for x in (-.30, .30):
        for y in (-.17, .17): box('tp', 'back', tm, (cx + x, cy + y, .48), (.026, .026, .82), .006); cylm('tw', 'back', dk, .036, .024, (cx + x - .012, cy + y, .036), 20, (0, math.pi / 2, 0))
    for z in (.20, .54, .86): box('ts', 'back', tm, (cx, cy, z), (.62, .37, .020), .005); box('tsl', 'back', tm, (cx, cy - .18, z + .03), (.62, .012, .05), .004)
    books('back', cx - .27, cx + .27, cy - .15, .551, .18, .25, .17); books('back', cx - .27, cx + .18, cy - .15, .211, .18, .25, .17); books('back', cx - .27, cx + .05, cy - .15, .871, .17, .24, .17); stack('back', cx + .17, cy, .871, 3, .15, .21, .3)
    # 落地灯似的高吊灯：黄铜杆 + 乳白玻璃
    op = mat('opal', 'f6ecd4', .4)
    for x, y in ((-1.05, .62), (.85, .62)):
        tube('pc', 'back', br, [(x, y, 2.22), (x, y, 2.55), (x, y, TOP)], .006, 8); lathe('pcap', 'back', br, [(0, 0), (.060, 0), (.050, .030), (.012, .044), (0, .044)], (x, y, 2.215), 28); lathe('lbulb', 'glow', mat('opalg', 'fff0cc', .5, emit=2.), [(0, -.150), (.075, -.142), (.128, -.100), (.146, -.045), (.120, -.008), (.058, .002), (0, .002)], (x, y, 2.215), 36)
    # 旁边的空椅子和书包（桌子右头）
    sx, sy = .98, .06; seat = mat('seatd', '6b4a31', .5, 'wood', '563923')
    box('oseat', 'back', seat, (sx, sy, .44), (.44, .42, .030), .012, 3, (0, 0, .12)); [box('ol', 'back', seat, (sx + a, sy + b, .22), (.036, .036, .44), .008) for a in (-.18, .18) for b in (-.17, .17)]; [box('ob', 'back', seat, (sx + a, sy + .20, .70), (.032, .028, .56), .008, 2, (-.10, 0, .0)) for a in (-.19, .19)]; [box('osl', 'back', seat, (sx, sy + .20 + (z - .70) * .10, z), (.36, .018, h), .008, 3, (-.10, 0, 0)) for z, h in ((.92, .09), (.70, .04))]
    bg = mat('bagx', '4f5f8a', .9, 'weave', '43527a'); soft('bagx', 'back', bg, (sx - .01, sy + .03, .625), (.31, .17, .36), .30, .010, 12, (-.06, 0, .12)); soft('bagf', 'back', mat('bagf', '3f4d72', .9, 'weave', '35426a'), (sx - .015, sy - .055, .56), (.23, .05, .18), .35, .006, 14, (-.06, 0, .12)); tube('bagh', 'back', bg, [(sx - .05, sy + .04, .79), (sx - .01, sy + .04, .845), (sx + .04, sy + .045, .79)], .009)
    # 书包上的小猫挂件
    ct = mat('ctoy', 'f4f0e6', .7); ball('ctb', 'back', ct, .020, (sx - .105, sy - .078, .53), (1, .7, 1.1)); ball('cth', 'back', ct, .019, (sx - .105, sy - .080, .562)); [ball('cte', 'back', ct, .007, (sx - .105 + s * .011, sy - .080, .580), (.8, .6, 1.4)) for s in (-1, 1)]; [ball('cty', 'back', dk, .0024, (sx - .105 + s * .007, sy - .098, .564)) for s in (-1, 1)]; tube('ctr', 'back', mat('red', 'b5443a', .6), [(sx - .105, sy - .078, .585), (sx - .103, sy - .07, .63), (sx - .10, sy - .06, .665)], .002, 5)
    # 天花板上的牌子（全景看得到）
    img('xn_sign', 'back', (-.55, WALL_Y - D - .055, 2.44), .46, .121) if False else None
    img('xn_quiet', 'back', (-.110, WALL_Y - .004, 1.52), .13, .13) if False else None
    return []

def banker(x, y, rz=0.):
    '黄铜底座、绿玻璃罩的台灯'
    br = mat('brass', 'c09a4e'); gr = mat('green', '1f6b4c', .18); wh = mat('grin', 'e9f0dc', .4); z = DESK
    lathe('lb', 'near', br, [(0, 0), (.070, 0), (.074, .006), (.066, .014), (.030, .020), (.014, .032), (.009, .050), (.009, .062)], (x, y, z), 40); tube('ls', 'near', br, [(x, y, z + .05), (x, y, z + .20), (x, y, z + .335)], .0068, 12); ball('lk', 'near', br, .013, (x, y, z + .345)); tube('lsp', 'near', br, [(x - .058, y, z + .335), (x, y, z + .342), (x + .058, y, z + .335)], .0042, 8)
    L_, R_ = .155, .072
    def f(u, v, k=1.): a = math.pi * (.06 + .88 * v); e = abs(u - .5) * 2; r = R_ * k * (1 - .10 * e ** 4); return (x + (u - .5) * 2 * L_ * (1 if k == 1 else .985), y - math.cos(a) * r, z + .268 + math.sin(a) * r * 1.02)
    grid('lsh', 'near', gr, 22, 14, f); grid('lsi', 'near', wh, 22, 14, lambda u, v: f(u, 1 - v, .955))
    for s in (0, 1): c = [f(s, i / 14) for i in range(15)]; _cap('lsc', gr, c)
    tube('lrim', 'near', br, [f(i / 6, 0) for i in range(7)], .0028, 8); tube('lrim', 'near', br, [f(i / 6, 1) for i in range(7)], .0028, 8); tube('lbulb', 'glow', mat('lampb', 'ffe2a4', .5, emit=10.), [(x - .085, y, z + .292), (x, y, z + .292), (x + .085, y, z + .292)], .015, 14); tube('pull', 'near', br, [(x + .045, y - .01, z + .27), (x + .045, y - .01, z + .23), (x + .045, y - .01, z + .195)], .0013, 4); ball('pulb', 'near', br, .0055, (x + .045, y - .01, z + .190))
def _cap(name, m, pts): common._faces(name, 'near', m, pts, [tuple(range(len(pts)))])

def near():
    top = mat('topd', '8a5c3a', .38, 'wood', '6f472b', scale=.8); lg = mat('legd', '6b4a31', .5, 'wood', '563923'); br = mat('brass', 'c09a4e'); pg = mat('pages', 'f1e9d8', .9)
    box('top', 'near', top, (.20, -.53, DESK - .018), (2.50, .70, .036), .010, 3); box('apr', 'near', lg, (.20, -.83, DESK - .080), (2.30, .024, .088), .005)
    for x in (-.98, 1.38):
        for s in (-1, 1): lathe('leg', 'near', lg, [(0, 0), (.026, 0), (.030, .02), (.022, .06), (.034, .20), (.040, .42), (.030, .50), (.040, .54), (.040, .664), (0, .664)], (x, -.53 + s * .27, 0), 24)
    chair(mat('seatd', '6b4a31'), mat('cushd', '3d5a4c', .95, 'weave', '334c40'), slats=3); banker(-.640, -.655); banker(1.02, -.655)
    # 摊开的课本：真的有字，中间的那一页会被她翻过去
    X_, Y_, W_, D_ = BOOK; cv = mat('bkc', '8c3b34', .6, 'weave'); box('bcover', 'near', cv, (X_, Y_, DESK + .0018), (W_ * 2 + .012, D_ + .012, .0036), .001, 1)
    h = lambda u: .0036 + .0105 * (1 - .30 * u) * min(1, (u + .015) * 10) ** .5
    for s, n in ((-1, 'xn_page_l'), (1, 'xn_page_r')):          # 她那边看是正的：左页在 +X
        grid('bpage', 'near', pg, 16, 2, lambda u, v, s=s: (X_ + s * W_ * u, Y_ + (v - .5) * D_, DESK + h(u))); m = mat('img_' + n, 'ffffff', .8, 'image', image=ART(n)); grid(n, 'art', m, 16, 1, (lambda u, v, s=s: (X_ + s * W_ * (1 - u if s > 0 else u) if False else X_ + (W_ - 2 * W_ * 0 - u * W_ if s > 0 else -u * W_), Y_ + (.5 - v) * D_, DESK + h(1 - u if s > 0 else u) + .0004)))
        for i in range(4): box('bedge', 'near', pg, (X_ + s * (W_ - .0008 * i), Y_, DESK + .0042 + i * .0014), (.002, D_ - .001, .0010), 0, 1)
    # 笔记本（写的就是它）
    img('xn_note', 'near', (.075, -.42, DESK + .0052), .175, .244, up(.10)); [box('sheet', 'near', mat('sheet_', 'fbf8ef', .9), (.075 + i * .0008, -.42 - i * .0005, DESK + .0006 + i * .0011), (.175, .244, .0009), 0, 1, (0, 0, .10 + i * .004)) for i in range(4)]
    for i in range(12): v = V((.075, -.42, 0)) + V(((.0875 + .001), -.112 + i * .0204, 0)) @ M.Rotation(-.10, 3, 'Z'); tube('ring', 'near', br, [(v.x + .004, v.y, DESK + .002), (v.x, v.y, DESK + .0085), (v.x - .005, v.y, DESK + .004)], .0009, 5, res=3)
    # 卷子、荧光笔、便利贴
    img('xn_exam', 'near', (-.355, -.690, DESK + .0022), .17, .237, up(-.35)); box('exs', 'near', mat('sheet_', 'fbf8ef'), (-.352, -.692, DESK + .0009), (.17, .237, .0012), 0, 1, (0, 0, -.31))
    for i, (n, x, y, r) in enumerate((('xn_n1', -.060, -.665, .1), ('xn_n2', .010, -.690, -.12))): img(n, 'near', (x, y, DESK + .0016), .056, .056, up(r))
    for i, c in enumerate(('f2d84a', 'f29ab0', '8fd0a0')): tube('hl', 'near', mat('hl' + c, c, .4), [(.115 + i * .016, -.685 - i * .004, DESK + .0062), (.150 + i * .016, -.720 - i * .004, DESK + .0062), (.192 + i * .016, -.762 - i * .004, DESK + .0062)], .0058, 10); tube('hlc', 'near', mat('dark', '2a2220'), [(.108 + i * .016, -.678 - i * .004, DESK + .0062), (.112 + i * .016, -.682 - i * .004, DESK + .0062), (.116 + i * .016, -.686 - i * .004, DESK + .0062)], .0046, 10)
    # 一摞参考书 + 上面的眼镜盒、抹茶蛋糕、保温杯、「请轻声」台牌
    z = stack('near', .640, -.640, DESK, 5, .165, .230, .25); box('case', 'near', mat('gcase', '3d5a4c', .4), (.640, -.640, z + .017), (.150, .058, .034), .014, 4, (0, 0, .45))
    cylm('pl', 'near', mat('plate', 'f4f0e4', .3), .062, .007, (-.395, -.455, DESK), 40); ck = (-.395, -.455, DESK + .007)
    for i, (h0, h1, c) in enumerate(((0, .014, 'cdb98a'), (.014, .018, 'fdf8ea'), (.018, .031, 'a9bf72'), (.031, .035, 'fdf8ea'), (.035, .046, '9ab45f'), (.046, .050, '7f9a45'))):
        P_ = [(-.030, .034), (.034, .012), (-.030, -.034)]; n = 3; pts = [(ck[0] + x, ck[1] + y, ck[2] + hh) for hh in (h0, h1) for x, y in P_]; common._faces('cake', 'near', mat('cake' + c, c, .8, 'speck', scale=9), pts, [(0, 1, 2), (5, 4, 3), (0, 3, 4, 1), (1, 4, 5, 2), (2, 5, 3, 0)])
    ball('cakb', 'near', mat('red', 'b5443a'), .0075, (ck[0] - .012, ck[1], ck[2] + .056)); tube('fork', 'near', mat('steel', 'c8c8c4', .25), [(-.415, -.505, DESK + .010), (-.375, -.512, DESK + .010), (-.330, -.518, DESK + .008)], .0022, 6)
    tm = mat('therm', 'd8a0b4', .35); lathe('th', 'near', tm, [(0, 0), (.032, 0), (.034, .004), (.034, .150), (.030, .160), (0, .160)], (-.830, -.480, DESK), 36); lathe('thl', 'near', mat('steel', 'c8c8c4'), [(.0305, .160), (.0315, .162), (.0315, .200), (.028, .206), (0, .206)], (-.830, -.480, DESK), 36)
    q = [(1.22, -.40), (1.38, -.40), (1.38, -.36), (1.22, -.36)]; o = img('xn_quiet', 'near', (.835, -.460, DESK + .052), .092, .092, (-.30, 0, -.16)); box('qs', 'near', mat('dark', '2a2220'), (.8365, -.4555, DESK + .0505), (.098, .004, .098), .001, 1, (-.30, 0, -.16)); box('qb', 'near', mat('legd', '6b4a31'), (.838, -.445, DESK + .006), (.108, .050, .012), .003, 2, (0, 0, -.16))
    lathe('coas', 'near', mat('coasg', '3d5a4c', .9, 'weave'), [(0, 0), (.046, 0), (.047, .0016), (.046, .0030), (0, .0030)], (*SPOT['cup'], DESK), 36)

def props():
    # 抹茶拿铁：白瓷直筒杯，杯壁一只猫
    ce = mat('cer', 'f6f2e6', .15); gr = mat('mat', 'b7c98a', .5); H_ = .096; r = lambda z: .0325 + .0035 * z / H_
    cup = [lathe('c', 'p', ce, [(0, 0), (.0305, 0), (r(0), .003), (r(.05), .05), (r(H_) - .0004, H_ - .0012), (r(H_) - .0016, H_), (r(H_) - .0034, H_ - .0014), (.0300, .078)], (0, 0, 0), 48), cylm('c', 'p', gr, .0312, .001, (0, 0, .0785), 40), lathe('c', 'p', mat('stripe', '4f7a5a', .3), [(r(.012) + .0004, .012), (r(.018) + .0004, .018)], (0, 0, 0), 48)]
    fo = mat('foam', 'f3efd8', .6); cup += [ball('c', 'p', fo, .0085, (dx, dy, .0796), (1, 1, .10), 6, 14) for dx, dy in ((-.006, .003), (.006, .003))]; cup.append(ball('c', 'p', fo, .010, (0, -.004, .0796), (.9, 1.1, .10), 6, 14))
    ink = mat('ink', '4a4440', .5); an = -math.pi / 2; w = lambda a, z: ((r(z) + .0004) * math.cos(an + a), (r(z) + .0004) * math.sin(an + a), z)
    cup += [tube('c', 'p', ink, [w(-.30, .045), w(-.33, .062), w(-.20, .056), w(0, .057), w(.20, .056), w(.33, .062), w(.30, .045), w(.15, .036), w(-.15, .036)], .0008, 5, True, 4)] + [ball('c', 'p', ink, .0018, w(s * .12, .048), n=6, seg=8) for s in (-1, 1)]
    as_prop('cup', cup)
    # 笔：笔尖在原点，朝 +Z
    bd = mat('penb', '4f3a7a', .3); go = mat('gold_', 'd9b86a', .25); as_prop('pen', [lathe('c', 'p', go, [(0, 0), (.0008, .0005), (.0032, .013)], (0, 0, 0), 20), lathe('c', 'p', bd, [(.0034, .013), (.0040, .018), (.0040, .118), (.0036, .124), (0, .125)], (0, 0, 0), 20), lathe('c', 'p', go, [(.0043, .078), (.0043, .083)], (0, 0, 0), 20), tube('c', 'p', go, [(0, .0046, .118), (0, .0062, .108), (0, .0050, .088)], .0009, 5)])
    # 正在翻的那一页：转轴在书脊（原点），平躺在 -X 那一边
    X_, Y_, W_, D_ = BOOK; pg = mat('pagep', 'f6f0e2', .9); ln = mat('pline', 'a8a298', .9); h = lambda u: .0036 + .0105 * (1 - .30 * u) * min(1, (u + .015) * 10) ** .5 - .0036 + .0012
    o = [grid('c', 'p', pg, 12, 1, lambda u, v: (-W_ * .985 * u, (v - .5) * (D_ - .002), h(u)))] + [box('c', 'p', ln, (-W_ * .52 - (.008 if i % 5 == 4 else 0), -D_ * .40 + i * .0098, h(.52) + .0018 * (1 if s else -1) + (.0008 if s else -.0002)), (W_ * (.70 if i % 5 != 4 else .5), .0016, .0001), 0, 1) for s in (1,) for i in range(15)] if False else [grid('c', 'p', pg, 12, 1, lambda u, v: (-W_ * .985 * u, (v - .5) * (D_ - .002), h(u)))]
    for i in range(16):
        for e in (.0003, -.0003): o.append(grid('c', 'p', ln, 8, 1, lambda u, v, i=i, e=e: (-W_ * (.12 + (.76 if i % 5 != 4 else .5) * u), D_ * .41 - i * .0098 + v * .0017, h(.12 + .76 * u) + e)))
    as_prop('page', o)

def build(im=None):
    shell(); P = back(); near(); props(); sky('sky_xianing_day', 1.35, 5.2, 8.2, 5.1, 1.75); return P

def lights(mode, P):
    begin(mode, 'sky_xianing', dict(day=('e6ead8', .45), dusk=('8a6f78', .28), night=('27305a', .10), late=('2b3768', .11)))
    glow('lampb', day=1.2, dusk=9., night=13., late=10.)(mode); glow('opalg', day=.9, dusk=2.2, night=3.2, late=.0)(mode); glow('sky', day=1.7, dusk=1.15, night=.75, late=.70)(mode)
    lp = lambda w: [area('bank', (x, y, z - .02), (x, y, 0), .16, w, 'ffd08a', .08) for x, y, z, _ in LAMPS]; pend = lambda w: [point('pend', (x, y, 2.10), w, 'ffe0ac', .13) for x, y in ((-1.05, .62), (.85, .62))]
    if mode == 'day':
        [winlight(WALL_Y, w, 46, 'fff2d8') for w in WINS]; sun((-.46, -1.02, -.62), 5.4, 'ffe9bc'); area('front', (.3, -3.2, 2.3), (0, .4, .8), 2.4, 40, 'fff2de'); area('top', (0, .1, 2.82), (0, .1, 0), 2.6, 26, 'fff2dc'); lp(.10)
    elif mode == 'dusk':
        [winlight(WALL_Y, w, 24, 'ffb07a') for w in WINS]; sun((-.62, -1.0, -.38), 5.8, 'ff9650', .03); area('front', (.2, -3.2, 2.2), (0, .3, .8), 2.4, 18, 'ffd4b4'); lp(.85); pend(5.)
    elif mode == 'night':
        [winlight(WALL_Y, w, 4, '6f86d8') for w in WINS]; lp(1.5); pend(9.5); area('front', (.2, -3.2, 2.1), (0, .3, .8), 2.4, 14, 'ffdcb0')
    else:
        [winlight(WALL_Y, w, 9, '7f98ec') for w in WINS]; sun((-.44, -1.0, -.66), .8, '8fa8ff', .03); lp(1.25); area('front', (.2, -3.2, 2.1), (0, .3, .8), 2.4, 6.5, 'd0bcae')
DECOR = {'desk': [0.8, 0.69], 'floor': [-1.42, -1.0, 0.92]}      # 过节的东西摆哪（页面坐标）：桌上 [x, z]，地上 [x, z, 大小]，见 assets/web/js/room-decor.js
info = lambda g3, P: info_of(globals(), g3, P)
