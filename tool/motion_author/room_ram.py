"""拉姆在会客厅：捏着杯耳喝红茶、端详自己的指甲、掌心卷起一圈花瓣（风魔法）、困了直接睡。
blender -b --python room_ram.py -- <输出目录> [动作,..|person:<存到哪.blend>]"""
import os; HERE = os.path.dirname(os.path.abspath(__file__))
CFG = dict(id='ram', lean=4.5, rest=dict(body=dict(lean=24, tilt=4, fwd=.05, hp=-26, hr=-5, side=-2, shL=(-2, 3), shR=(-2, 3)), top='R', gap=.0045, L=(-.245, 62, -.97, -.24, 'fore', 'flat'), R=(.040, -.285, .95, -.25, 'over')), model='ram.vrm', seat=.344, desk=.700, half=.74, window=(-1.1, 2.1, 1.5), window_x=.03, win_twist=16, win_head=24, lookdown=(.0, -.45, .705), chin_x=.030, chin_swing=(.09, .0), think=('L', False), back=(.221, .10, 1.30), stance={'L': (.052, -.300, 4, 0, .04), 'R': (-.052, -.300, 4, 0, .04)}, style=dict(happy='cover', angry='cross', wave=.5, energy=.45, tilt=4))
exec(open(os.path.join(HERE, 'stage.py'), encoding='utf-8').read())
PROPS['cup'] = Prop((-.118, -.472, DESK + .0052), cyl(.055, (.017, 0), (.019, .07), (.0285, .24), (.035, .49), (.0385, .78), (.0425, 1)), Q(Z, math.radians(-63)), shadow=.0, hot=.06); PROPS['petal'] = Prop((-.10, -.36, DESK + .25), None, size=(.01, .01, .01))
HANDLE = V((-.0555, 0, .036))
@clip('sit_chin', 9.0)
def chin(t, D): return chin_clip(t, D, 'L')
@clip('sit_doze', 12.0)
def doze(t, D): return chin_clip(t, D, 'L', fist=True, doze=True)

# ---------------- 捏着杯耳喝红茶：先闻一下，再抿一口，放回碟子里 ----------------
@clip('sit_sip', 9.4, busy=(1.2, 7.7))
def sip(t, D):
    C0 = PROPS['cup'].pos; k = track(t, [(.4, 0.), (1.45, 1.), (7.7, 1.), (8.8, 0.)]); up_ = track(t, [(1.75, 0.), (2.95, 1.), (5.9, 1.), (7.25, 0.)]); mouth_ = track(t, [(3.7, 0.), (4.25, 1.), (4.95, 1.), (5.6, 0.)]); tilt = track(t, [(4.1, 0.), (4.45, 1.), (4.85, 1.), (5.25, 0.)]); smell = bump(t, 3.0, 3.4, 3.6, 3.95); look = track(t, [(.3, 0.), (.8, 1.), (1.7, 1.), (2.4, 0.), (6.1, 0.), (6.6, 1.), (7.6, 1.), (8.3, 0.)])
    torso(t, D, lean=LEAN + 5 * bump(t, .5, 1.3, 1.8, 2.6) + 4 * bump(t, 6.0, 7.0, 7.7, 8.7) - 2 * mouth_, twist=6 * k, hp=2 + 12 * look + 5 * smell - 6 * tilt, hy=-9 * look, hr=3 * bump(t, 5.3, 5.9, 6.4, 7.0), shR=(2 * up_ + 3 * mouth_, 5 * up_), shL=(0, 0))
    M_ = headM(); lip = M_ @ R.MOUTH; tq = Q(X, math.radians(-30 * tilt)); q = tq @ Q(Z, math.radians(-63 + 37 * up_)); near = lip + V((-.012, -.090, -.085 + .018 * smell)); at_lip = lip - (q @ Z) * .052 - (tq @ Y) * .0395 + V((0, -.001, 0)); c = C0.lerp(near.lerp(at_lip, mouth_), up_) + V((0, -.03, .02)) * math.sin(math.pi * up_)
    hp_ = c + q @ HANDLE; opn = 1 - track(t, [(1.28, 0.), (1.62, 1.), (7.42, 1.), (7.85, 0.)]); hd = tq @ nlerp(V((.42, -.86, -.30)), V((.84, -.44, .30)), up_); pm = tq @ nlerp(V((.80, .42, -.42)), V((.45, .84, -.22)), up_)
    P = pinch_at('R', hp_, hd, pm, 'ear', V((-.9, .1, -1)), mixc(PINCH['ear']['curl'], curlall(20, 24, 14, .05), opn), mixt(PINCH['ear']['thumb'], relax, opn * .7)); P['w'] = P['w'] + V((-.018, .030, .022)) * (1 - track(t, [(1.05, 0.), (1.60, 1.), (7.40, 1.), (7.90, 0.)]))
    pinned('R', bump(t, 1.10, 1.40, 7.7, 8.0)); pose('R', P, k, HOME['R']['w'].lerp(P['w'], k) + V((-.05, .02, .05)) * math.sin(math.pi * k)); home('L'); held = 1.65 < t < 7.35
    return dict(props={'cup': (c if held else C0, q if held else PROPS['cup'].q)}, hold={'cup': 'R'} if .9 < t < 8.4 else {}, gaze=(look, C0), smile=.5 * bump(t, 5.2, 5.8, 6.8, 7.6), open=.14 * bump(t, 3.8, 4.1, 4.2, 4.4), purse=.38 * bump(t, 3.95, 4.3, 4.85, 5.2), close=.8 * bump(t, 3.1, 3.4, 3.6, 3.9) + .5 * bump(t, 4.3, 4.5, 4.8, 5.1))

