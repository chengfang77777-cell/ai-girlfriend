"""沈知意在家：抿一口红酒、晃杯子看酒、改方案、摸年糕。
blender -b --python room_zhiyi.py -- <输出目录> [动作,..|person:<存到哪.blend>]"""
import os; HERE = os.path.dirname(os.path.abspath(__file__))
CFG = dict(id='zhiyi', chin_rest=(-.240, 56), chin_side=-4, chin_low=-7, back_off='R', chin_lift=.02, rest=dict(body=dict(lean=15, tilt=8, fwd=.040, hp=-20, hr=3, side=4, twist=-4, shL=(-5, 2), shR=(-2, -2)), L=(-.235, 64, -.96, -.28, 'fore', 'flat'), R=(-.245, -.300, .0, -1, 'flat')), model='oneesan.vrm', cross=(.026, .013), seat=.431, cuff=.010, desk=.700, half=.86, window=(1.1, 2.0, 1.4), window_x=.0, win_twist=15, lookdown=(.06, -.44, .705), cat=dict(at=(.430, -.418, .7178), breed='british'), chin_x=.020, chin_swing=(.13, -.03), chin_out=.085, chin_fwd=.06, think=('L', False), chin_lean=(16., 21., 26., 31., 36., 41.), home={'R': (-.246, -.268), 'L': (.185, -.285)}, sad_x=.0, back=(.212, 0., .86), stance={'L': (.125, -.330, 8, 0, .16), 'R': (.030, -.290, -14, 0, -.16)}, style=dict(happy='cover', angry='cross', wave=.45, energy=.4, tilt=6))
exec(open(os.path.join(HERE, 'stage.py'), encoding='utf-8').read())
PROPS['glass'] = Prop((-.152, -.440, DESK + .0042), cyl(.206, (.0325, 0), (.0325, .012), (.012, .025), (.0046, .053), (.0036, .19), (.0036, .38), (.006, .437), (.018, .485), (.033, .583), (.0395, .704), (.0385, .835), (.032, 1)), shadow=.12)
PROPS['pen'] = Prop((.082, -.400, DESK + .0052 + .0050), rod(.125, .0048), aim((-.643, -.766, 0)))
G = StemGrip('glass', .052); PEN = Pen('pen', DESK + .0052, (.130, .010, .080, -.345, .013))
@clip('sit_sip', 9.0, busy=(1.3, 6.4))
def sip(t, D): return sip_clip(t, D, G, tilt=36)
@clip('sit_write', 12.0, busy=(1.4, 10.3))
def write(t, D): return PEN.clip(t, D, left=V((.030, .012, 0)))
@clip('sit_chin', 9.0)
def chin(t, D): return chin_clip(t, D, 'L')
# ---------------- 端起来晃一晃，对着光看 ----------------
@clip('sit_swirl', 9.4, busy=(1.3, 7.2))
def swirl(t, D):
    G.solve(); C0 = G.p.pos; look = track(t, [(.3, 0.), (.8, 1.), (7.4, 1.), (8.2, 0.)]); up_ = track(t, [(1.85, 0.), (2.9, 1.), (5.75, 1.), (6.85, 0.)]); on = bump(t, 2.7, 3.2, 4.7, 5.2); hi = bump(t, 4.6, 5.2, 5.6, 6.2); f = 2 * math.pi * 1.15 * (t - 2.7)
    torso(t, D, lean=LEAN + 5 * bump(t, .55, 1.3, 1.9, 2.6) + 4 * bump(t, 5.8, 6.7, 7.0, 7.9) - 6 * up_, twist=7 * look, side=-3 * up_, hp=2 + 9 * look - 12 * up_ - 5 * hi, hy=-12 * look, hr=6 * up_, shR=(3 * up_, 4 * look), shL=(-1 * up_, 0))
    c = C0.lerp(V((-.175, -.375, DESK + .150)), up_) + V((math.cos(f), math.sin(f), 0)) * .013 * on + Z * .050 * hi + V((0, -.02, .02)) * math.sin(math.pi * up_); q = Q(V((-math.sin(f), math.cos(f), 0)), math.radians(6 * on)) @ Q(X, math.radians(-5 * hi)); u = q @ Z; hd = q @ G.hd0.lerp(V((.62, -.78, 0)), up_).normalized()
    w, hdir, palm, cu, T, sp = G.fetch(t, c, u, hd, .55, 1.70, 6.95, 8.3); put('R', P_(w, hdir, palm, POLE['R'].lerp(V((-.85, .0, -1.1)), up_), cu, T, sp)); home('L'); return dict(props={'glass': (c, q)}, hold={'glass': 'R'} if .9 < t < 8.0 else {}, gaze=(look, c + u * .14), smile=bump(t, 4.4, 5.2, 6.4, 7.4))
main()
