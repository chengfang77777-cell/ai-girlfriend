"""夏柠在图书馆：记笔记、翻书、喝抹茶拿铁、拳头撑着脸发呆、熬不住打瞌睡。
blender -b --python room_xianing.py -- <输出目录> [动作,..|person:<存到哪.blend>]"""
import os; HERE = os.path.dirname(os.path.abspath(__file__))
CFG = dict(id='xianing', model='tsundere.vrm', seat=.350, desk=.700, half=1.40, window=(.80, 1.9, 1.5), window_x=.02, win_twist=22, win_head=28, sip_soft=.005, lookdown=(.075, -.42, .705), cross=(.052, .045), chin_out=.075, chin_fwd=.060, clasp=.120, cuff=.010, home={'R': (-.240, -.266), 'L': (.185, -.285)}, grip_back=.066, think=('L', True), stance={'L': (.080, -.320, -9, 0, .0), 'R': (-.080, -.300, -9, 0, .0)}, style=dict(happy='cover', angry='cross', wave=.62, energy=.6, tilt=5))
exec(open(os.path.join(HERE, 'stage.py'), encoding='utf-8').read())
PROPS['cup'] = Prop((-.180, -.445, DESK + .003), cyl(.096, (.0325, 0), (.036, 1)), shadow=.13, hot=.09)
PROPS['pen'] = Prop((.090, -.418, DESK + .0052 + .0044), rod(.125), aim((-.643, -.766, 0)))
BOOK = (.300, -.392, .108, .160); PROPS['page'] = Prop((BOOK[0], BOOK[1], DESK + .0036))
G = Grip('cup', .040); PEN = Pen('pen', DESK + .0052, (.130, .010, .080, -.345, .013))
@clip('sit_sip', 8.6, busy=(1.3, 6.2))
def sip(t, D): return sip_clip(t, D, G)
@clip('sit_write', 12.0, busy=(1.4, 10.3))
def write(t, D): return PEN.clip(t, D, left=V((.036, .008, 0)))
@clip('sit_chin', 9.0)
def chin(t, D): return chin_clip(t, D, 'L', fist=True)
@clip('sit_doze', 12.0)
def doze(t, D): return chin_clip(t, D, 'L', fist=True, doze=True)
# ---------------- 翻书：左手从靠自己这边捏住右页的角，手一直在书页外面，不越过去，翻过去看一会儿，又翻回来核对 ----------------
@clip('sit_read', 13.0)
def read(t, D):
    X_, Y_, W_, D_ = BOOK; k = track(t, [(.3, 0.), (1.4, 1.), (11.5, 1.), (12.6, 0.)]); f1, f2 = (2.0, 3.25), (9.4, 10.65); a = math.pi * (track(t, [(f1[0], 0.), (f1[1], 1.)]) - track(t, [(f2[0], 0.), (f2[1], 1.)]))
    nod = bump(t, 5.0, 5.4, 5.6, 6.1) + bump(t, 7.6, 8.0, 8.2, 8.7); scan = math.sin(2 * math.pi * .32 * (t - 3.6)) * bump(t, 3.6, 4.2, 8.6, 9.2)
    torso(t, D, lean=LEAN + 16 * k, twist=(12 + 9 * a / math.pi * (bump(t, 1.35, 1.95, 3.25, 4.0) + bump(t, 8.35, 9.35, 10.65, 11.5))) * k, side=6 * k, hp=2 + 12 * k + 3 * nod, hy=(14 + 3 * scan) * k, hr=-2 * k, shL=(1 * k, 11 * k), shR=(0, 2 * k), tilt=-3 + 3 * k)
    z = DESK + .0036; ah = max(math.radians(7), min(a, math.radians(158))); r_ = W_ * .955          # 快放平时松手，纸自己落下去
    edge = V((X_ - r_ * math.cos(ah), Y_ + D_ * .455, z + .009 * math.cos(ah) * (1 if ah < math.pi / 2 else -1) + r_ * math.sin(ah)))
    m = ah / math.pi; roll = math.radians(28 + 88 * m); hd = nlerp(V((-.42, -.80, -.42)), V((.20, -.92, -.34)), m); P = pinch_at('L', edge, hd, V((-math.sin(roll), 0, -math.cos(roll))), 'light', V((.85, .35, -.7)))          # 捏的方向跟着纸面转：先手心朝下，立起来时朝右
    rest = P_(V((X_ - .035, Y_ + .155, HOME['L']['w'].z + .012)), V((.05, -.99, .06)), V((0, 0, -1)), POLE['L'], HOME['L']['curl'], flat['L'], 2.); on = bump(t, 1.35, 1.95, 3.25, 4.0) + bump(t, 8.35, 9.35, 10.65, 11.5); X2 = mixP(rest, P, on); X2['w'] = X2['w'] + Z * .030 * math.sin(math.pi * min(1, on))
    pinned('L', near1(min(1, on), .8)); pose('L', X2, k, HOME['L']['w'].lerp(X2['w'], k) + Z * .03 * math.sin(math.pi * k)); home('R'); return dict(props={'page': (PROPS['page'].pos, Q(Y, a))}, gaze=(k, V((X_ + .05 * scan, Y_, DESK + .01))))
main()
