"""林小满在宿舍里的动作：横着手机打游戏、喝奶茶、抛羽毛球，加上大家都会的那些。
blender -b --python room_xiaoman.py -- <输出目录> [动作,..|person:<存到哪.blend>]"""
import os; HERE = os.path.dirname(os.path.abspath(__file__))
CFG = dict(id='xiaoman', lean=8.5, rest=dict(L=(.262, -.246, .42, -.90, 'flat'), R=(-.246, -.240, -.10, -.99, 'flat')), chin_swing=(.08, .0), chin_thumb=(36, 17, 10, 8, -5), model='genki.vrm', seat=.332, desk=.700, window=(1.36, 1.9, 1.6), win_twist=20, win_head=28, home={'R': (-.225, -.268), 'L': (.180, -.285)}, lookdown=(.02, -.45, .70), sip_out=.055, foot='lively', stance={'L': (.100, -.400, 9, 0, .22), 'R': (-.085, -.215, 6, 24, .16)}, style=dict(happy='fists', angry='puff', wave=1.5, energy=1.6, tilt=8))
exec(open(os.path.join(HERE, 'stage.py'), encoding='utf-8').read())
CUP_H = .125; STRAW = (.006, .010, .192)
PROPS['cup'] = Prop((-.150, -.474, DESK), cyl(CUP_H, (.029, 0), (.0405, .97), (.0430, 1)), shadow=.13)
PROPS['phone'] = Prop((.085, -.455, DESK + .0018), boxd(.156, .077, .0088, (0, 0, .0044)), shadow=.17, tol=.005)
PROPS['shuttle'] = Prop((-.335, -.395, DESK), cyl(.090, (.0335, 0), (.0135, .70), (.0135, .85), (.006, 1)), shadow=.09, tol=.006)
G = Grip('cup', .062)

@clip('sit_sip', 8.6, busy=(1.3, 6.2))
def sip(t, D): return sip_clip(t, D, G, tilt=22, straw=STRAW)
@clip('sit_chin', 9.0)
def chin(t, D): return chin_clip(t, D, 'L', both=True)

# ---------------- 横着手机打游戏：左手捏起一边，右手接住，四指横扣在背后、拇指在屏幕上 ----------------
PHN = {}; PC = V((0, -.365, DESK + .140))
def phone_pose(tilt, roll=0.):
    '屏幕朝她、往后仰 tilt 度时的朝向：自己的 Z 是屏幕那一面，X 是长边'
    return Q(Y, math.radians(roll)) @ Q(X, math.radians(-(90 - tilt)))
def on_phone(P, c, q): return dict(P, w=c + q @ P['w'], hd=q @ P['hd'], palm=q @ P['palm'])
def phone_grip(s, c, q):
    '''握实：手指从侧面绕到背后。方向都按手机说（往外, 往上, 朝她）。
    先把手从外面往里推到掌根快碰上短边，再把四指收到贴住背面，最后找拇指在屏幕上的两个位置：歇着、往里够'''
    g = SG[s]; W = lambda a: q @ V((a[0] * g, -a[1], a[2])); hd = W((-.60, .50, -.60)).normalized(); palm = W((-.65, 0, .70)); palm = (palm - hd * palm.dot(hd)).normalized(); pole = V((g * .75, .35, -.9)); seed = (38, 48, 20, 18, 10); M_ = np.array(q.to_matrix()); sd = lambda p: PROPS['phone'].sdf((p - np.array(c)) @ M_); near = lambda p: float(sd(p).min()) if len(p) else 9.; c0 = curlall(10, 10, 6)
    def place(a):
        at = c + W((.078 + a, 0, -.016)); w = at - hd * .09
        for _ in range(2): R.arm(s, w, hd, palm, pole, c0, TH(*seed), 1., guard=False); w = w + at - R.pb[B(s + '_Middle1')].head
    lo, hi = -.02, .05
    for _ in range(10): m = (lo + hi) / 2; place(m); p, k = R.hand_pts(s, c0, TH(*seed), 1.); lo, hi = (lo, m) if near(p[(k == 0) | (k == 4) | (k == 7)]) > .0008 else (m, hi)
    place(hi); curl = R.wrap(s, near, TH(*seed), 1., touch=.0008); ths = []
    for x, y, off in ((.050, -.008, 0.), (.041, .006, 0.)):
        to = np.array(c + W((x, y, .0096 + off / 1000))); th, (v, sq) = grip_thumb(s, curl, 1., near, tip=lambda p: float(np.linalg.norm(p.mean(0) - to)) * 260, seed=seed, off=off, last=ths[0] if ths else None, n=420, full=True); seed = tuple(sq); ths.append(th)
    def raised(k):          # 往哪边算抬起来：手掌坐标里离开屏幕的方向
        n = basis(hd, palm).transposed() @ W((0, 0, 1)); n.y *= k; th = lift(ths[0], n, 1.); R.fingers(s, curl, 1., th); R.upd(); p, j = R.hand_pts(s, curl, th, 1.); return near(p[(j == 2) | (j == 3)]), n
    a, b = raised(1), raised(-1); up = max((a, b), key=lambda x: x[0])[1]; print('抬指', s, round(a[0] * 1000, 1), round(b[0] * 1000, 1))
    R.fingers(s, curl, 1., ths[0]); R.upd(); p, k = R.hand_pts(s, curl, ths[0], 1.); i = R.info[s]; print('PHN', s, '掌', round(near(p[k == 0]) * 1000, 1), '拇', round(near(p[(k >= 1) & (k <= 3)]) * 1000, 1), '指', [round(near(p[R.finger_part(j)(k)]) * 1000, 1) for j in range(4)], '腕弯', i['bend'], '拧', i['twist'], '袖离桌', round(R.desk_gap(s, True) * 1000, 1))
    u = q.inverted(); return dict(w=u @ (R.pb[B(s + '_Hand')].head - c), hd=u @ hd, palm=u @ palm, pole=pole, curl=curl, thumb=ths[0], ths=ths, up=up, spread=1.)
