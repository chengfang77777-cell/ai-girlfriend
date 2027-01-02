"""夏柠在图书馆：记笔记、翻书、喝抹茶拿铁、拳头撑着脸发呆、熬不住打瞌睡。
blender -b --python room_xianing.py -- <输出目录> [动作,..|person:<存到哪.blend>]"""
import os; HERE = os.path.dirname(os.path.abspath(__file__))
CFG = dict(id='xianing', chin_rest=(-.245, 56), chin_side=-4, chin_low=-7, chin_lean=(16., 21., 26., 31., 36., 41.), back_off='R', chin_lift=.02, chin_up=.10, rest=dict(out_r=True, body=dict(lean=5, tilt=6, fwd=.06, hp=-10, hr=-3, shL=(-3, -2), shR=(-3, -2)), L=(.175, -.345, -.30, -.95, 'flat'), R=(-.252, -.290, -.03, -1, 'flat')), model='tsundere.vrm', seat=.350, desk=.700, half=1.40, window=(.80, 1.9, 1.5), window_x=.02, win_twist=22, win_head=28, sip_soft=.005, lookdown=(.075, -.42, .705), cross=(.052, .045), chin_out=.075, chin_fwd=.060, clasp=.120, cuff=.010, home={'R': (-.240, -.266), 'L': (.185, -.285)}, grip_back=.066, think=('L', True), stance={'L': (.080, -.320, -9, 0, .0), 'R': (-.080, -.300, -9, 0, .0)}, style=dict(happy='cover', angry='cross', wave=.62, energy=.6, tilt=5))
exec(open(os.path.join(HERE, 'stage.py'), encoding='utf-8').read())
PROPS['cup'] = Prop((-.180, -.445, DESK + .003), cyl(.096, (.0325, 0), (.036, 1)), shadow=.13, hot=.09)
PROPS['pen'] = Prop((.090, -.418, DESK + .0052 + .0044), rod(.125), aim((-.643, -.766, 0)))
BOOK = (.300, -.392, .108, .160); PROPS['page'] = Prop((BOOK[0], BOOK[1], DESK + .0036)); PROPS['page'].page = BOOK[2:]
G = Grip('cup', .040); PEN = Pen('pen', DESK + .0052, (.130, .010, .080, -.345, .013))
@clip('sit_sip', 8.6, busy=(1.3, 6.2))
def sip(t, D): return sip_clip(t, D, G)
@clip('sit_write', 12.0, busy=(1.4, 10.3))
def write(t, D): return PEN.clip(t, D, left=V((.036, .008, 0)))
@clip('sit_chin', 9.0)
def chin(t, D): return chin_clip(t, D, 'L', fist=True)
@clip('sit_doze', 12.0)
def doze(t, D): return chin_clip(t, D, 'L', fist=True, doze=True)
# ---------------- 翻书：只用左手，右手一直搁在桌上。左手伸到右页靠自己这边的纸角，食指在上、拇指从底下挑起来，掌心朝下带过书脊松手；手往自己这边让开，纸飘落，再按上去抹平。两次翻法不一样 ----------------
def page_turn(u, v, s): p, bend, skew = s; return math.pi * max(0., min(1., p + bend * (u - .45) + skew * u * v))
def page_at(s, u, v=0.):
    """书页上的一点在哪。s=(翻了几成, 弯多少, 斜多少)，u 离书脊多远（0～1），v 靠她多少（-.5～.5）。
    弯：正 = 纸边领先（被指尖挑起来），负 = 纸边拖在后面（飘落）；斜：靠她这边的纸角先起来。和 room-scene.js 的 pageCurve 是同一个算法"""
    X_, Y_, W_, D_ = BOOK; rise = lambda x: .0105 * (1 - .30 * x) * math.sqrt(min(1., (x + .015) * 10)); x = z = 0.
    for i in range(24): a = page_turn(u * (i + .5) / 24, v, s); x -= math.cos(a) * W_ * u / 24; z += math.sin(a) * W_ * u / 24
    return V((X_ + x, Y_ + v * D_, DESK + .0044 + rise(0) + z + (rise(u) - rise(0)) * math.cos(page_turn(u, v, s)) ** 2))
