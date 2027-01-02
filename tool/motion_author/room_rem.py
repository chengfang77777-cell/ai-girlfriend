"""蕾姆站在厨房木台后面：揉面、打奶油、喝红茶、想心事。
blender -b --python room_rem.py -- <输出目录> [动作,..|person:<存到哪.blend>]
动作文件还叫 sit_*：页面按这个前缀认“房间里的动作”。"""
import os; HERE = os.path.dirname(os.path.abspath(__file__))
CFG = dict(id='rem', rest=dict(top='R', gap=.0015, L=(.066, -.165, -.86, .02, 'front', 1.050, -.50), R=(-.062, -.190, .88, .02, 'front', 1.046, -.46)), model='rem.vrm', seat=-.0062, stand=True, desk=.950, half=.90, lean=9., window=(-1.0, 2.0, 1.75), window_x=.02, win_twist=22, win_head=34, sip_soft=.004, sad_y=.090, lookdown=(.0, -.42, .955), home={'R': (-.232, -.268), 'L': (.232, -.268)}, home_hd={'R': (.16, -.985, .08), 'L': (-.16, -.985, .08)}, floor=.0102, stance={'L': (.072, .022, 7, 0, .08), 'R': (-.072, .042, 7, 0, .08)}, style=dict(happy='clasp', angry='puff', wave=.9, energy=1.0, tilt=9))
exec(open(os.path.join(HERE, 'stage.py'), encoding='utf-8').read())
PROPS['cup'] = Prop((.150, -.480, DESK + .003), cyl(.090, (.0305, 0), (.0355, .33), (.0370, 1)), shadow=.13, hot=.08)
DO = V((0, -.415, DESK + .0095)); PROPS['dough'] = Prop(DO, None, shadow=.17, size=(1, 1, 1)); BOWL = V((-.330, -.480, DESK)); W_AX = V((-.36, .40, .84)).normalized(); W_TIP = BOWL + V((.020, -.024, .040)); PROPS['whisk'] = Prop(W_TIP, None, aim(W_AX)); HOOP = V((.322, -.470, DESK + .0052)); PROPS['hoop'] = Prop(HOOP, None, Q(Z, .45), shadow=.13); PROPS['needle'] = Prop(HOOP + V((-.020, -.028, .0036)), None, aim((.86, .48, .035)))
G = Grip('cup', .046, hd=(-.05, -1., 0), side='L')
@clip('sit_sip', 8.6, busy=(1.3, 6.2))
def sip(t, D): return sip_clip(t, D, G)

# ---------------- 揉面：两只手掌根交替往前推、折回来，面团跟着变形 ----------------
def rest_on(side, P, top, tries=3):
    '整只手贴到面团上：手的网格里最低的地方刚好碰到面团表面'
    for _ in range(tries):
        put(side, P, guard=False); R.upd(); p, _p = R.hand(side); d = np.hypot((p[:, 0] - top[0]) / top[2], (p[:, 1] - top[1]) / top[3]); k = d < 1.02; surf = np.where(k, DESK + .0095 + top[4] * (.36 + .64 * np.sqrt(np.clip(1 - d ** 2, 0, 1))), DESK + .0105); g = float((p[:, 2] - surf).min()); P['w'] = P['w'] + Z * (.0012 - g)
        if abs(g - .0012) < .0006: break
    put(side, P, guard=False)
@clip('sit_knead', 12.0, busy=(.9, 10.4))
def knead(t, D):
    k = track(t, [(.3, 0.), (1.4, 1.), (10.5, 1.), (11.6, 0.)]); on = bump(t, 1.3, 1.9, 9.9, 10.5); f = 2 * math.pi * .62 * (t - 1.6); s = math.sin(f) * on; press = max(0, s) ** 1.2; look = bump(t, 6.1, 6.5, 7.4, 7.9)
    torso(t, D, lean=LEAN + 5 * k + 4.5 * press, twist=2.5 * math.sin(f * .5) * on, hp=2 + 15 * k + 2 * press - 13 * look, hy=-4 * look, hr=6 * look, shL=(1.5 * k - 2 * press, 6 * k + 3 * press), shR=(1.5 * k - 2 * press, 6 * k + 3 * press), breath=1 - .6 * k)
    sx, sy, sz = 1 + .07 * press - .04 * max(0, -s), 1 + .26 * press - .06 * max(0, -s), 1 - .24 * press + .10 * max(0, -s); c = DO + V((0, -.016 * press, 0)); a = .5 * math.sin(f * .5) * on * .35; top = (c.x, c.y, .066 * sx, .066 * sy, .052 * sz)
    for S, g in SG.items():
        pinned(S, near1(k) * .85); fold = max(0, -s); w = V((g * (.066 + .003 * press), c.y + .070 - .030 * s + .010 * fold, DESK + .085)); P = P_(w, V((-g * .10, -.97, -.16 + .10 * press)), V((-g * .20, -.05, -1)), V((g * 1., .15, -.7)), curlall(14 + 16 * fold, 18 + 18 * fold, 10 + 8 * fold, .05), mixt(TH(20, 10, 12, 12), TH(20, 22, 20, 16), fold), 1.5)
        if k > .98: rest_on(S, P, top)
        else:
            rest_on(S, P, top); H = HOME[S]['w']; pose(S, P, k, H.lerp(P['w'], k) + Z * .055 * math.sin(math.pi * k))
    return dict(props={'dough': (c, Q(Z, a), (sx, sy, sz))}, gaze=(k * (1 - look), c), smile=.7 * bump(t, 6.2, 6.8, 8.4, 9.4))