def phone_edge(c, q):
    '左手捏住短边：拇指在上，食指在边上托着，别的手指跟着弯在外面'
    cu = dict(Index=(40, 34, 14), Middle=(42, 36, 16), Ring=(40, 38, 20), Little=(36, 38, 22)); PINCH['edge'] = dict(curl=cu, thumb=pinch_thumb(cu, 1., .0095), thick=.0095); pinch_off('L', 'edge'); R.upd(); e = V(basis(V((0, -1, 0)), V((0, 0, -1))).transposed() @ (R.pad('L', 'Thumb') - R.pad('L', 'Index'))).normalized()
    W = lambda a: q @ V((a[0], -a[1], a[2])); hd = W((-.35, .75, -.50)).normalized(); n_ = W((-.5, 0, .85)); n_ = (n_ - hd * n_.dot(hd)).normalized(); palm = max((Q(hd, k * math.atan2(e.z, e.y)) @ n_ for k in (1, -1)), key=lambda p: (basis(hd, p) @ e).dot(n_)); P = pinch_at('L', c + W((.0775, 0, .0044)), hd, palm, 'edge', V((.85, .30, -.6))); u = q.inverted()
    return dict(P, w=u @ (P['w'] - c), hd=u @ P['hd'], palm=u @ P['palm'])
def tipped(a):
    '手机平躺着、左边翘起 a 度：右边那条棱不离开桌面'
    q = Q(Y, -math.radians(a)); e = V((-.078, 0, 0)); return PROPS['phone'].pos + e - q @ e, q
def phone_solve():
    if PHN: return
    torso(3., 9., lean=LEAN + 5, hp=11); q = phone_pose(34)
    for s in 'LR': PHN[s] = phone_grip(s, PC, q)
    PHN['edge'] = phone_edge(*tipped(9))
def lift(th, n, a):
    '拇指在现在的姿势上整根抬起来一点，关节弯法不变'
    return tuple((d + n * .12 * a).normalized() for d in th)
def taps(t, hits, w=.25):
    '按一下：拇指抬起来、落下去。hits 是落下的时刻'
    return max([0.] + [bump(t, h - w, h - w * .5, h - w * .45, h) for h in hits])