def reading(t, D, k, **more): torso(t, D, lean=LEAN + 10 * k + more.get('lean', 0), twist=(11 + more.get('twist', 0)) * k, side=3 * k + more.get('side', 0), hp=2 + 13 * k + more.get('hp', 0), hy=(11 + more.get('hy', 0)) * k, hr=(-2 + more.get('hr', 0)) * k, shL=(1 * k, 9 * k), shR=(more.get('shR', 0), 6 * k), tilt=-3 + 3 * k)
L_.name = 'sit_read'; reading(6., 13., 1.); R.upd()
ONPAGE = R.settle('L', (.384, -.258), V((.05, -.99, .05)).normalized(), V((-.05, .0, -1)).normalized(), V((.85, .30, -.6)), [22, 8, 10, 12, 25], base=(12, 16, 9))
def side_pinch(curl, thick, way=V((0, .62, .78))):
    '拇指肚贴着食指靠拇指那一侧，中间夹着纸：手腕转得最舒服的捏法'
    def cost(th, q): b = R.bones_at('L', curl, th, 1.); tip = lambda f, k: V(b[f][2] + (b[f][3] - b[f][2]) * k); return (((tip('Thumb', .88) - tip('Index', .75) - way * (.0118 * KH + thick)) * 1000).length ** 2 + max(0, .4 - R.self_gap('L', curl, th, 1.)[0] * 1000) ** 2 * 8 + R.comfy(q) * 3)
    return R.thumb_fit('L', curl, 1., cost)[0]
_c = dict(Index=(38, 30, 12), Middle=(44, 34, 16), Ring=(47, 38, 20), Little=(46, 40, 22)); PINCH['page'] = dict(curl=_c, thumb=side_pinch(_c, .003), thick=.003)          # 手指自然弯着、一根比一根收，不圈成一个“OK”
GO, HOLD = .70, (.955, .29)          # 翻过几成松手；捏在纸的哪里（靠边、靠她这边的角）
class Turn:
    """翻一页。at 从什么时候开始；reach 左手什么时候伸过去、什么时候捏住；p、bend、skew 是纸的样子（时间都从 at 算）"""
    def __init__(s, at, reach, p, bend, skew): s.at, s.reach, s.p, s.bend, s.skew = at, reach, p, bend, skew; s.let = next(i / 200 for i in range(600) if flow(i / 200, p) >= GO); s.v = (flow(s.let + .02, p) - flow(s.let - .02, p)) / .04
    def page(s, x): return tuple(flow(x, k) for k in (s.p, s.bend, s.skew))
    def led(s, x):
        '手带着的纸：松手以后手不马上停，顺着原来的劲再送一点'
        if x <= s.let: return s.page(x)
        return (GO + s.v * .10 * (1 - math.exp(-(x - s.let) / .10)), *s.page(s.let)[1:])
TURNS = (Turn(2.3, (.0, .62), [(.50, 0.), (.70, .06), (.92, .24), (1.14, .52), (1.34, .77), (1.54, .92), (1.82, 1.)], [(.50, 0.), (.66, .42), (.92, .23), (1.14, -.03), (1.34, -.22), (1.54, -.24), (1.70, -.08), (1.84, 0.)], [(.50, 0.), (.72, .14), (1.00, .20), (1.24, .14), (1.44, .05), (1.62, 0.)]),
         # 第二次：还剩两行没看完，手指先捏起纸角等着，看完才翻过去，比第一次利落
         Turn(7.0, (-1.10, -.42), [(-.50, 0.), (-.20, .030), (.15, .036), (.42, .060), (.60, .20), (.80, .52), (.97, .78), (1.16, .93), (1.44, 1.)], [(-.50, 0.), (-.20, .32), (.15, .35), (.42, .38), (.60, .22), (.80, -.05), (.97, -.25), (1.16, -.25), (1.32, -.08), (1.46, 0.)], [(-.50, 0.), (-.20, .12), (.15, .13), (.42, .17), (.64, .20), (.86, .13), (1.05, .05), (1.22, 0.)]))
pinch_off('L', 'page'); R.upd(); _e = V(basis(V((0, -1, 0)), V((0, 0, -1))).transposed() @ (R.pad('L', 'Thumb') - R.pad('L', 'Index'))).normalized()          # 从食指肚指向拇指肚（手的坐标）
def holding_page(s, open_=0.):
    '左手捏着页边：食指在原来朝上的那面，拇指在背面。手跟着纸边的倾角转；纸角刚翘起来时手不跟到底，不然掌心会朝外翻'
    m = min(1., s[0] / GO); a = math.radians(40 + 8 * math.log1p(math.exp((math.degrees(page_turn(HOLD[0], HOLD[1], s)) - 40) / 8))); N = -V((math.sin(a), 0, math.cos(a))); hd = nlerp(V((-.40, -.84, -.36)), V((.12, -.94, -.30)), m).normalized()
    n = (N - hd * N.dot(hd)).normalized(); palm = max((Q(hd, k * math.atan2(_e.z, _e.y)) @ n for k in (1, -1)), key=lambda q: (basis(hd, q) @ _e).dot(N))
    P = pinch_at('L', page_at(s, *HOLD), hd, palm, 'page', V((.85, .30, -.50))); return dict(P, thumb=mixt(P['thumb'], TH(30, 2, 8, 6, 0), open_), curl=curl_add(P['curl'], [-14 * open_, -11 * open_, -8 * open_, -6 * open_]), free=1.)
