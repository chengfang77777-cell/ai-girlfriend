"""林小满在宿舍里的动作：横着手机打游戏、喝奶茶、抛羽毛球，加上大家都会的那些。
blender -b --python room_xiaoman.py -- <输出目录> [动作,..|person:<存到哪.blend>]"""
import os; HERE = os.path.dirname(os.path.abspath(__file__))
CFG = dict(id='xiaoman', chin_swing=(.08, .0), chin_thumb=(36, 17, 10, 8, -5), model='genki.vrm', seat=.332, desk=.700, window=(1.36, 1.9, 1.6), win_twist=20, win_head=28, home={'R': (-.225, -.268), 'L': (.180, -.285)}, lookdown=(.02, -.45, .70), sip_out=.055, foot='lively', stance={'L': (.100, -.400, 9, 0, .22), 'R': (-.085, -.215, 6, 24, .16)}, style=dict(happy='fists', angry='puff', wave=1.5, energy=1.6, tilt=8))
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

# ---------------- 双手横着拿手机打游戏 ----------------
PHN = {}
def phone_pose(c, tilt, roll=0.):
    '手机中心在 c，屏幕朝她、往后仰 tilt 度。返回朝向：自己的 Z 是屏幕那一面'
    return Q(Y, math.radians(roll)) @ Q(X, math.radians(-(90 - tilt)))
THUMB_ON = TH(38, 48, 20, 18, 10)
def phone_solve():
    if PHN: return
    c = V((.0, -.315, DESK + .185)); q = phone_pose(c, 38); n = q @ Z; ax = q @ X; u = -(q @ Y); torso(3., 9., lean=LEAN + 7, hp=16); print('PHONE n', pv(n), 'u', pv(u))
    for s, g in SG.items():
        side = ax * g; hd = (-side * .52 + u * .74 - n * .26).normalized(); palm = (n + side * -.18); palm = (palm - hd * palm.dot(hd)).normalized(); pole = V((g * .55, .10, -1)); base = c + side * .070 - u * .004; lo, hi = -.03, .05; go = lambda m: R.arm(s, base - palm * m - hd * .066 * KH, hd, palm, pole, curlall(6, 6, 4), THUMB_ON, 1., guard=False); gap = lambda part=None: gap_to(s, PROPS['phone'].sdf, c, q, part)
        for _ in range(10):
            m = (lo + hi) / 2; go(m); lo, hi = (lo, m) if gap(lambda w: (w == 0) | (w >= 4)) > .0012 else (m, hi)
        go(hi); sd = lambda p: float(PROPS['phone'].sdf((p - np.array(c)) @ np.array(q.to_matrix())).min()) if len(p) else 9.; curl = R.wrap(s, sd, THUMB_ON, 1., touch=.0010); aim_ = np.array(c + side * .047 + n * .0088 + u * .002)
        best = grip_thumb(s, curl, 1., sd, tip=lambda p: float(np.linalg.norm(p.mean(0) - aim_)) * 350, seed=(38, 48, 20, 18, 10)); R.fingers(s, curl, 1., best); R.upd(); PHN[s] = dict(w=q.inverted() @ (R.pb[B(s + '_Hand')].head - c), hd=q.inverted() @ hd, palm=q.inverted() @ palm, curl=curl, thumb=best, pole=pole, spread=1.); i = R.info[s]; print('PHN', s, '掌', round(gap(lambda w: w == 0) * 1000, 1), '拇', round(gap(lambda w: (w >= 1) & (w <= 3)) * 1000, 1), '指', [round(gap(R.finger_part(j)) * 1000, 1) for j in range(4)], '腕弯', i['bend'], '拧', i['twist'])
def on_phone(s, c, q, tap=0., off=0.):
    P = PHN[s]; th = tuple((v + V((.10 * off, -.10 * off, .14 * tap * (j + 1) / 2))).normalized() for j, v in enumerate(P['thumb'])); return P_(c + q @ P['w'], q @ P['hd'], q @ P['palm'], P['pole'], P['curl'], th, 1.)
@clip('sit_game', 12.0, busy=(1.2, 10.6))
def game(t, D):
    phone_solve(); P0 = PROPS['phone'].pos; C = V((.0, -.315, DESK + .185)); f = 2 * math.pi; k = track(t, [(.3, 0.), (1.25, 1.), (10.65, 1.), (11.6, 0.)]); up = track(t, [(1.35, 0.), (2.35, 1.), (9.6, 1.), (10.55, 0.)]); on = bump(t, 2.3, 2.8, 8.9, 9.3); win = bump(t, 7.05, 7.35, 8.5, 9.0); tense = bump(t, 4.6, 5.4, 6.7, 7.0)
    dodge = math.sin(f * .38 * (t - 2.4)) * on * (1 - win) + .8 * math.sin(f * .9 * (t - 4.8)) * tense
    torso(t, D, lean=LEAN + 4 * k + 7 * tense - 8 * win, side=3.2 * dodge, twist=1.5 * dodge, hp=2 + 13 * k + 5 * tense - 13 * win, hr=4 * dodge + 3 * win, shL=(3 * tense + 6 * win, 3 * k), shR=(3 * tense + 6 * win, 3 * k), breath=1 - .4 * tense)
    c = P0.lerp(C, up) + V((.012 * dodge, 0, .020 * tense + .055 * win + .012 * math.sin(f * 3.2 * (t - 7.2)) * win)); q = Q().slerp(phone_pose(C, 38 - 4 * tense, 8 * dodge), up)
    for s, g in SG.items():
        fr = 2.7 if s == 'R' else 3.5; tap = max(0, math.sin(f * fr * t + (0 if s == 'R' else 1.3))) * on * (1 - win); off = math.sin(f * .7 * t + g) * on * (1 - win) * (1 if s == 'L' else .5); P = on_phone(s, c, q, tap * .8, off * .6); H = HOME[s]['w']; pinned(s, bump(t, 1.6, 2.3, 9.6, 10.3))
        near = P0 + V((g * .125, .004, .010)); wide = V((g * .030, .010, .012)) * (1 - track(t, [(.95, 0.), (1.3, 1.), (10.6, 1.), (10.95, 0.)])); flatP = P_(P0 + V((g * .112, .066, .040)), V((-g * .42, -.86, -.26)), V((-g * .62, .10, -.78)), POLE[s], curlall(16, 24, 16), side_thumb, 1.)
        X_ = mixP(flatP, P, track(t, [(1.30, 0.), (2.2, 1.), (9.75, 1.), (10.6, 0.)])); X_['w'] = X_['w'] + wide; pose(s, X_, k, H.lerp(X_['w'], k) + V((g * .02, 0, .02)) * math.sin(math.pi * k))
    return dict(props={'phone': (c, q)}, hold={'phone': 'LR'} if .8 < t < 11.1 else {}, gaze=(k * (1 - .7 * win), c), smile=win)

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