HITS = [3.05, 3.42, 3.95, 4.24, 4.80, 5.08, 5.34, 5.62, 5.98, 6.24, 6.50, 6.92]          # 有快有慢，紧张的时候连着按
@clip('sit_game', 12.0, busy=(1.1, 10.9))
def game(t, D):
    phone_solve(); f = 2 * math.pi; on = bump(t, 2.8, 3.3, 7.0, 7.3); win = flow(t, [(7.05, 0.), (7.55, 1.), (8.5, .9), (9.2, 0.)], .06); tense = flow(t, [(4.3, 0.), (5.1, 1.), (6.7, 1.), (7.2, 0.)], .06)
    sway = (.55 * math.sin(f * .31 * t + .4) + .45 * math.sin(f * .53 * t + 2.1)) * on; dodge = flow(t, [(5.30, 0.), (5.58, 1.), (5.92, -.55), (6.35, 0.)], .05) + .35 * sway          # 平时只是跟着微微晃，躲那一下才歪身子
    k = flow(t, [(.3, 0.), (1.5, 1.), (10.4, 1.), (11.7, 0.)], .06); far = flow(t, [(.35, 0.), (1.1, 1.), (1.6, .8), (2.4, 0.)], .05) + flow(t, [(9.7, 0.), (10.7, 1.), (11.0, .9), (11.7, 0.)], .05)          # 去够桌上的手机
    torso(t, D, lean=LEAN + 3 * k + 4 * far + 4.5 * tense - 6 * win, side=2.2 * dodge - 2.0 * far, twist=1.2 * dodge - 5 * far, hp=2 + 9 * k + 3 * tense - 8 * win, hy=5 * far, hr=2.4 * dodge + 5 * win, shL=(2.5 * tense + 3 * far, 2 * k + 3 * far), shR=(2.5 * tense + 2 * win, 2 * k), breath=1 - .4 * tense + .5 * win)
    # 手机：左边先翘起来，离开桌面以后才转成竖的，拿到身前；放回去倒着来
    a = 12 * (flow(t, [(1.14, 0.), (1.42, 1.)]) - flow(t, [(10.62, 0.), (10.92, 1.)])); up = flow(t, [(1.30, 0.), (2.42, 1.), (9.55, 1.), (10.74, 0.)], .05); turn = flow(t, [(1.48, 0.), (2.50, 1.), (9.45, 1.), (10.50, 0.)], .05); c0, q0 = tipped(a)
    c = c0.lerp(PC, up) + Z * .022 * math.sin(math.pi * up) + V((.006 * dodge, -.004 * win, .010 * tense - .012 * win + .005 * math.sin(f * 2.6 * (t - 7.5)) * bump(t, 7.5, 7.7, 8.1, 8.5))); q = q0.slerp(phone_pose(34 - 3 * tense + 5 * win, 6.5 * dodge), turn)
    # 左手：捏着边拿起来，等右手接住了再往里滑、握实；放下之前先退回来捏着边
    firm = flow(t, [(2.46, 0.), (2.94, 1.), (9.05, 1.), (9.48, 0.)], .04); loose = math.sin(math.pi * firm); L = on_phone(mixP(PHN['edge'], PHN['L'], firm), c, q); L['w'] = L['w'] + (q @ V((.006, 0, -.009))) * loose; L['curl'] = curl_add(L['curl'], [-15 * loose] * 4)
    reach = flow(t, [(.32, 0.), (1.16, 1.), (10.90, 1.), (11.72, 0.)], .045); open_ = 1 - bump(t, .95, 1.16, 10.92, 11.10); L['curl'] = curl_add(L['curl'], [-12 * open_] * 4); stick = .5 + .5 * math.sin(f * .62 * t + 1.3 * math.sin(f * .23 * t)); A_, B_ = PHN['L']['ths']; L['thumb'] = mixt(mixt(L['thumb'], TH(40, 6, 8, 6, 0), .6 * open_), mixt(A_, B_, stick * on), firm)
    w = HOME['L']['w'].lerp(L['w'], reach) + Z * .040 * math.sin(math.pi * reach) + V((.016, 0, .010)) * open_ * mj(reach / .6); pinned('L', bump(t, 1.0, 1.16, 10.92, 11.1)); put('L', mixP(HOME['L'], L, reach), w)
    # 右手：手机快到身前时从外侧迎上去，张着手扣住
    got = flow(t, [(1.55, 0.), (2.46, 1.), (9.55, 1.), (10.55, 0.)], .045); ajar = 1 - bump(t, 2.18, 2.46, 9.55, 9.80); R_ = on_phone(PHN['R'], c, q); R_['curl'] = curl_add(R_['curl'], [-16 * ajar] * 4); A_, B_ = PHN['R']['ths']; hit = taps(t, HITS) * (1 - win); R_['thumb'] = mixt(lift(mixt(A_, B_, (.5 + .5 * math.sin(f * .41 * t)) * on), PHN['R']['up'], hit), TH(44, 14, 10, 8, 0), 1 - bump(t, 2.14, 2.80, 9.25, 9.80))
    w = HOME['R']['w'].lerp(R_['w'], got) + (q @ V((-.030, 0, -.014))) * ajar * mj(got / .5) + V((-.010, .02, .030)) * math.sin(math.pi * got); pinned('R', 1 - ajar); put('R', mixP(HOME['R'], R_, got), w)
    return dict(props={'phone': (c, q)}, hold={'phone': 'LR' if 2.1 < t < 9.9 else 'L'} if .8 < t < 11.2 else {}, gaze=(track(t, [(.2, 0.), (.6, 1.), (10.9, 1.), (11.5, 0.)]) * (1 - .75 * win), c), smile=win)