# ---------------- 抬起手看指甲：正面看看、翻过来看看，满意 ----------------
@clip('sit_nails', 8.4, busy=(.8, 6.6))
def nails(t, D):
    k = track(t, [(.3, 0.), (1.5, 1.), (6.3, 1.), (7.6, 0.)]); f = track(t, [(3.2, 0.), (3.9, 1.), (5.4, 1.), (6.0, 0.)]); wv = math.sin(2 * math.pi * .9 * (t - 1.6)) * bump(t, 1.7, 2.1, 2.8, 3.2)
    torso(t, D, lean=LEAN - 3 * k, twist=5 * k, hp=2 + 7 * k, hy=-6 * k, hr=5 * k - 7 * f, side=2 * k, shR=(3 * k, 3 * k)); sh = R.pb[B('R_UpperArm')].head; w = sh + V((-.045, -.275, -.030))
    P = P_(w, nlerp(V((.30, -.18, .94)), V((.42, -.30, .86)), f), nlerp(V((.12, -1, -.10)), V((.05, .95, .30)), f) if f < .02 or f > .98 else nlerp(nlerp(V((.12, -1, -.10)), V((1, -.05, -.3)), min(1, f * 2)), V((.05, .95, .30)), max(0, f * 2 - 1)), V((-.8, .1, -1)), mixc({'Index': (10 + 4 * wv, 14, 9), 'Middle': (13, 16, 10), 'Ring': (17 - 4 * wv, 20, 12), 'Little': (20 - 6 * wv, 22, 13)}, {'Index': (42, 48, 22), 'Middle': (44, 50, 24), 'Ring': (46, 52, 25), 'Little': (48, 54, 26)}, f), mixt(TH(32, 6, 12, 8), TH(34, 34, 22, 16, 5), f), 3. - 2 * f)
    pose('R', P, k, HOME['R']['w'].lerp(w, k) + V((-.04, -.05, .01)) * math.sin(math.pi * k)); home('L'); tip = R.pb[B('R_Middle3')].tail; return dict(gaze=(k, V(tip)), smile=.6 * bump(t, 5.0, 5.6, 6.6, 7.4))

# ---------------- 风魔法：摊开手，花瓣在掌心上打着转升起来，再散掉 ----------------
@clip('sit_wind', 9.6, busy=(.8, 7.9))
def wind(t, D):
    k = track(t, [(.3, 0.), (1.6, 1.), (7.7, 1.), (9.0, 0.)]); g = track(t, [(1.9, 0.), (3.1, 1.), (6.6, 1.), (7.5, 0.)]); lift = bump(t, 4.2, 5.2, 5.9, 6.8); fl = math.sin(2 * math.pi * .55 * (t - 2)) * g
    torso(t, D, lean=LEAN - 2 * k, twist=5 * k, hp=2 + 8 * k - 9 * lift, hy=-10 * k, hr=5 * k, shR=(2 * k, 4 * k)); H = HOME['R']; w = V((-.215, -.300, DESK + .125 + .006 * fl + .014 * lift)); P = P_(w, V((.42, -.88, .16)), V((-.06, .10, 1)), V((-.85, .2, -1)), {f: (a + 5 * fl * i / 3, b, c) for i, (f, (a, b, c)) in enumerate(curlall(14, 18, 11).items())}, open_thumb, 3.); mid = V((.95, -.10, .05)).normalized()          # 小臂往外转成手心朝上，中间手心朝里
    X_ = mixP(H, P, k); X_['palm'] = nlerp(H['palm'], mid, min(1, k * 2)) if k < .5 else nlerp(mid, P['palm'], k * 2 - 1); put('R', X_); home('L')
    c = w + V((.42, -.88, .16)).normalized() * .078 * KH + Z * (.105 + .055 * lift); s = max(.01, g * (1 + .25 * lift)); return dict(props={'petal': (c if g > 0 else PROPS['petal'].pos, Q(Z, -2 * math.pi * round(D * .45) / D * t), (s, s, s))}, gaze=(k, c), smile=.7 * bump(t, 3.0, 4.2, 6.6, 7.6))
main()