# ---------------- 打奶油：右手拿打蛋器在碗里画圈，左手扶着碗沿 ----------------
@clip('sit_stir', 11.0, busy=(1.2, 9.3))
def stir(t, D):
    k = track(t, [(.4, 0.), (1.5, 1.), (9.4, 1.), (10.6, 0.)]); on = bump(t, 1.9, 2.5, 8.4, 9.0); lift = bump(t, 6.0, 6.4, 6.9, 7.3); f = 2 * math.pi * 1.45 * (t - 1.9); look = bump(t, 3.9, 4.3, 5.1, 5.6); go = on * (1 - lift)
    torso(t, D, lean=LEAN + 13 * k, twist=-15 * k + 1.1 * math.sin(f) * go, side=-3 * k + 1.0 * math.cos(f) * go, hp=2 + 13 * k - 10 * look, hy=(-13 + 11 * look) * k, hr=5 * look - 3 * k, shR=(2 * k, 3 * k), shL=(0, 13 * k), breath=1 - .4 * k)
    c = BOWL + V((.036 * math.cos(f), .036 * math.sin(f), .036)); tip = W_TIP.lerp(c, go) + Z * .085 * lift + V((.02, .02, 0)) * lift; ax = nlerp(W_AX, V((.02 + .06 * math.cos(f), .78 + .06 * math.sin(f), .60)), on); q = aim(ax); grip = tip + ax * .186; opn = 1 - track(t, [(1.25, 0.), (1.6, 1.), (9.35, 1.), (9.7, 0.)])
    hd = nlerp(V((-.10, -.88, -.42)), V((.24, -.90, -.24)), on); P = pinch_at('R', grip, hd, V((.72, .20, -.62)), 'pen', V((-.95, .15, -.8)), mixc(PINCH['pen']['curl'], curlall(24, 28, 16), opn), mixt(PINCH['pen']['thumb'], relax, opn * .7)); P['w'] = P['w'] + V((-.012, .030, .030)) * (1 - track(t, [(1.05, 0.), (1.5, 1.), (9.45, 1.), (9.95, 0.)]))
    pinned('R', bump(t, 1.3, 1.6, 9.3, 9.7)); pinned('L', bump(t, 1.4, 1.8, 9.0, 9.4)); pose('R', P, k, HOME['R']['w'].lerp(P['w'], k) + V((-.02, .04, .06)) * math.sin(math.pi * k)); kl = track(t, [(.8, 0.), (1.8, 1.), (9.0, 1.), (10.2, 0.)]); rim = BOWL + V((.0985, .026, .097)); L_ = pinch_at('L', rim, V((-.78, -.52, -.34)), V((-.42, .50, -.76)), 'light', V((.9, .1, -.9))); pose('L', L_, kl, HOME['L']['w'].lerp(L_['w'], kl) + V((0, .03, .05)) * math.sin(math.pi * kl))
    return dict(props={'whisk': (tip, q)}, gaze=(k * (1 - look), BOWL + Z * .06), smile=.6 * look)

# ---------------- 想心事：十指合着贴在脸边，歪着头闭眼笑 ----------------
@clip('sit_dream', 8.6, busy=(.6, 6.9))
def dream(t, D):
    k = track(t, [(.3, 0.), (1.5, 1.), (6.7, 1.), (8.0, 0.)]); s = math.sin(2 * math.pi * .42 * (t - 1.5)) * bump(t, 1.5, 2.2, 6.0, 6.7)
    torso(t, D, lean=LEAN - 6 * k, side=4 * s, twist=-4 * k, hp=2 - 1 * k, hr=(15 + 2 * s) * k, hy=-3 * k, shL=(6 * k, 3 * k), shR=(6 * k, 5 * k), breath=1 - .4 * k); Rm = chestM().to_3x3(); M_ = headM(); c = M_ @ (R.CHIN + V((.060, -.124, -.030)))
    mk = lambda x: {S: P_(c + Rm @ V((g * (.0265 + x), -.012, -.088 * KH)), Rm @ V((-g * .05, -.10, .99)), Rm @ V((-g, 0, -.02)), V((g * .75, -.25, -1)), curlall(5, 7, 4), pray_thumb, .8) for S, g in SG.items()}
    for S, P in mk(apart('dream', mk)).items():
        g = SG[S]; w = P['w']; pinned(S, near1(k, .6)); H = HOME[S]['w']; pose(S, P, k, H.lerp(w, k) + V((g * .04, -.06, .0)) * math.sin(math.pi * k))
    return dict(smile=k, close=bump(t, 1.8, 2.5, 5.6, 6.2))
main()