# ---------------- 捏起羽毛球，往上一抛，接住 ----------------
CORK = .076; pinch_kind('cork', .0265, Index=(30, 34, 14), Middle=(33, 36, 15), Ring=(34, 38, 18), Little=(30, 34, 17))
@clip('sit_shuttle', 8.0, busy=(1.2, 6.5))
def shuttle(t, D):
    P0 = PROPS['shuttle'].pos; g_ = 9.8 * .42; f = 2 * math.pi          # 重力调小一点，看得清
    k = track(t, [(.3, 0.), (1.2, 1.), (6.75, 1.), (7.7, 0.)]); look = track(t, [(.2, 0.), (.7, 1.), (6.7, 1.), (7.3, 0.)]); T1, T2, T3, T4 = 2.75, 3.50, 4.35, 5.10; spin = bump(t, 1.9, 2.1, 2.5, 2.7)
    C = V((-.215, -.385, DESK + .235)); lift = track(t, [(1.35, 0.), (2.1, 1.), (5.55, 1.), (6.35, 0.)]); w0 = P0 + Z * CORK; grab = w0.lerp(C, lift) + V((0, -.02, .02)) * math.sin(math.pi * lift)
    flying = None
    for a, b in ((T1, T2), (T3, T4)):
        grab = grab + Z * (-.035 * bump(t, a - .45, a - .18, a - .17, a) + .050 * bump(t, a - .08, a + .06, a + .14, a + .42) - .030 * bump(t, b - .06, b + .10, b + .12, b + .40))
        if a < t < b: flying = (a, b)
    fly = bump(t, T1 + .02, T1 + .28, T2 - .30, T2 - .04) + bump(t, T3 + .02, T3 + .28, T4 - .30, T4 - .04); opn = bump(t, T1 - .06, T1 + .06, T2 - .10, T2 + .03) + bump(t, T3 - .06, T3 + .06, T4 - .10, T4 + .03) + (1 - track(t, [(1.02, 0.), (1.32, 1.), (6.38, 1.), (6.62, 0.)]))
    torso(t, D, lean=LEAN + 3 * k - 3 * fly, twist=4 * k, hp=2 + 7 * look * (1 - fly) - 12 * fly, hy=-9 * look, hr=-2 * look + 4 * fly, shR=(2 * k + 3 * fly, 4 * k))
    # 手：先从上面捏住球头，拿起来以后手心朝她、球头朝下
    turn = track(t, [(1.5, 0.), (2.1, 1.), (5.6, 1.), (6.25, 0.)]); hd = nlerp(V((-.10, -.92, -.36)), V((.32, -.78, .45)), turn); pm = nlerp(V((.35, .22, -.90)), V((.42, .66, .62)), turn); cu = mixc(PINCH['cork']['curl'], curlall(9, 14, 9, .05), min(1, opn)); th = mixt(PINCH['cork']['thumb'], TH(38, 24, 10, 8, 0), min(1, opn))
    q = (basis(hd, pm) @ basis(V((-.10, -.92, -.36)), V((.35, .22, -.90))).transposed()).to_quaternion(); fd = basis(hd, pm) @ nlerp(basis(V((-.10, -.92, -.36)), V((.35, .22, -.90))).transposed() @ -Z, basis(V((.32, -.78, .45)), V((.42, .66, .62))).transposed() @ Z, turn); q = (q @ -Z).rotation_difference(fd) @ q @ Q(Z, f * 2 * mj((t - 1.95) / .8)); P = pinch_at('R', grab, hd, pm, 'cork', V((-.75, .15, -1)), cu, th); clear = V((0, .0, .045)) * (1 - track(t, [(.95, 0.), (1.30, 1.), (6.40, 1.), (6.75, 0.)])); P['w'] = P['w'] + clear; pinned('R', bump(t, 1.2, 1.45, 6.25, 6.6)); pose('R', P, k, HOME['R']['w'].lerp(P['w'], k) + V((-.02, .0, .04)) * math.sin(math.pi * k)); home('L')
    head = grab; q_ = q
    if flying:
        a, b = flying; u = t - a; d = b - a; head = grab.lerp(grab, 1) + Z * 0; z0 = C.z; head = V((grab.x, grab.y, z0 + .5 * g_ * u * (d - u) + (0.05 * (1 - u / d) if u < .06 else 0))); v = .5 - u / d; flip = track(t, [(a + d * .34, 0.), (a + d * .66, 1.)]); q_ = q
    p = head - (q_ @ Z) * CORK; p = p if lift > .001 or flying else P0; return dict(props={'shuttle': (p, q_)}, hold={'shuttle': 'R'} if .8 < t < 7.1 else {}, gaze=(look, head), smile=bump(t, 4.0, 4.6, 6.2, 6.9))
main()
