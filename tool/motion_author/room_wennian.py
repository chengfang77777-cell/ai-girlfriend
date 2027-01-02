"""温念在小房间里：吃小熊饼干、给多肉浇水、捧热牛奶、困了打瞌睡。
blender -b --python room_wennian.py -- <输出目录> [动作,..|person:<存到哪.blend>]"""
import os; HERE = os.path.dirname(os.path.abspath(__file__))
CFG = dict(id='wennian', chin_rest=(-.240, 65), chin_up=.13, chin_side=-4, chin_low=-7, chin_er=.066, chin_lean=(16., 21., 26., 31., 36., 41.), back_off='R', rest=dict(body=dict(lean=9, tilt=8, fwd=.045, hp=-15, hr=9, shL=(-2, -1), shR=(-2, -1)), L=(.195, -.325, -.20, -.98, 'flat'), R=(-.242, -.295, .03, -1, 'flat')), chin_swing=(.09, .0), model='iyashi.vrm', seat=.346, desk=.700, window=(-1.0, 1.9, 1.5), window_x=.03, win_twist=22, lookdown=(.03, -.45, .705), cuff=.010, clasp=.120, grip_back=.066, home={'R': (-.240, -.266), 'L': (.185, -.285)}, think=('L', True), edge_w=9000, chin_h=((.04, .52, .85), (.12, .60, .79), (.10, .42, .90)), cross=(.052, .045), foot='lively', sip_reach=16, stance={'L': (.092, -.330, -13, 0, .02), 'R': (-.092, -.310, -13, 0, .02)}, style=dict(happy='clasp', angry='puff', wave=1.25, energy=1.2, tilt=11))
exec(open(os.path.join(HERE, 'stage.py'), encoding='utf-8').read())
PROPS['cup'] = Prop((-.160, -.468, DESK + .003), cyl(.088, (.0345, 0), (.0370, .5), (.0345, 1)), shadow=.13, hot=.08)
CK = V((.026, -.458, DESK + .0185 + .0008)); PROPS['cookie'] = Prop(CK, None, Q(Z, -.1))
CANQ = Q(Z, math.radians(-50)); PROPS['can'] = Prop((.300, -.400, DESK + .0012), cyl(.069, (.031, 0), (.031, .95), (.0285, 1)), CANQ, shadow=.10); PROPS['water'] = Prop((.300, -.400, DESK + .03), None, size=(.01, .01, .01))
G = Grip('cup', .034); W_ = Grip('can', .040, hd=(-.05, -1., 0), side='L', wide=(.080, .065, .058))
@clip('sit_sip', 8.6, busy=(1.3, 6.2))
def sip(t, D): return sip_clip(t, D, G, tilt=27)
@clip('sit_chin', 9.0)
def chin(t, D): return chin_clip(t, D, 'L', both=True)
@clip('sit_doze', 12.0)
def doze(t, D): return chin_clip(t, D, 'L', fist=True, doze=True)