def lines(t):
    '看书时眼睛落在哪：(离书脊横着多远, 往她这边多少, 在看左页还是右页 -1～1)。一行一行往右扫，到头很快跳回来；先左页后右页'
    for a, b, side in ((1.3, 2.9, -1), (4.0, 5.5, 1), (5.5, 7.4, -1), (8.3, 9.7, 1), (9.7, 11.0, -1)):
        if a <= t < b: q = (t - a) / .66; r = q % 1; x = .034 - .068 * mj(r / .84) + .068 * mj((r - .86) / .14); return side * .056 + x, .045 - .016 * (q - x / .5), side
    return 0., 0., 0
@clip('sit_read', 13.0)
def read(t, D):
    X_, Y_, W_, D_ = BOOK; k = track(t, [(.3, 0.), (1.7, 1.), (11.1, 1.), (12.7, 0.)]); on = [(T, t - T.at) for T in TURNS]
    look = flow(t, [(1.2, 0.), (1.9, -.8), (2.9, -.5), (3.6, .9), (4.4, 1.), (5.3, .7), (6.0, -.7), (7.3, -.5), (8.0, 1.), (9.5, .7), (10.2, -.8), (11.2, 0.)], .06)          # 头跟着看左页还是右页
    down = flow(t, [(1.4, 0.), (2.8, 1.), (3.7, 0.), (5.4, 1.), (6.0, .1), (7.3, 1.1), (8.1, 0.), (9.6, 1.), (10.2, .2), (11.2, 0.)], .06); go = sum(flow(x - T.let, [(-.85, 0.), (-.05, 1.), (.95, 0.)]) for T, x in on); nod = bump(t, 10.1, 10.4, 10.45, 10.8)
    f = lambda keys: sum(flow(x - T.let, keys) for T, x in on); far = sum(flow(x, [(T.reach[0], 0.), (T.reach[1], 1.), (T.let - .10, .55), (T.let + .45, 0.)]) for T, x in on)
    reading(t, D, k, lean=2.5 * far, twist=-5 * far + 2.5 * go, side=-1.5 * far, hp=2.2 * down * k + 3 * nod - 1.0 * go, hy=3.2 * look, hr=-2.0 * look + 1.2 * go, shL=3 * far)
    # 右手：一直搁在老地方，偶尔点点手指
    H = HOME['R']; put('R', dict(H, curl=curl_add(H['curl'], [-(8 - 1.5 * i) * max(0, math.sin(2 * math.pi * (t - 4.9) / .9 - i * .6)) * bump(t, 4.8, 5.0, 5.9, 6.2) - (6 - i) * max(0, math.sin(2 * math.pi * (t - 9.3) / 1.1 - i * .5)) * bump(t, 9.3, 9.5, 10.3, 10.5) for i in range(4)])))
    # 左手：歇在左边书页的外角；伸过去、挑起来、带过去、松手、让开、按平是连着的一个动作
    wipe = f([(.90, 0.), (1.30, 1.), (2.0, 0.)]); base = mixP(HOME['L'], ONPAGE, k); base = dict(base, curl=curl_add(base['curl'], [-7 * max(0, math.sin(2 * math.pi * (t - 10.0) / .9 - i * .7)) * bump(t, 10.0, 10.2, 10.9, 11.1) for i in range(4)]))
    w = base['w'] + V((.012, .004, 0)) * wipe + Z * .034 * math.sin(math.pi * k); Q_ = base; grip = 0.
    for T, x in on:
        r0, r1 = T.reach; back = 1.0
        if not r0 < x < T.let + back: continue
        y = x - T.let; a = mj((x - r0) / (r1 - r0)) * (1 - mj(y / back)); P = holding_page(T.led(x), max(1 - mj((x - r0 - .50 * (r1 - r0)) / (.50 * (r1 - r0))), mj(y / .16)))
        away = V((.012, .050, .0)) * flow(y, [(0., 0.), (.24, 1.), (.70, 0.)]) + Z * .040 * flow(y, [(.06, 0.), (.46, 1.), (back, 0.)])
        Q_ = mixP(base, P, a); w = w.lerp(P['w'], a) + (V((.0, .010, .040)) * math.sin(math.pi * a) if y < 0 else away); grip = near1(a, .8) if y < 0 else 1 - mj(y / .22)
    pinned('L', grip); put('L', Q_, w); S_ = [T.page(x) for T, x in on]; i = 1 if on[1][1] > -.6 else 0; ex, ey, side = lines(t); p, bend, skew = S_[i]
    return dict(props={'page': (PROPS['page'].pos, Q(Y, math.pi * (i + p)), (1 + bend, 1 + skew, 1))}, gaze=(k, V((X_ + ex, Y_ + ey, DESK + .01)) if side else V((X_ - .09 + .15 * p, Y_ + .02, DESK + .02 + .05 * math.sin(math.pi * p)))))
main()