# ---------------- 捏起一块小熊饼干，咬两口，心满意足 ----------------
@clip('sit_cookie', 9.6, busy=(1.2, 7.8))
def cookie(t, D):
    k = track(t, [(.3, 0.), (1.25, 1.), (7.75, 1.), (8.9, 0.)]); up_ = track(t, [(1.55, 0.), (2.75, 1.), (6.0, 1.), (7.2, 0.)]); b1, b2 = bump(t, 2.8, 3.05, 3.2, 3.5), bump(t, 4.5, 4.75, 4.9, 5.2); chew = (math.sin(2 * math.pi * 1.6 * t)) * (bump(t, 3.4, 3.7, 4.2, 4.5) + bump(t, 5.1, 5.4, 6.6, 7.2)); joy = bump(t, 5.2, 5.8, 7.0, 7.8); look = track(t, [(.2, 0.), (.7, 1.), (1.6, 1.), (2.4, .0), (6.1, 0.), (6.6, 1.), (7.6, 1.), (8.2, 0.)])
    torso(t, D, lean=LEAN + 13 * bump(t, .3, 1.15, 1.75, 2.7) + 13 * bump(t, 6.1, 7.1, 7.7, 8.8) + 1.5 * (b1 + b2), twist=3 * k, side=2.5 * joy * math.sin(2 * math.pi * .9 * (t - 5.4)), hp=2 + 13 * look + 5 * (b1 + b2) + .9 * chew - 3 * joy, hy=2 * look, hr=9 * joy, shR=(2 * up_ + 4 * joy, 6 * k), shL=(4 * joy, 0))
    # 等着的时候饼干竖着、脸朝外；送到嘴边时往里斜，手托在下面、不挡嘴，一只耳朵伸进嘴里，咬完再拿开。先咬她左边那只，再咬右边那只
    M_ = headM(); Rm = M_.to_3x3(); near_ = max(bump(t, 2.3, 2.85, 3.15, 3.65), bump(t, 4.05, 4.55, 4.85, 5.35)); sx = 1 if t < 3.9 else -1; b_ = b1 + b2; mouth = M_ @ (R.MOUTH + V((0, .001, -.0035))); wait = M_ @ (R.MOUTH + V((-.030, -.075, -.055))); tip = CK.lerp(wait.lerp(mouth, near_), up_) + V((-.03, -.03, .02)) * math.sin(math.pi * up_)
    tl = Mx.Rotation(math.radians(-50 * near_), 3, 'X'); th = Mx.Rotation(math.radians(-20 * near_), 3, 'X'); under = Mx.Rotation(math.radians(44 * near_), 3, V((0, -.86, -.50)).normalized()); q1 = (basis(Rm @ X, Rm @ (tl @ V((0, -.50, .86)))) @ basis(X, Y).transposed()).to_quaternion(); q = PROPS['cookie'].q.slerp(q1, up_); edge = q @ V((-.012, -.0195, .0045)); anchor = V((0, .020, .0045)).lerp(V((sx * .0150, .029 - .015 * b_, .0045)), near_); center = tip - (q @ anchor) * up_
    hd = nlerp(V((.34, -.86, -.36)), Rm @ (th @ (under @ V((.62, .10, .60)))), up_); pm = nlerp(V((.25, .22, -.94)), Rm @ (th @ (under @ V((.30, .92, -.30)))), up_); opn = 1 - track(t, [(1.10, 0.), (1.45, 1.), (7.30, 1.), (7.6, 0.)]); P = pinch_at('R', center + edge, hd, pm, 'light', V((-1. - .5 * near_, -.40 - .3 * near_, -.62 + .25 * near_)), mixc(PINCH['light']['curl'], curlall(20, 24, 14, .05), opn), mixt(PINCH['light']['thumb'], relax, opn * .7)); P['w'] = P['w'] + Z * .05 * (1 - track(t, [(.95, 0.), (1.30, 1.), (7.45, 1.), (7.85, 0.)])) * 1.
    pinned('R', bump(t, 1.2, 1.45, 7.3, 7.6)); pose('R', P, k, HOME['R']['w'].lerp(P['w'], k) + V((.02, .06, .055)) * math.sin(math.pi * k)); home('L'); held = 1.4 < t < 7.35
    return dict(props={'cookie': (center if held else CK, q if held else PROPS['cookie'].q)}, gaze=(look, CK), smile=max(joy, .4 * up_ * (1 - near_)), bite=-1 if t < 1.25 else 0 if t < 3.12 else 1 if t < 4.82 else 2,
        open=1. * (track(t, [(2.42, 0.), (2.80, 1.), (3.0, 1.), (3.16, 0.)]) + track(t, [(4.17, 0.), (4.50, 1.), (4.70, 1.), (4.86, 0.)])), purse=(.11 + .11 * math.sin(2 * math.pi * 1.6 * t)) * (bump(t, 3.3, 3.5, 4.0, 4.2) + bump(t, 5.0, 5.2, 6.6, 7.1)))

# ---------------- 给多肉浇水 ----------------
POTS = (V((.425, -.500, DESK + .062)), V((.510, -.452, DESK + .060))); SPOUT = V((.0885, 0, .0835))
@clip('sit_water', 10.6, busy=(1.3, 8.4))
def water(t, D):
    W_.solve(); C0 = W_.p.pos; k = track(t, [(.4, 0.), (1.5, 1.), (8.4, 1.), (9.8, 0.)]); up_ = track(t, [(1.9, 0.), (3.0, 1.), (7.1, 1.), (8.2, 0.)]); mv = track(t, [(4.6, 0.), (5.4, 1.)]); pour = bump(t, 3.0, 3.5, 4.3, 4.7) + bump(t, 5.3, 5.7, 6.6, 7.05)
    torso(t, D, lean=LEAN + 18 * k + 2 * up_ + 5 * bump(t, 7.6, 8.5, 8.9, 10.0), twist=(8 + 10 * up_) * k, side=(5 + 3 * up_) * k, hp=2 + 7 * k, hy=14 * k, hr=6 * k + 2 * math.sin(2 * math.pi * t / 3.4) * up_, shL=(2 * up_, (8 + 6 * up_) * k))
    tip = POTS[0].lerp(POTS[1], mv) + V((-.030, .028, .078)); q0 = CANQ; tilt = Q(q0 @ Y, math.radians(8 * up_ + 27 * pour)); q = tilt @ q0; c1 = tip - q @ SPOUT; c = C0.lerp(c1, up_) + Z * .03 * math.sin(math.pi * up_); u = q @ Z; hd = q @ (q0.inverted() @ W_.hd0)
    w, hdir, palm, cu, T, sp = W_.fetch(t, c, u, hd, .55, 1.80, 8.3, 9.8); put('L', P_(w, hdir, palm, V((.85, .30, -.85)), cu, T, sp)); home('R'); on = min(1, max(0, pour - .45) * 4); s_ = max(.01, on); sp_ = c + q @ SPOUT
    return dict(props={'can': (c, q), 'water': (sp_ if on > 0 else PROPS['water'].pos, Q(), (s_, s_, s_))}, hold={'can': 'L'} if .9 < t < 9.5 else {}, gaze=(k, tip + V((0, 0, -.05))), smile=k * .7)
main()
