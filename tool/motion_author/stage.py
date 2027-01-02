"""每间房的动作共用的舞台：骨骼、手放哪、拿东西、和桌子猫身体有没有穿插、写文件。

房间脚本先写好 CFG，再把这个文件执行进自己的名字空间：
    CFG = dict(id='xiaoman', model='genki.vrm', seat=.335, ...)
    exec(open(os.path.join(HERE, 'stage.py'), encoding='utf-8').read())
这样动作函数里可以直接用 R、HOME、pose 这些，写起来和 room_suwan.py 一样短。

blender -b --python room_<id>.py -- <输出目录> [动作,..|person:<存到哪.blend>|stills:<动作>@<秒>,<秒>;..]
"""
import sys, os; sys.path.insert(0, HERE)
from rig import *
from desk_top import DeskTop
sys.path.insert(0, os.path.join(HERE, '../room_author'))
A = sys.argv[sys.argv.index('--') + 1:]; OUT = A[0]; ONLY = A[1].split(',') if len(A) > 1 and A[1] and not A[1].startswith('person:') else None; os.makedirs(OUT, exist_ok=True)
STAND = CFG.get('stand', False)
R = Rig(os.path.join(HERE, '../../assets/models', CFG['model']), CFG['seat'], CFG.get('desk', .700), fit=CFG.get('sleeve')); DESK = R.DESK; R.info = {}; R.HALF = CFG.get('half', .81)
_glb = os.path.join(HERE, f"../../assets/scenes/{CFG['id']}/room.glb"); R.TOP = DeskTop(_glb, DESK) if os.path.exists(_glb) else None      # 房间还没烘出来时按光桌面算
R.FLOOR = CFG.get('floor', .0128)                                # 脚下是地毯：烘焙的房间里地毯面比地板高
R.STANCE = {s: dict(zip(('x', 'y', 'yaw', 'pitch', 'knee'), v)) for s, v in (CFG.get('stance') or {'L': (.068, -.335, 5, 0, .10), 'R': (-.068, -.275, 5, 0, .10)}).items()}
KA = (R.L1 + R.L2) / .432                                       # 胳膊、手和苏晚比有多长
KH = (R.bones[B('L_Hand')].head_local - R.bones[B('L_Middle3')].head_local).length / .126
def pv(v): return tuple(round(float(c), 3) for c in v)
relax, side_thumb, open_thumb, pray_thumb = TH(32, 19, 18, 12), TH(28, 4, 16, 10), TH(40, 12, 8, 6), TH(34, -9, 14, 6, -5)      # 自然垂着、并在食指旁边、张开手掌
POLE = CFG.get('pole') or {'R': V((-.75, .25, -1)), 'L': V((.80, .25, -1))}
SG = {'L': 1, 'R': -1}
hx = CFG.get('home') or {'R': (-.232, -.268), 'L': (.185, -.285)}
LEAN = CFG.get('lean', 6.); TILT = CFG.get('tilt', 0. if STAND else -3.)
# ---------------- 让动作连起来：先把整段躯干的数排出来，再按先后顺序带动，手随后跟上 ----------------
# raw = 直接摆（求解握法、贴脸时用）；scan = 只记下这一帧躯干想怎么摆；play = 用处理过的躯干，手的朝向和手指比手腕慢一点
FOOT = CFG.get('foot', 'calm')
def step(t, a, d=.7):
    '挪一步：返回 (走到几成, 抬多高)'
    k = mj((t - a) / d); return k, math.sin(math.pi * k) * .016
def feet_at(t, D, extra):
    '脚的小动作：隔一阵挪一下、脚尖点几下。每段开头结尾都回到原位；只有抬起来的时候才移动，不贴着地滑'
    f = {s: dict(x.items()) for s, x in extra.items()} if extra else {}
    add = lambda s, **q: [f.setdefault(s, {}).__setitem__(k, f.get(s, {}).get(k, 0.) + v) for k, v in q.items()]
    if D > 20:
        a, la = step(t, 12.3); b, lb = step(t, 21.2); add('L', y=.055 * (a - b), x=-.012 * (a - b), lift=la + lb); a, la = step(t, 5.1); b, lb = step(t, 14.5); add('R', y=-.045 * (a - b), lift=la + lb)
        if FOOT == 'lively': add('R', pitch=9 * max(0, math.sin(2 * math.pi * 1.7 * (t - 7.4))) ** 1.7 * bump(t, 7.4, 7.8, 10.2, 10.6)); add('L', pitch=-11 * max(0, math.sin(2 * math.pi * 1.5 * (t - 16))) ** 1.7 * bump(t, 16., 16.4, 19., 19.4))
        else: add('L', pitch=-7 * max(0, math.sin(2 * math.pi * .8 * (t - 8.))) ** 1.7 * bump(t, 8., 8.5, 10.5, 11.))
    elif D > 7.5 and not STAND:
        a, la = step(t, 1.6); b, lb = step(t, D - 2.2); s = 'R' if FOOT == 'calm' else 'L'; add(s, y=.030 * (a - b), lift=la + lb)
    return f
class _Scan(Exception): pass
class L_: mode = 'raw'; i = 0; tr = None; ch = None; D = 1.; loop = False; name = ''; pin = {}; st = {}; noise = {}; alive = 1.; quiet = 0.; redo = None; fixed = {}; rest = 1.; held = None; base = {}
CH = ('lean', 'twist', 'side', 'hp', 'hy', 'hr', 'l0', 'l1', 'r0', 'r1', 'hx', 'hd', 'tilt', 'breath')
# 歇着的时候身体靠向桌子多少（加在每段动作自己的躯干上）。坐直时肩膀离桌面 23 厘米、上臂只有 21 厘米，手肘只能在桌沿外面吊着；
# 靠过去手肘才落得到桌上。要用两只手的动作先坐起来，做完再靠回去
BODY = (CFG.get('rest') or {}).get('body') or {}
UPRIGHT = {'sit_stretch', 'sit_clap', 'sit_shrug', 'sit_angry', 'sit_think', 'sit_chin', 'sit_doze', 'sit_pet'} | ({'sit_happy'} if CFG.get('style', {}).get('happy') != 'cover' else set()) | {'sit_read', 'sit_cookie', 'sit_water', 'sit_write'}
def resting(t, D):
    '这一刻还靠在桌上几成'
    if L_.name not in UPRIGHT: return 1.
    return 0. if L_.mode == 'raw' else 1 - track(t, [(.02, 0.), (min(1.15, D * .24), 1.), (D - min(1.5, D * .30), 1.), (D - .05, 0.)])
def torso(t, D, **k):
    if BODY:
        b = resting(t, D); L_.rest = b; k.setdefault('lean', LEAN); k['lean'] -= .75 * b * max(0., k['lean'] - LEAN); k['lean'] += BODY.get('lean', 0) * b; h = k.get('hips', (0, 0)); k['hips'] = (h[0] + BODY.get('hx', 0.) * b, h[1] - BODY.get('fwd', 0.) * b)
        for n_, z_ in (('twist', 0.), ('side', 0.), ('hp', 2.), ('hy', 0.), ('hr', 0.)): k[n_] = k.get(n_, z_) + BODY.get(n_, 0.) * b
        k['tilt'] = k.get('tilt', -3.) + BODY.get('tilt', 0.) * b
        for n_ in ('shL', 'shR'): a = k.get(n_, (0, 0)); c = BODY.get(n_, (0, 0)); k[n_] = (a[0] + c[0] * b, a[1] + c[1] * b)
    feet = feet_at(t, D, k.pop('feet', {})); k.setdefault('lean', LEAN); k['tilt'] = k.get('tilt', -3.) + 3 + TILT
    if L_.mode == 'raw': R.torso(t, D, feet=feet, **k); return
    if L_.mode == 'scan':
        g = lambda n, d: k.get(n, d); L_.tr.append([g('lean', 6.), g('twist', 0.), g('side', 0.), g('hp', 2.), g('hy', 0.), g('hr', 0.), *g('shL', (0, 0)), *g('shR', (0, 0)), *g('hips', (0, 0)), k['tilt'], g('breath', 1.)]); raise _Scan
    c = L_.ch; i = L_.i; v0, ch0 = c['v'][i], c['chain'][i]
    def go(dv=None):
        'dv：在排好的数上再加一点（同 CH 的顺序），手肘撑着桌子时用'
        v = v0 if dv is None else [a + b for a, b in zip(v0, dv)]; ch = ch0 if dv is None else tuple(tuple(x + dv[j] for x in g) for j, g in enumerate(ch0))
        R.torso(t, D, lean=v[0], twist=v[1], side=v[2], hp=v[3], hy=v[4], hr=v[5], shL=(v[6], v[7]), shR=(v[8], v[9]), hips=(v[10], v[11]), tilt=v[12], breath=v[13], chain=ch, feet=feet)
    L_.redo = go; go()
    if L_.held: on = {s: w[i] for s, w in L_.held.items() if w[i] > .002}; on and lean_on(on, go)
def noise(key, t, lo=.12, hi=.5):
    '缓慢、不重复的小起伏（-1~1）。循环的动作里首尾接得上；一次性的动作在开头结尾收到 0'
    if key not in L_.noise:
        g = np.random.RandomState(abs(hash_(L_.name + key)) % 2 ** 31); n = 4; f = (g.choice(np.arange(max(1, math.ceil(lo * L_.D)), max(2, int(hi * L_.D)) + 1), n) / L_.D) if L_.loop else g.uniform(lo, hi, n); a = g.uniform(.5, 1, n) / (f / lo) ** .5; L_.noise[key] = (f, g.uniform(0, 2 * math.pi, n), a / a.sum() * 1.5)
    f, p, a = L_.noise[key]; return float((a * np.sin(2 * math.pi * f * t + p)).sum()) * env(t)
def env(t): return 1. if L_.loop else mj(t / 1.) * mj((L_.D - t) / 1.)
def hash_(s_): import zlib; return zlib.crc32(s_.encode())
def shift(a, d, loop):
    n = len(a); x = np.arange(n) - d * FPS; return np.interp(x % (n - 1) if loop else np.clip(x, 0, n - 1), np.arange(n), a)
def smooth(a, sg, loop):
    k = np.exp(-.5 * (np.arange(-8, 9) / (sg * FPS)) ** 2); k /= k.sum(); b = np.concatenate([a[-9:-1], a, a[1:9]]) if loop else np.pad(a, 8, mode='edge'); return np.convolve(b, k, 'valid')
def spring(a, hz, z, loop):
    '跟着走，到位时稍微过一点再回来（头和上身有重量）。前馈掉自带的滞后，时间不往后拖'
    b = np.concatenate([a[:-1], a]) if loop else a; w = 2 * math.pi * hz; x, v = float(b[0]), 0.; out = []; m = 8; h = 1 / FPS / m
    for i in range(len(b)):
        for j in range(m): u = b[max(0, i - 1)] + (b[i] - b[max(0, i - 1)]) * (j + 1) / m; v += (w * w * (u - x) - 2 * z * w * v) * h; x += v * h
        out.append(x)
    return shift(np.array(out[-len(a):]), -2 * z / w * .8, loop)
def glances(key, D, loop, amp):
    '头隔一两秒自己换一个小角度，停一停，再换：真人坐着就是这样，不是一直匀速晃'
    g = np.random.RandomState(hash_(L_.name + key) % 2 ** 31); t = g.uniform(.6, 1.4); ks = [(0., 0.)]; v = 0.
    while t < D - 1.6:
        u = g.uniform(.35, .6); ks += [(t, v)]; v = float(g.uniform(-1, 1)) * amp if abs(v) < .4 * amp else float(g.uniform(-.35, .35)) * amp; ks += [(t + u, v)]; t += u + g.uniform(.7, 2.1)
    ks += [(D - 1.3, v), (D - .5, 0.), (D, 0.)]; return np.array([track(i / FPS, ks) for i in range(round(D * FPS) + 1)])
def prepare(name, fn, D, loop, alive=1.):
    n = round(D * FPS); L_.name, L_.D, L_.loop, L_.alive, L_.noise = name, D, loop, alive, {}; L_.mode = 'raw'; fn(D * .5, D); L_.mode, L_.tr = 'scan', []
    for i in range(n + 1):
        try: fn(i / FPS, D)
        except _Scan: pass
    a = np.array(L_.tr, float).T; assert a.shape == (len(CH), n + 1), (name, a.shape); a = np.array([smooth(x, .055, loop) for x in a]); T_ = np.arange(n + 1) / FPS; nz = lambda k, amp, **q: np.array([noise(k, t, **q) for t in T_]) * amp * alive
    a[0] += nz('lean', .7); a[1] += nz('twist', 1.1); a[2] += nz('side', .9); a[3] += nz('hp', .6) + glances('hp', D, loop, 1.6) * alive; a[4] += nz('hy', .7) + glances('hy', D, loop, 3.2) * alive; a[5] += nz('hr', .7) + glances('hr', D, loop, 2.2) * alive
    for i, k in zip(range(6, 10), ('l0', 'l1', 'r0', 'r1')): a[i] += nz(k, .8)
    a[10] += nz('hx', .0030); S_ = lambda x, d: shift(x, d, loop); H_ = lambda x: spring(x, 2.1, .72, loop); B_ = lambda x: spring(x, 2.6, .85, loop)
    # 腰先动，胸、肩一节一节跟上；转头是头带着脖子，低头和歪头是脖子先走、头稍后到
    ln, tw, sd = B_(a[0]), B_(a[1]), B_(a[2]); p, y, r = H_(a[3]), H_(a[4]), H_(a[5])
    A = [(S_(ln, -.05), ln, S_(ln, .06)), (S_(tw, .05), tw, S_(tw, -.04)), (S_(sd, -.05), sd, S_(sd, .05)), (S_(p, -.02), S_(p, .05)), (S_(y, .03), S_(y, -.05)), (r, S_(r, .07))]
    for i in range(6, 10): a[i] = S_(a[i], -.05)       # 伸手前肩膀先动
    a[12] = S_(a[12], -.05); L_.held = None; L_.ch = dict(v=a.T.tolist(), chain=[tuple(tuple(float(x[i]) for x in g) for g in A) for i in range(n + 1)]); L_.mode = 'play'; L_.st = {}; L_.fixed = {}; return n
def pinned(side, k):
    '这只手这一刻有多“钉死”（0 = 自由，1 = 握着、贴着东西，要和算好的一模一样）'
    L_.pin[side] = max(L_.pin.get(side, 0.), max(0., min(1., k)))
near1 = lambda k, a=.70: mj((k - a) / (1 - a))
def rest_pole(side):
    '手搁在老地方时手肘朝哪：小臂搁在桌上的，朝着它压住的那一点'
    E = HOME[side].get('E'); return POLE[side] if E is None or not BODY else POLE[side].normalized().lerp((E - R.pb[B(side + '_UpperArm')].head).normalized(), L_.rest)
def off_desk(side, w, pole):
    '手肘伸到桌子上方了就别低过桌面：绕着肩和手腕的连线转上来'
    S_ = R.pb[B(side + '_UpperArm')].head; E = elbow_at(S_, w, pole); r = HOME[side].get('er', .030); q = mj((R.EDGE + .060 - E.y) / .045) * (1 if E.z < DESK + r else 0)
    if q <= 0: return pole
    return pole.normalized().lerp((elbow_on(side, S_, w, r)[0] - S_).normalized(), q)
def put(side, P, w=None, guard=True):
    '摆一只手。手腕带路，手掌朝向慢一点，手指再慢一点；快速移动时手往后拖'
    w = (P['w'] if w is None else w).copy(); hd, palm, curl, thumb, pole = P['hd'].normalized(), P['palm'], P['curl'], tuple(P['thumb']), P['pole']
    if BODY and 'E' in HOME[side] and P.get('free', 0.) < 1: near_h = 1 - mj((w - HOME[side]['w']).length / .07); pole = off_desk(side, w, pole.normalized().lerp(rest_pole(side).normalized(), near_h)).normalized().lerp(pole.normalized(), P.get('free', 0.))          # free：手肘的位置是专门算好的（托腮、抱胳膊），别动它
    if L_.mode == 'play':
        t = L_.i / FPS; q = basis(hd, palm).to_quaternion(); st = L_.st.get(side)
        if st is None: st = L_.st[side] = dict(q1=q, q2=q, v=V((0, 0, 0)), w=w.copy(), c={f: [list(c), list(c)] for f, c in curl.items()}, th=[[x.copy() for x in thumb], [x.copy() for x in thumb]])
        fr = 1 - L_.pin.get(side, 0.); dt = 1 / FPS; lp = lambda tau: 1 - math.exp(-dt / tau); a = lp(.034); near_ = lambda p, q_: q_ if p.dot(q_) >= 0 else -q_
        st['q1'] = st['q1'].slerp(near_(st['q1'], q), a); st['q2'] = st['q2'].slerp(near_(st['q2'], st['q1']), a); st['v'] = st['v'].lerp((w - st['w']) / dt, lp(.045)); st['w'] = w.copy(); v = st['v']; c2 = {}
        air = mj((w.z - DESK - .05) / .07)
        for i, f in enumerate(R.FN):
            s1, s2 = st['c'][f]; b = lp(.030 + .009 * i); nz = noise('c' + side + f, t, .1, .45) * 2.6 * fr; nz = nz * air - abs(nz) * 1.3 * (1 - air); vn = max(-9., min(11., -v.dot(palm.normalized()) * 20)) * fr
            for j in range(3): s1[j] += (curl[f][j] - s1[j]) * b; s2[j] += (s1[j] - s2[j]) * b
            c2[f] = tuple(curl[f][j] + (s2[j] - curl[f][j]) * fr + (nz + vn) * (1., .7, .4)[j] for j in range(3))
        T1, T2 = st['th']; b = lp(.04)
        for j in range(3): T1[j] = T1[j].lerp(thumb[j], b); T2[j] = T2[j].lerp(T1[j], b)
        thumb = tuple(x.lerp(y, fr) for x, y in zip(thumb, T2)); curl = c2; m = basis(hd, palm).to_quaternion().slerp(near_(q, st['q2']), fr).to_matrix(); hd, palm = m.col[0].copy(), m.col[1].copy()
        drag = v - hd * v.dot(hd); d = drag.length
        if d > 1e-4: hd = (hd - drag / d * min(.27, d * .21) * fr).normalized(); palm = (palm - hd * palm.dot(hd)).normalized()
        w += V((noise('wx', t), noise('wy', t), noise('wz', t))) * .0034 * air * fr; pole = pole + V((noise('p' + side, t) * .10, 0, 0)) * pole.length * fr
    R.arm(side, w, hd, palm, pole, curl, thumb, P['spread'], guard=guard); R.last[side] = (curl, thumb, P['spread'])
R.last = {}
torso(0, 10)
# 掌根和指腹都落在桌面上，手背只微微拱起。原来手掌抬了 14 度，四指得勾着、拇指得竖着戳下去才够得到桌面，像爪子
HD = CFG.get('home_hd') or {'R': (.22, -.95, .055), 'L': (-.42, -.88, .05)}
HOME = {s: R.settle(s, hx[s], V(HD[s]).normalized(), V((.07 if s == 'R' else -.06, 0, -1)).normalized(), POLE[s], [22, 8, 10, 12, 25], base=((13, 17, 9) if s == 'R' else (11, 15, 8))) for s in 'RL'}; flat = {s: HOME[s]['thumb'] for s in 'RL'}
print('HOME', {k: (pv(v['w']), {f: [round(a) for a in c] for f, c in v['curl'].items()}) for k, v in HOME.items()}, 'KA', round(KA, 3), 'KH', round(KH, 3), 'SH', pv(R.pb[B('L_UpperArm')].head), 'HEAD', pv(R.pb[B('C_Head')].head))
mixc = lambda a, b, k: {f: tuple(x + (y - x) * k for x, y in zip(a[f], b[f])) for f in a}
mixt = lambda a, b, k: tuple(x.lerp(y, k) for x, y in zip(a, b))
def curlall(a, b, c, fan=.06): return {f: tuple(x * (1 + fan * i) for x in (a, b, c)) for i, f in enumerate(R.FN)}
P_ = lambda w, hd, palm, pole, curl, thumb, spread=1.5: dict(w=w, hd=hd.normalized(), palm=palm.normalized(), pole=pole, curl=curl, thumb=thumb, spread=spread)
def fist_in(a, b, k):
    '攥拳：大拇指弯着绕到四指前面，再压下来。中间这个姿势是搜出来的：不从食指里穿过去，也不直直翘出来'
    m = TH(69, 33, 34, 51, 13); s = max(0., (k - .12) / .88); return mixt(mixt(a, m, s), mixt(m, b, s), s)
def mixP(a, b, k): return dict(w=a['w'].lerp(b['w'], k), hd=nlerp(a['hd'], b['hd'], k), palm=nlerp(a['palm'], b['palm'], k), pole=a['pole'].lerp(b['pole'], k), curl=mixc(a['curl'], b['curl'], min(1, k / .9) if b.get('fist') else k), thumb=fist_in(a['thumb'], b['thumb'], k) if b.get('fist') else mixt(a['thumb'], b['thumb'], k), spread=a['spread'] + (b['spread'] - a['spread']) * k)
def pose(side, P, k=1., w=None, lift=0.):
    '从桌上的位置过渡到姿势 P（k=0~1）；w 直接给手腕路线'
    H = HOME[side]; Q_ = mixP(H, P or H, k); off_ = side in CFG.get('back_off', '') and L_.name != 'sit_stretch'; Q_['free'] = (P or {}).get('free', 0.) * mj((k - .3) / .6); lift = max(lift, min(.045 if BODY else .030, (.40 if BODY else .28) * (H['w'] - Q_['w']).length / max(.2, k))) if REST and P else lift; 
    if w is not None and BODY and side == REST.get('top'): w = w + Z * .042 * mj(k / .14) * (1 - mj((k - .45) / .40))          # 搭着的手先抬起来再走，不从下面那条胳膊上抹过去
    w = w if w is not None else Q_['w'] + Z * lift * math.sin(math.pi * k)
    if off_: w = w + (DESKH[side]['w'] - H['w'] + V((-.02, 0, .012))) * mj(k / .27) * (1 - k) + V((-.03, .10 if L_.name == 'sit_happy' else .055, 0)) * math.sin(math.pi * k)          # 手边就是高脚杯：先收回桌沿再抬，不从杯子上扫过去
    put(side, Q_, w)
def home(side): put(side, HOME[side] if 'E' not in HOME[side] else dict(HOME[side], pole=rest_pole(side)))
headM = lambda: R.pb[B('C_Head')].matrix @ R.REST[B('C_Head')].inverted()
chestM = lambda: R.pb[B('C_UpperChest')].matrix @ R.REST[B('C_UpperChest')].inverted()
CLIPS = {}
LATE = {'R': 0., 'L': .075}          # 两只手做同一件事也不会分毫不差地同时起落
def clip(name, dur, loop=False, busy=None, alive=1.):
    'alive：身上那点细微的晃动给多少'
    def deco(fn): CLIPS[name] = (fn, dur, loop, busy, alive); return fn
    return deco
# 躯干正面离骨头多远：拍手、合十时手要在衣服外面
_c = R.allco; _z = R.REST[B('C_UpperChest')].translation.z; FRONT = min(c[1] for c, p in zip(_c, R.vpart) if p == 'T' and abs(c[2] - _z) < .07 and abs(c[0]) < .10); print('FRONT', round(FRONT, 3))

# ================================================================ 会拿起来的东西
# 每样东西：放在哪（底部中心）、朝向、形状（离表面多远的函数，东西自己的坐标、Z 朝上）
def cyl(h, *pr):
    '竖着的圆柱/圆台：pr = [(半径, 高度比例)..]，中间线性'
    rs, zs = np.array([p[0] for p in pr]), np.array([p[1] for p in pr]) * h
    def f(p): rr = np.interp(p[:, 2], zs, rs); d = np.hypot(p[:, 0], p[:, 1]) - rr; e = np.maximum(-p[:, 2], p[:, 2] - h); return np.where((d > 0) & (e > 0), np.hypot(np.maximum(d, 0), np.maximum(e, 0)), np.maximum(d, e))
    f.h = h; f.r = lambda z: float(np.interp(z, zs, rs)); return f
def boxd(sx, sy, sz, c=(0, 0, 0)):
    def f(p): q = np.abs(p - np.array(c)) - np.array((sx, sy, sz)) / 2; return np.linalg.norm(np.maximum(q, 0), axis=1) + np.minimum(q.max(1), 0)
    return f
def rod(L, r=.004):
    def f(p): z = np.clip(p[:, 2], 0, L); return np.sqrt(p[:, 0] ** 2 + p[:, 1] ** 2 + (p[:, 2] - z) ** 2) - r
    f.L = L; return f
class Prop:
    page = None          # 书页：[页宽, 页长]，页面照着弯着翻（room-scene.js 的 turningPage）
    def __init__(s, pos, sdf=None, q=None, shadow=0., hot=0., tol=.0045, still=False, size=None): s.size = size; s._pts = None; s.pos, s.q, s.sdf, s.shadow, s.hot, s.tol, s.still = V(pos), q or Q(), sdf, shadow, hot, tol, still
    def pts(s):
        '表面上撒几百个点：查这样东西有没有插进脸、身体、别的东西、桌面'
        if s._pts is None: g = np.random.RandomState(3); p = g.uniform((-.09, -.09, -.01), (.09, .09, .22), (160000, 3)); d = s.sdf(p); k = np.abs(d) < .0012; s._pts = p[k][:500]
        return s._pts
PROPS = {}
def gap_to(side, sdf, pos, q, part=None, fore=False):
    '手（或手的某一段）离这样东西多远；负数 = 陷进去'
    p, w = R.hand(side, fore)
    if part is not None: p = p[part(w)]
    M_ = np.array(q.to_matrix()); return float(sdf((p - np.array(pos)) @ M_).min()) if len(p) else 9.
aim = lambda d: Z.rotation_difference(V(d).normalized())       # 让东西自己的 Z 轴指向 d

# ---------------- 握一个圆柱形的东西（杯子、瓶子） ----------------
def grip_thumb(side, curl, spread, sd, tip=None, seed=(45, 42, 22, 18, 10), off=0., last=None, n=420, full=False, stick=9):
    '大拇指从另一边握住：最后一节的指腹贴着东西，前两节不陷进去，也不和别的手指打架'
    def cost(th, q):
        p, w = R.hand_pts(side, curl, th, spread); a, b = sd(p[w == 3]) * 1000, sd(p[(w == 1) | (w == 2)]) * 1000; g = R.self_gap(side, curl, th, spread)[0] * 1000; c = abs(a - .8 - off) * 3 + max(0, .4 + off - a) * 25 + max(0, .3 + off * .6 - b) * 25 + max(0, .3 - g) * 12 + R.comfy(q) * 3 + (0 if last is None else sum((x - y).length_squared for x, y in zip(th, last)) * stick)
        return c if tip is None else c + tip(p[w == 3])
    th, (v, q) = R.thumb_fit(side, curl, spread, cost, seed=seed, n=n); return th if last is None and not full else (th, (v, q) if full else q)
def oppose(pos, grip_z, palm, back, top=9.):
    '''像人那样握杯子：四指从外面绕过去，拇指从里面（靠自己这边）绕过来，横着压在杯壁上，和食指差不多高，不朝天竖着。
    绕过的角度从掌心贴着的地方算起，60～95 度。top：杯沿多高，拇指不搭到杯口上面去'''
    c, p_, b_ = (np.array(v)[:2] for v in (pos, -palm, back))
    def cost(p):
        m = p.mean(0); d = m[:2] - c; a = math.degrees(math.atan2(d @ b_, d @ p_)); h = (m[2] - grip_z) * 1000 / KH; return max(0, 72 - a) * .55 + max(0, a - 98) * .5 + max(0, h - 12) * 1.2 + max(0, -2 - h) * 1.2 + (p[:, 2].max() - p[:, 2].min()) * 1000 / KH * .30 + max(0, p[:, 2].max() - top + .004) * 1500
    return cost
LAYERS = (0., 5., 11., 18., 27.)          # 手指离东西表面多少毫米：握住、松开都沿着它的外形一层层走，不从里面扫过去
class Grip:
    """右手从外侧握住：先按几何摆手，再用真的手网格收到每根手指刚好碰到杯壁"""
    openT = TH(52, 26, 6, 4, 0)
    def __init__(s, prop, gh, hd=(.22, -.97, 0), side='R', body=None, wide=(0, 0, 0)):
        s.wide = V(wide); s.p, s.gh, s.side, s.hd0 = PROPS[prop], gh, side, V(hd).normalized(); s.name = prop; r = s.p.sdf.r(gh); s.ax = (.078 * KH, r + .0155 * KH + .0005); s.open = curlall(11, 14, 9); s.curl = None; s.body = body or (lambda: torso(1.8, 8.6, lean=LEAN + CFG.get('sip_reach', 9), twist=7 if side == 'R' else -7))
    def hold(s, base, up, hd):
        hd = (hd - up * hd.dot(up)).normalized(); palm = up.cross(hd).normalized() * (1 if s.side == 'R' else -1); return base + up * s.gh - hd * s.ax[0] - palm * s.ax[1], hd, palm
    def solve(s):
        if s.curl: return
        s.body(); g0, gd, gp = s.hold(s.p.pos, Z, s.hd0); gap = lambda part: gap_to(s.side, s.p.sdf, s.p.pos, Q(), part); T0 = s.openT
        lo, hi = -.012, .030                    # 掌心先贴到离杯壁 2 毫米
        for _ in range(9):
            m = (lo + hi) / 2; R.arm(s.side, g0 - gp * m, gd, gp, POLE[s.side], s.open, T0, 0., guard=False); lo, hi = (lo, m) if gap(lambda q: q == 0) > .0020 else (m, hi)
        s.ax = (s.ax[0], s.ax[1] + hi); g0 = g0 - gp * hi; R.arm(s.side, g0, gd, gp, POLE[s.side], s.open, T0, 0., guard=False); sd = lambda p: float(s.p.sdf(p - np.array(s.p.pos)).min()) if len(p) else 9.
        s.curl = R.wrap(s.side, sd, T0, 0., touch=.0008); p, w = R.hand_pts(s.side, s.curl, T0, 0.); s.near = oppose(s.p.pos, float(p[(w >= 4) & (w < 7), 2].mean()), gp, -gd, s.p.pos.z + s.p.sdf.h); s.wrap = min((grip_thumb(s.side, s.curl, 0., sd, tip=s.near, seed=sd_, n=520, full=True) for sd_ in ((40, 58, 20, 25, 20), (28, 62, 10, 30, 40), (50, 50, 30, 30, 0))), key=lambda e: e[1][0]); print('THUMB', [round(float(x), 1) for x in (s.wrap[1][0], *s.wrap[1][1])], '偏', round(s.near((lambda q: q[0][q[1] == 3])(R.hand_pts(s.side, s.curl, s.wrap[0], 0.))), 1)); s.wrapq = s.wrap[1][1]; s.wrap = s.wrap[0]; s.layers(sd, lambda d: mixc(s.curl, s.open, min(1, d / 27))); R.fingers(s.side, s.curl, 0., s.wrap); R.upd(); print('GRIP', s.name, '掌', round(gap(lambda q: q == 0) * 1000, 1), '拇', round(gap(lambda q: (q >= 1) & (q <= 3)) * 1000, 1), '指', [round(gap(R.finger_part(i)) * 1000, 1) for i in range(4)], '弯', [tuple(round(x) for x in s.curl[f]) for f in R.FN], '远', R.info[s.side]['far'], '/', round(R.L1 + R.L2, 3))
    def layers(s, sd, curl_at):
        # 四指和拇指都沿着“握住 → 张开”一条线走；拇指张开的样子要保证沿路不擦到东西
        near = getattr(s, 'near', None)
        if near is None: op = grip_thumb(s.side, s.open, 0., sd, seed=(50, 26, 10, 8, 0), off=16., last=s.wrap, n=260)[0]; s.tab = [(curl_at(d), mixt(s.wrap, op, min(1, d / 27) ** .8)) for d in LAYERS]
        else:
            # 从握住的样子一层层往外解，每层紧跟上一层，不会从杯子里穿过去
            T, q = s.wrap, s.wrapq; s.tab = [(curl_at(0.), T)]
            for d in LAYERS[1:]: T, (v, q) = grip_thumb(s.side, curl_at(d), 0., sd, seed=tuple(q), off=min(16., d * .7), last=T, stick=70, n=260, tip=lambda p, k=1 - d / 40: near(p) * .6 * k, full=True); s.tab.append((curl_at(d), T))
        gaps = []
        for i in range(17): p, w = R.hand_pts(s.side, *s.closed(1., 1 - i / 16)[:2], 0.); gaps.append(round(float(sd(p[(w >= 1) & (w <= 3)])) * 1000, 1))
        print('OPEN', s.name, '从握住到松开，拇指离杯壁', gaps)
    def closed(s, o, th):
        H = HOME[s.side]; x = (1 - th) * (len(s.tab) - 1); i = min(int(x), len(s.tab) - 2); (c0, t0), (c1, t1) = s.tab[i], s.tab[i + 1]; u = x - i; return mixc(H['curl'], mixc(c0, c1, u), o), [a.lerp(b.lerp(c, u), o) for a, b, c in zip(H['thumb'], t0, t1)], 2 * (1 - o)
    def fetch(s, t, base, up, hd, t0, t1, t2, t3, back=CFG.get('grip_back', .046)):
        """t0 开始伸手 → t1 捏住 …（base/up/hd 是东西此刻的位姿）… t2 放稳 → t3 手回到桌上"""
        s.solve(); hw, hdir, palm = s.hold(base, up, hd); g0, gd, gp = s.hold(s.p.pos, Z, s.hd0); g = SG[s.side]; ap = g0 - gp * back + V((g * .004, .022, .004)); H = HOME[s.side]; R1 = H['w']; D1 = DESKH[s.side]['w'] + Z * (.030 if BODY else .012) if REST else R1; d = t1 - t0; e = t3 - t2
        if t < t1: k = track(t, [(t0, 0.), (t0 + d * .57, 1.)]); w = bez(t, [(t0, R1), (t0 + d * .35, D1.lerp(ap, .45) + V((g * .012, .0, .030)) + s.wide), (t0 + d * .72, ap), (t1, g0)]) if t > t0 else R1.copy(); hdir, palm = nlerp(H['hd'], gd, k), nlerp(H['palm'], gp, k)
        elif t < t2: w = hw
        else: k = track(t, [(t2 + e * .50, 0.), (t2 + e * (.84 if BODY else .97), 1.)] if REST else [(t2 + e * .32, 0.), (t2 + e * .92, 1.)]); w = bez(t, [(t2, g0), (t2 + e * .28, ap), (t2 + e * .58, D1.lerp(ap, .28 if REST else .45) + V((g * .010, .0, .028)) + s.wide), *([(t2 + e * .76, D1.lerp(R1, .22) + Z * (.024 if REST.get('top') else .006))] if BODY else []), (t3, R1)]); hdir, palm = nlerp(gd, H['hd'], k), nlerp(gp, H['palm'], k)
        o = track(t, [(t0, 0.), (t0 + d * .55, 1.), (t2 + e * .35, 1.), (t2 + e * .94, 0.)]); th = track(t, [(t1 - .36, 0.), (t1 + .16, 1.), (t2 - .12, 1.), (t2 + .40, 0.)]); c, T, sp = s.closed(o, th); pinned(s.side, bump(t, t1 - .40, t1 - .12, t2 + .05, t2 + .35)); return w, hdir, palm, c, T, sp

class StemGrip(Grip):
    '捏高脚杯的杯梗：食指、中指和拇指捏住，无名指小指松松收着'
    def solve(s):
        if s.curl: return
        s.body(); s.ax = (.090 * KH, .034 * KH); s.open = curlall(18, 24, 14); s.openT = T0 = TH(40, 34, 12, 8, 5); gap = lambda part: gap_to(s.side, s.p.sdf, s.p.pos, Q(), part); sd = lambda p: float(s.p.sdf(p - np.array(s.p.pos)).min()) if len(p) else 9.
        g0, gd, gp = s.hold(s.p.pos, Z, s.hd0); R.arm(s.side, g0, gd, gp, POLE[s.side], s.open, T0, 0., guard=False); c = R.drape(s.side, gap, {'Index': (26, 34, 18), 'Middle': (28, 36, 19), 'Ring': (32, 40, 22), 'Little': (34, 42, 24)}, T0, 0., touch=.0008, hi=2.6); s.curl = c; p, w = R.hand_pts(s.side, c, T0, 0.); zi = float(p[(w == 6) | (w == 9), 2].mean())
        s.wrap = grip_thumb(s.side, c, 0., sd, tip=lambda p: abs(p[:, 2].mean() - zi) * 250, seed=(38, 40, 25, 20, 15)); s.layers(sd, lambda d: mixc(c, s.open, min(1, d / 22))); R.fingers(s.side, c, 0., s.wrap); R.upd(); print('GRIP', s.name, '拇', round(gap(lambda q: (q >= 1) & (q <= 3)) * 1000, 1), '指', [round(gap(R.finger_part(i)) * 1000, 1) for i in range(4)], '弯', [round(c[f][0]) for f in R.FN], '远', R.info[s.side]['far'], '/', round(R.L1 + R.L2, 3))

# ---------------- 捏一个小东西（笔、饼干、杯把、针） ----------------
def pinch_thumb(curl, spread, thick, with_=('Index',)):
    '大拇指指腹对着食指指腹，中间夹着 thick 米厚的东西'
    def cost(t, q):
        P = R.bones_at('L', curl, t, spread); tt = P['Thumb'][2] + (P['Thumb'][3] - P['Thumb'][2]) * .88; g = sum((np.linalg.norm(tt - (P[f][2] + (P[f][3] - P[f][2]) * .88)) * 1000 - 11.8 * KH - thick * 1000) ** 2 for f in with_); sg = R.self_gap('L', curl, t, spread)[0] * 1000
        return g + max(0, .4 - sg) ** 2 * 8 + R.comfy(q) * 3
    return R.thumb_fit('L', curl, spread, cost)[0]
def fist(curl):
    '攥拳：大拇指横在食指、中指外面'
    def cost(t, q):
        # 指腹压在中指中节外面，拇指中节横过食指；都在手指朝掌心外的那一面，不许缩在拳头旁边
        P = R.bones_at('L', curl, t, 0.); over = lambda f, k: P[f][1] * (1 - k) + P[f][2] * k + np.array((0, 0, .0135 * KH)); g = np.linalg.norm(P['Thumb'][3] - over('Middle', .45)) * 1000; h = np.linalg.norm(P['Thumb'][2] - over('Index', .40)) * 1000; sg = R.self_gap('L', curl, t, 0.)[0] * 1000
        return g ** 2 * .30 + h ** 2 * .12 + max(0, .3 - sg) ** 2 * 8 + R.comfy(q) * 1.2
    th, (v, q) = min((R.thumb_fit('L', curl, 0., cost, seed=sd, box=((6, 66), (10, 82), (-4, 66), (-4, 80), (-40, 60)), n=700) for sd in ((35, 55, 45, 40, 5), (50, 62, 50, 35, -10), (25, 48, 40, 45, 15))), key=lambda e: e[1][0]); print('FIST', round(v, 1), [round(float(a)) for a in q]); return th
FIST = curlall(80, 92, 48, 0.); FIST_T = fist(FIST)
# ================================================================ 静坐时手怎么放：每个人不一样
# HOME = 静坐的样子，每段动作从这里开始、回到这里；DESKH = 手平放在自己那一侧桌面上（做动作时闲着的那只手、按着纸的手用这个）
def elbow_on(side, S, W, r, out=1):
    """肩在 S、手腕在 W 时，手肘压在桌面上（关节比桌面高 r）该在哪。两截胳膊长度定了，手肘只能在一个圆上转，取圆上刚好这么高、又朝外的那一点。
    返回 (手肘位置, 差多少够不着)"""
    L1, L2 = R.L1, R.L2; d = W - S; far = min(d.length, (L1 + L2) * .995); d.normalize(); ca = (L1 * L1 + far * far - L2 * L2) / (2 * L1 * far); c = S + d * L1 * ca; rho = L1 * math.sqrt(max(1e-9, 1 - ca * ca)); e1 = Z - d * d.z; n = e1.length
    if n < 1e-4: return c, 1.
    e1 /= n; e2 = d.cross(e1); x = (DESK + r - c.z) / (rho * n); miss = max(0., abs(x) - 1) * rho * n; x = max(-1., min(1., x)); y = math.sqrt(1 - x * x); E = [c + (e1 * x + e2 * y * s_) * rho for s_ in (1, -1)]; return max(E, key=lambda p: p.x * SG[side] * out), miss
def elbow_at(S, W, pole):
    '肩在 S、手腕在 W、手肘朝 pole 时，手肘在哪（和 rig.armik 同一个算法）'
    d = W - S; far = min(d.length, (R.L1 + R.L2) * .995); d.normalize(); ca = (R.L1 ** 2 + far * far - R.L2 ** 2) / (2 * R.L1 * far); return S + d * R.L1 * ca + (pole - d * pole.dot(d)).normalized() * R.L1 * math.sqrt(max(0., 1 - ca * ca))
SQUASH = .010
def elbow_seat(x, y, r=.026):
    '手肘搁在这儿，底下的东西有多高；(高度, 高低差多少)。高低差大 = 压在书边上'
    if not R.TOP: return 0., 0.
    lo, hi = R.TOP.around(x, y, r); return R.TOP.around(x, y, r * .7, True)[1], hi - lo
def elbow_low(side):
    '手肘附近最低点比肘关节低多少。袖子垂下来的部分会被压扁一点（页面的 layClothOnDesk），但不能整片压平，所以最多让它陷 SQUASH。皮肤被袖子盖住、模型里没有的，按胳膊粗细（26 毫米）算'
    co = R.body_now(); arm = np.isin(R.vpart, [side + 'f', side + 'u']); e = np.array(R.info[side]['elbow']); near = np.linalg.norm(co - e, axis=1) < .075; p, c = co[arm & near & R.bare], co[arm & near & ~R.bare]
    skin = float(e[2] - p[:, 2].min()) if len(p) > 12 else 0.
    if not len(c): return max(skin, .026)
    cloth = float(e[2] - c[:, 2].min()); return max(skin, cloth - min(SQUASH, max(.001, cloth - .026)))          # 紧袖子弯起来，布离关节不到 26 毫米：照布算，不然手肘悬在桌面上
DESKH = {s: dict(v) for s, v in HOME.items()}; REST = CFG.get('rest'); YIELD = None; CHINS = {}
def lower(side, P, gap, lo=-.02, hi=.16):
    '从上往下放，放到刚好碰到（gap 是离得最近的地方有多远）'
    for _ in range(12):
        m = (lo + hi) / 2; R.arm(side, P['w'] + Z * m, P['hd'], P['palm'], P['pole'], P['curl'], P['thumb'], P['spread'], guard=False); lo, hi = (lo, m) if gap() > .0014 else (m, hi)
    return dict(P, w=P['w'] + Z * hi)
def over(bottom, body=False):
    '离下面那只手、小臂（连袖子）和桌面多远；body：离身体多远，不看桌面。负数 = 陷进去'
    co = R.body_now(); tree = BVHTree.FromPolygons(co.tolist(), [p for p, k in R.polys if k in (bottom + 'h', bottom + 'f') or body and k in ('T', 'leg')])
    def far(p):
        d = 9.
        for a, u in zip(p, R.under(p) if len(p) else ()):
            q = V(a); r = tree.find_nearest(q, .05); d = min(d, a[2] - u if a[1] < R.EDGE + .004 and not body else 9.)
            if r[0] is not None: d = min(d, r[3] if (q - r[0]).dot(r[1]) > 0 else -r[3])
        return d
    return far
def against(side, P, far, part=lambda w: w >= 0):
    '手心朝着自己，从前面往身上贴，贴到刚好碰到'
    lo, hi = -.06, .10
    for _ in range(12):
        m = (lo + hi) / 2; R.arm(side, P['w'] - Y * m, P['hd'], P['palm'], P['pole'], P['curl'], P['thumb'], P['spread'], guard=False); lo, hi = (lo, m) if far((lambda q: q[0][part(q[1])][::2])(R.hand(side))) > .0016 else (m, hi)
    return dict(P, w=P['w'] - Y * hi)
def rest_hand(side, spec):
    """spec = (x, y, 手指朝向 x, 手指朝向 y, 样子)。flat 平放，paw 松松攥着、手心朝下，side 侧放、手指松松蜷着，front 垂在身前"""
    x, y, dx, dy, kind, *more = spec; g = SG[side]; pole = V((g * 1., .30, -.45)) if abs(dx) > .6 else POLE[side]
    if kind == 'flat': return R.settle(side, (x, y), V((dx, dy, .05)).normalized(), V((-g * .05, 0, -1)).normalized(), pole, [22, 8, 10, 12, 25], base=(12, 16, 9))
    far = lambda: min(R.desk_gap(side), R.desk_gap(side, True))
    if kind == 'paw': return lower(side, P_(V((x, y, DESK + .05)), V((dx, dy, -.10)), V((-g * .10, 0, -1)), pole, curlall(46, 62, 34, .03), TH(20, 16, 14, 10, 0), .5), far)
    if kind == 'side': return lower(side, P_(V((x, y, DESK + .06)), V((dx, dy, -.13)), V((-g * .76, .06, -.64)), pole, curlall(15, 24, 14, .22), TH(24, 14, 12, 10), 1.2), far)
    if kind == 'front': return against(side, P_(V((x, y, more[0])), V((dx, dy, more[1])), V((0, 1, -.15)), V((g * 1., .55, -.55)), curlall(10, 14, 9, .05), TH(18, 2, 10, 8), .6), over('', True))
def rest_fore(side, spec):
    """整条小臂搁在桌上。spec = (手肘的 y, 小臂往里斜多少度, 手指朝向 x, y, 'fore', 手的样子)。
    手肘在哪由肩膀和上臂长度定：压在桌面上、朝外；手腕在手肘前面一条小臂远的地方"""
    ey, az, dx, dy, _, kind = spec; g = SG[side]; S_ = R.pb[B(side + '_UpperArm')].head.copy(); r = .034; d = V((-g * math.sin(math.radians(az)), -math.cos(math.radians(az)), 0)); zw = DESK + .028
    for _ in range(4):
        up = elbow_seat(S_.x + g * .06, ey)[0]; ez = DESK + r + up; rho2 = R.L1 ** 2 - (S_.z - ez) ** 2 - (ey - S_.y) ** 2; E = V((S_.x + g * math.sqrt(max(0., rho2)), ey, ez)); w = E + d * math.sqrt(R.L2 ** 2 - (zw - ez) ** 2); w.z = zw; pole = E - S_
        if kind == 'flat': P = R.settle(side, (w.x, w.y), V((dx, dy, .03)).normalized(), V((-g * .05, 0, -1)).normalized(), pole, [22, 8, 10, 12, 25], base=(12, 16, 9))
        else:
            C, T_, pm, hz = dict(soft=(curlall(24, 32, 20, .08), TH(26, 12, 14, 12, 0), (-g * .22, 0, -1), -.02), paw=(curlall(46, 62, 34, .03), TH(20, 16, 14, 10, 0), (-g * .10, 0, -1), -.06), side=(curlall(26, 34, 20, .12), TH(30, 6, 12, 10), (-g * .85, .1, -.50), -.02))[kind]
            P = lower(side, P_(V((w.x, w.y, DESK + .05)), V((dx, dy, hz)), V(pm), pole, C, T_, .8), lambda: R.desk_gap(side))
        zw = P['w'].z; R.arm(side, P['w'], P['hd'], P['palm'], pole, P['curl'], P['thumb'], P['spread'], guard=False); R.upd(); r = elbow_low(side) + .0015
    print('FORE', side, '肘', pv(E), '够得着' if rho2 > 0 else '!! 够不着', round(rho2, 4), '肩', pv(S_), '腕', pv(P['w']), '肘下', round(r * 1000), '袖离桌', round(R.desk_gap(side, True) * 1000, 1), R.info[side]['bend'], R.info[side]['twist']); return dict(P, pole=pole, E=E, er=r)
def seat_pole(side, w, r=.034):
    S_ = R.pb[B(side + '_UpperArm')].head; return elbow_on(side, S_, w, r)[0] - S_
def rest_over(side, spec, other):
    '这只手搭在另一只手（或者小臂）上：掌心先放到碰着，四指再各自弯下去贴住。over 后面可以再写四指张开多少'
    o = HOME[other]; R.arm(other, o['w'], o['hd'], o['palm'], o['pole'], o['curl'], o['thumb'], o['spread'], guard=False); R.upd()
    if spec[4] == 'front': far = over(other, True); P = against(side, P_(V((spec[0], spec[1], spec[5])), V((spec[2], spec[3], spec[6])), V((0, 1, -.15)), V((SG[side] * 1., .55, -.55)), curlall(3, 4, 2), TH(16, -10, 6, 4), .6), far, lambda w: w == 0)
    else: P = P_(V((spec[0], spec[1], DESK + .05)), V((spec[2], spec[3], -.04)), V((-SG[side] * .06, 0, -1)), V((SG[side] * 1., .30, -.45)) if abs(spec[2]) > .6 else POLE[side], curlall(4, 5, 3), TH(16, 8, 10, 8), spec[5] if len(spec) > 5 else 1.2); P['pole'] = seat_pole(side, P['w']) if BODY else P['pole']; far = over(other); P = lower(side, P, lambda: far((lambda q: q[0][q[1] == 0][::2])(R.hand(side))))
    R.arm(side, P['w'], P['hd'], P['palm'], P['pole'], P['curl'], P['thumb'], P['spread'], guard=False); c = dict(P['curl'])
    for i, f in enumerate(R.FN):
        lo, hi = 0., 3.4; b = (11, 15, 9)
        for _ in range(9): m = (lo + hi) / 2; c[f] = tuple(a * m for a in b); p, w = R.hand_pts(side, c, P['thumb'], P['spread']); lo, hi = (m, hi) if far(p[R.finger_part(i)(w)]) > .0014 else (lo, m)
        c[f] = tuple(a * min(lo, 2.2) for a in b)
    P['curl'] = c
    for rad in range(16, 41, 3):          # 拇指尽量并着，碰到食指就张开一点
        q = [rad, 8, 10, 8, 10]; lo, hi = -14., 34.
        for _ in range(9):
            q[1] = (lo + hi) / 2; p, w = R.hand_pts(side, c, TH(*q), P['spread']); lo, hi = (q[1], hi) if far(p[(w >= 1) & (w <= 3)]) > .0016 else (lo, q[1])
        P['thumb'] = TH(rad, lo, 10, 8, 10)
        if R.self_gap(side, c, P['thumb'], P['spread'])[0] > .0004: break
    return clear(side, other, P, -Y if spec[4] == 'front' else Z)
def clear(side, other, P, way):
    '两只手、两截小臂互相查一遍，还有陷进去的就再让开一点'
    for i in range(16):
        R.arm(side, P['w'], P['hd'], P['palm'], P['pole'], P['curl'], P['thumb'], P['spread'], guard=False); R.upd(); co = R.body_now(); a, b = [side + 'h', side + 'f'], [other + 'h', other + 'f']; g = max(R.inside(co, a, b, 1), R.inside(co, b, a, 1))
        if g < .0012: break
        P['w'] = P['w'] + way * max(.0008, g * .6)
        if BODY: P['pole'] = seat_pole(side, P['w'], P.get('er', .034))
    P['w'] = P['w'] + way * REST.get('gap', 0.); print('CLEAR', side, i, round(g * 1000, 1)); return P
def rest_seat(side, P):
    '搭在另一只手上的那条胳膊：手肘也要压在桌上'
    S_ = R.pb[B(side + '_UpperArm')].head.copy(); r = .034
    for _ in range(4): E, miss = elbow_on(side, S_, P['w'], r + elbow_seat(S_.x + SG[side] * .06, S_.y - .1)[0]); R.arm(side, P['w'], P['hd'], P['palm'], E - S_, P['curl'], P['thumb'], P['spread'], guard=False); R.upd(); r = elbow_low(side) + .0015
    print('SEAT', side, '肘', pv(E), '差', round(miss * 1000, 1), '腕', pv(P['w']), R.info[side]['bend'], R.info[side]['twist']); return dict(P, pole=E - S_, E=E, er=r)
if REST:
    _top = REST.get('top'); L_.name = 'sit_idle'; torso(0, 10)
    for _s in sorted('LR', key=lambda s: s == _top): HOME[_s] = rest_over(_s, REST[_s], 'L' if _s == 'R' else 'R') if _s == _top else rest_fore(_s, REST[_s]) if REST[_s][4] == 'fore' else rest_hand(_s, REST[_s])
    if _top and BODY: HOME[_top] = rest_seat(_top, HOME[_top])
    SPOT = {s: HOME[s]['w'].copy() for s in 'LR'}
    if _top: YIELD = (_top, 'L' if _top == 'R' else 'R', HOME[_top], dict(DESKH[_top] if BODY else rest_hand(_top, REST['aside']) if 'aside' in REST else DESKH[_top]))
    if BODY:
        [R.arm(s, HOME[s]['w'], HOME[s]['hd'], HOME[s]['palm'], HOME[s]['pole'], HOME[s]['curl'], HOME[s]['thumb'], HOME[s]['spread'], guard=False) for s in 'LR']; R.upd(); _c = R.body_now(); print('互查', {f'{a}-{b}': (round(R.inside(_c, [a], b.split('+'), 1) * 1000, 1), R.hit) for a, b in (('Lh', 'Rh+Rf'), ('Rh', 'Lh+Lf'), ('Lf', 'T+Rf'), ('Rf', 'T+Lf'), ('Lh', 'T'), ('Rh', 'T'))}, '躯干离桌沿', round((R.EDGE - float(_c[R.trunk][(_c[R.trunk][:, 2] < DESK + .01) & (_c[R.trunk][:, 2] > DESK - .03), 1].min())) * -1000))
    print('REST', {s: (pv(HOME[s]['w']), {f: [round(a) for a in c] for f, c in HOME[s]['curl'].items()}, '腕弯', R.info[s]['bend'], '拧', R.info[s]['twist'], '肘', pv(R.info[s]['elbow']), '小臂离桌', round(R.desk_gap(s, True) * 1000, 1)) for s in 'LR'}, '肩', pv(R.pb[B('L_UpperArm')].head), '桌沿', round(R.EDGE, 3))
def yielding(fn, D, n, loop):
    """两只手叠着的人：下面那只要动，上面那只先抬起来让到一边，等它回来了再搭上去。先空跑一遍，记下下面那只什么时候走、什么时候回"""
    if not YIELD or loop: return fn
    top, bottom, cover, aside = YIELD; aside = next((C['other'] for (sd, *_), C in CHINS.items() if sd == bottom and 'other' in C and CFG.get('chin_stay') and L_.name in ('sit_chin', 'sit_think', 'sit_doze')), aside); w0 = HOME[bottom]['w']; off = []
    for i in range(n + 1): L_.i, L_.pin = i, {}; fn(i / FPS, D); off.append((R.pb[B(bottom + '_Hand')].head - w0).length)
    away = [i for i, d in enumerate(off) if d > .004]; L_.st = {}
    print('YIELD', L_.name, '下面那只手最远挪了', round(max(off), 3))
    if max(off) < .030: return fn          # 只是跟着身体晃一晃，不用让
    a0, a1 = max(13, away[0] + 1), min(n - 13, away[-1] + 1)
    if L_.name == 'sit_stretch' and REST[top][4] == 'front': aside = dict(cover, w=cover['w'] + V((SG[top] * .05, -.05, .02)))          # 两只手都举起来，不用往台面上让
    u0, u1 = max(0, a0 - 14), min(n, a1 + 15)
    def go(t, D):
        i = t * FPS; k = mj((i - u0) / (a0 - u0)) * (1 - mj((i - a1) / (u1 - a1))); HOME[top] = mixP(cover, aside, k); HOME[top].update({a: cover[a] for a in ('E', 'er') if a in cover}); HOME[top]['w'] = HOME[top]['w'] + (-Y if REST[top][4] == 'front' else Z - Y * REST.get('ahead', .0)) * (REST.get('lift', .052) if BODY else .034) * max(0., math.sin(math.pi * k)) ** (.55 if BODY else .45)
        try: return fn(t, D)
        finally: HOME[top] = cover
    return go
PINCH = {}
def pinch_kind(name, thick, **curl): PINCH[name] = dict(curl=curl, thumb=pinch_thumb(curl, 1., thick), thick=thick)
pinch_kind('pen', .0085, Index=(44, 46, 20), Middle=(56, 54, 30), Ring=(66, 62, 36), Little=(70, 64, 38)); pinch_kind('light', .0040, Index=(44, 44, 20), Middle=(42, 44, 22), Ring=(33, 34, 18), Little=(25, 28, 14)); pinch_kind('ear', .0045, Index=(40, 50, 24), Middle=(50, 54, 28), Ring=(57, 58, 32), Little=(60, 60, 34))      # ear：捏杯耳，后三指收着
_off = {}
def pinch_off(side, kind):
    '捏住的那一点在手的坐标里的位置（x 手指方向 y 掌心 z 叉乘）'
    if (side, kind) not in _off:
        S = PINCH[kind]; hd, pm = V((0, -1, 0)), V((0, 0, -1)); R.torso(0, 10); R.armik(side, V((SG[side] * .15, -.30, DESK + .15)), POLE[side], hd, pm); R.fingers(side, S['curl'], 1., S['thumb']); R.upd()
        a, b = R.pad(side, 'Index'), R.pad(side, 'Thumb'); M_ = basis(hd, pm); _off[side, kind] = M_.transposed() @ ((a + b) / 2 - R.pb[B(side + '_Hand')].head); print('PINCH', side, kind, pv(_off[side, kind]), '两指相距', round((a - b).length * 1000, 1), 'mm')
    return _off[side, kind]
def pinch_at(side, c, hd, palm, kind='light', pole=None, curl=None, thumb=None, spread=1.):
    '手指捏在 c 点、手朝 hd、掌心朝 palm 时整只手怎么摆'
    S = PINCH[kind]; hd = V(hd).normalized(); palm = V(palm); palm = (palm - hd * palm.dot(hd)).normalized(); return P_(V(c) - basis(hd, palm) @ pinch_off(side, kind), hd, palm, pole or POLE[side], curl or S['curl'], thumb or S['thumb'], spread)

# ================================================================ 大家都会的动作（按各人的胳膊长短、性格调）
STYLE = dict(happy='clasp', angry='cross', wave=1., tilt=6, energy=1.); STYLE.update(CFG.get('style', {})); CUFF = CFG.get('cuff', 0.)      # 袖口宽的人合掌、拍手时手腕要分开一些
FRONTC = lambda dy, dz: chestM() @ (R.REST[B('C_UpperChest')].translation + V((0, FRONT - dy - R.REST[B('C_UpperChest')].translation.y, dz)))
WINDOW = V(CFG.get('window', (-1.3, 2.2, 1.5))); LOOKDOWN = V(CFG.get('lookdown', (.075, -.42, DESK + .007)))

_apart = {}
def apart(key, pair):
    '两只手掌合到刚好碰上时，每只手还要多让开多少。pair(x) 给两只手的姿势；每个人手的厚薄不一样，用网格量'
    if key not in _apart:
        md, L_.mode = L_.mode, 'raw'; lo, hi = -.010 - CUFF, .026
        for _ in range(8):
            m = (lo + hi) / 2
            for S, P in pair(m).items(): R.arm(S, P['w'], P['hd'], P['palm'], P['pole'], P['curl'], P['thumb'], P['spread'], guard=False)
            R.upd(); co = R.body_now(); lo, hi = (m, hi) if max(R.inside(co, ['Lh'], ['Rh'], 1, bare=True), R.inside(co, ['Rh'], ['Lh'], 1, bare=True)) > .0006 else (lo, m)
        _apart[key] = hi; L_.mode = md; print('APART', key, round(hi * 1000, 1), R.hit)
    return _apart[key]
def curl_add(c, d, ks=(1., .8, .4)): return {f: tuple(a + d[i] * k for a, k in zip(c[f], ks)) for i, f in enumerate(R.FN)}
_ride = {}
def ride(b, c):
    '搭在小臂上的那一点，这一刻比静止时挪了多少。搭在手背上的不用：下面那只手是不动的'
    m = R.pb[B(b + '_LowerArm')].matrix
    if b not in _ride:
        e, w = m.translation, R.pb[B(b + '_Hand')].head; on = (c - e).dot((w - e).normalized()) < (w - e).length - .02; _ride[b] = (m.inverted() @ c) if on else None
    return V((0, 0, 0)) if _ride[b] is None else m @ _ride[b] - c
def idle_hands(t, D):
    """静坐 24 秒里手上的小动作。叠着的：上面那只手指轻轻点几下、抬一抬重新搭好，下面那只不动；
    没叠着的：各自隔一阵挪一挪。离开桌面才移动，不贴着滑"""
    tap = lambda a, b, n, amp: [-amp * max(0, math.sin(2 * math.pi * (t - a) / n - i * .75)) ** 1.5 * bump(t, a, a + .3, b - .4, b) for i in range(4)]; top = REST.get('top'); E = .6 + .4 * STYLE['energy']
    def hand(s, a, b, turn, move, taps=(0, 0, 0, 0), up=.011, by=V((0, 0, 0))):
        '在 a 到 b 秒之间挪到旁边一点'
        H = HOME[s]; k = bump(t, a, a + .7, b - .8, b); u = bump(t, a, a + .28, a + .42, a + .7) + bump(t, b - .8, b - .45, b - .3, b); put(s, dict(H, curl=curl_add(H['curl'], [x - 4 * u for x in taps]), hd=nlerp(H['hd'], (H['hd'] + V((SG[s] * turn, 0, 0))).normalized(), k)), H['w'] + V(move) * k + Z * up * u + by)
    if 'E' in HOME['L'] or 'E' in HOME['R']:          # 小臂搁在桌上：手腕绕着手肘挪一点点，手肘不动
        for s, a, b, c, d, e, n_, amp in (('R', 5.0, 15.2, 4.5, 8.2, 10.6, .62, 10), ('L', 12.2, 22.2, 4.0, 18.9, 20.7, 1.1, 6)):
            H = HOME[s]
            if top and s != top: home(s); continue          # 被压着的那只不动
            k = 0. if top else bump(t, a, a + .7, b - .8, b); top and pinned(s, .6)
            if 'E' not in H: hand(s, a, b, -.16, (.010, -.004, 0), tap(d, e, n_, amp * E)); continue
            u = bump(t, a, a + .28, a + .42, a + .7) + bump(t, b - .8, b - .45, b - .3, b); q = Q(Z, math.radians(-SG[s] * c * k)); put(s, dict(H, pole=rest_pole(s), curl=curl_add(H['curl'], [x - 4 * u for x in tap(d, e, n_, amp * E)]), hd=q @ H['hd'], palm=q @ H['palm']), H['E'] + q @ (H['w'] - H['E']) + Z * .008 * u)
    elif top:
        b = 'L' if top == 'R' else 'R'; put(b, HOME[b]); H = HOME[top]; c = H['w'] + H['hd'] * .075 * KH; hand(top, 5.0, 15.2, .05, (0, 0, .0016), [x + y for x, y in zip(tap(8.2, 10.6, .62, 9 * E), tap(18.9, 20.7, 1.1, 5))], .008, ride(b, c))
    elif REST.get('style') == 'paws':          # 两只爪子轮流轻轻踩两下
        for s, d in (('R', 0.), ('L', .42)):
            H = HOME[s]; z = sum(max(0, math.sin(2 * math.pi * (t - a - d) / .84)) ** 1.4 * bump(t, a + d, a + d + .2, a + 2.3 + d, a + 2.5 + d) for a in (8.2, 18.6)); put(s, H, H['w'] + Z * .012 * z)
    else: o_ = REST.get('out_r'); hand('R', 5.0, 15.2, .08 if o_ else -.16, (-.008, .004, 0) if o_ else (.010, -.004, 0), tap(8.2, 10.6, .62, 13)); hand('L', 12.2, 22.2, -.16, (-.014, -.004, 0), tap(18.9, 20.7, 1.1, 6))
@clip('sit_idle', 24., True)
def idle(t, D):
    "坐着歇着：低头看看桌上、歪头、换个重心、手指点几下、手挪一挪、长长出一口气，24 秒不重样"
    sn = lambda n, p=0.: math.sin(2 * math.pi * n * t / D + p); E = .75 + .25 * STYLE['energy']; dn = track(t, [(2.4, 0.), (3.3, 1.), (4.4, .8), (5.4, 1.), (6.5, 0.)]); cur = track(t, [(7.2, 0.), (8.2, 1.), (9.4, .85), (10.4, 1.), (11.6, 0.)]); mv = bump(t, 12.2, 13.0, 21.0, 22.2); sg = track(t, [(15.6, 0.), (17.0, 1.), (17.4, 1.), (18.6, 0.)]); rel = track(t, [(17.4, 0.), (18.9, 1.), (20.0, .8), (22.6, 0.)]); lk = track(t, [(12.4, 0.), (13.1, 1.), (14.3, 1.), (15.3, 0.)])
    torso(t, D, lean=LEAN + (3 * dn - 5 * sg + 4 * rel + 1.2 * sn(2, .7)) * E, side=(3.2 * sn(1, -.3) + 2.2 * cur - 1.5 * rel) * E, twist=(2.6 * sn(1, 1.2) - 3 * dn + 3.5 * lk) * E, hp=2 + (13 * dn - 6 * sg + 7 * rel - 2 * cur + 9 * lk) * E, hy=(-9 * dn + 13 * cur + 12 * lk - 3 * rel) * E, hr=(9 * cur - 5 * lk + 4 * rel - 2 * dn) * E, shL=(8 * sg - 2.5 * rel + 1.5 * cur, 1.5 * lk), shR=(8 * sg - 2.5 * rel - 1. * cur, 0), hips=(.006 * sn(1, -.1), 0))
    if REST: idle_hands(t, D); return {}
    H = HOME['R']; tap = [-13 * max(0, math.sin(2 * math.pi * (t - 8.3) / .62 - i * .75)) ** 1.5 * bump(t, 8.2, 8.5, 10.2, 10.6) for i in range(4)]; r_ = bump(t, 5.0, 5.6, 14.4, 15.2); ru = bump(t, 5.0, 5.25, 5.35, 5.6) + bump(t, 14.4, 14.75, 14.9, 15.2)
    put('R', dict(H, curl=curl_add(H['curl'], [x - 4 * ru for x in tap]), hd=nlerp(H['hd'], (H['hd'] + V((.22, .0, 0))).normalized(), r_)), H['w'] + V((.014, -.006, 0)) * r_ + Z * .010 * ru)
    H = HOME['L']; lu = bump(t, 12.2, 12.55, 12.75, 13.05) + bump(t, 21.0, 21.45, 21.7, 22.2); put('L', dict(H, curl=curl_add(H['curl'], [-4 * lu - 6 * max(0, math.sin(2 * math.pi * (t - 18.9) / 1.1 - i * .5)) * bump(t, 18.9, 19.2, 20.3, 20.7) for i in range(4)]), hd=nlerp(H['hd'], (H['hd'] + V((-.22, 0, 0))).normalized(), mv)), H['w'] + V((-.030, -.006, 0)) * mv + Z * .012 * lu); return {}

@clip('sit_stretch', 8.0)
def stretch(t, D):
    """像人那样伸懒腰：两手松松握拳收到肩边，往斜上方一撑，胳膊伸得笔直，挺胸后仰，左右各抻一下；
    撑够了手一松，胳膊直着从两边落下来，长出一口气。两手别在头顶扣在一起：头大肩窄，胳膊要么手肘外翻、要么贴着脸夹住脸"""
    e_ = .60 + .40 * min(1.1, STYLE['energy']); st = 1.45 if STAND else 1.          # 稳重的人幅度小一些
    up_ = track(t, [(1.35, 0.), (2.75, 1.), (4.75, 1.), (6.0, 0.)]); hard = bump(t, 2.5, 3.2, 4.3, 4.8); sway = math.sin(2 * math.pi * (t - 2.75) / 2.2) * bump(t, 2.75, 3.3, 4.4, 4.95); out_ = bump(t, 5.0, 5.9, 6.3, 7.6); meet = track(t, [(.3, 0.), (1.25, 1.), (4.9, 1.), (6.6, 0.)])
    torso(t, D, lean=LEAN + 2 * meet * (1 - up_) - 8 * st * e_ * up_ - 2 * hard + 5 * e_ * out_, side=7 * e_ * sway, twist=3 * e_ * sway, hp=2 + 5 * meet * (1 - up_) - 11 * up_ - 5 * hard + 8 * out_, hr=4 * sway + 3 * out_, shL=(3 * meet + 9 * up_ + 3 * hard - 3 * out_ + 3 * sway, 4 * meet * (1 - up_)), shR=(3 * meet + 9 * up_ + 3 * hard - 3 * out_ - 3 * sway, 4 * meet * (1 - up_)), tilt=-3 - 3 * up_, breath=1 - max(meet * .5, up_)); L = R.L1 + R.L2; Rm = chestM().to_3x3()
    rel = curlall(14, 20, 12, .10); loose = mixc(rel, FIST, .72); loose_t = fist_in(side_thumb, FIST_T, .72)
    for S, g in SG.items():
        u = t - LATE[S] * .6; H = HOME[S]['w']; sh = R.pb[B(S + '_UpperArm')].head.copy(); far = lambda x, y, z, k=1.: sh + (Rm @ V((g * x, y, z))).normalized() * L * k
        near = sh + Rm @ V((g * (.085 + CUFF), -.135, .015)) * KA; v = CFG.get('stretch_wide', .42) - .05 * g * sway; reach = 1.035 + .012 * hard + .012 * g * sway; top = far(v, -.16, .87, reach)
        up0 = [(.72, H.lerp(near, .42) + V((g * .075, -.045, 0)))] if REST and REST[S][4] == 'front' else []
        w = bez(u, [(.30, H), *up0, (1.30, near), (1.45, near), (2.70, top)]) if u < 2.70 else top if u < 4.80 else bez(u, [(4.80, top), (5.45, far(.90, -.34, .26, .985)), (6.10, H + (V((g * .17, -.045, .16)) if REST and REST[S][4] == 'front' else V((g * (.03 if STAND else .070), .03 if STAND else .01, .170 if STAND else .100)))), (6.85, H)])
        kf = track(u, [(.30, 0.), (1.15, 1.), (5.0, 1.), (6.8, 0.)]); rise = track(u, [(1.45, 0.), (2.60, 1.)]); part_ = track(u, [(4.75, 0.), (5.6, 1.)]); grip = track(u, [(.5, 0.), (1.2, 1.), (4.55, 1.), (5.15, 0.)])
        hd = Rm @ nlerp(V((-g * .10, -.25, .96)), V((g * (v - .12), .02, .90)), rise); palm = Rm @ nlerp(V((-g * .75, -.60, 0)), V((-g * .35, -.93, 0)), rise); hd = nlerp(hd, V((g * .55, -.35, .76)), part_); palm = nlerp(palm, V((-g * .20, -.80, -.55)), part_); palm = (palm - hd * palm.dot(hd)).normalized()
        po = V((g * .8, .25, -1.)).lerp(V((g * 1., .35, -.30)), rise * (1 - part_)); pinned(S, near1(kf) * .4)
        pose(S, P_(w, hd, palm, po, mixc(rel, loose, grip), mixt(side_thumb, loose_t, grip), 1.5 * (1 - grip)), kf, w)
    return dict(open=(.25 + .37 * e_) * bump(t, 2.5, 3.2, 4.4, 5.0) + .20 * bump(t, 5.0, 5.3, 5.6, 6.0), close=max(track(t, [(1.7, 0.), (2.5, 1.), (4.7, 1.), (5.3, 0.)]), .95 * bump(t, 5.9, 6.05, 6.2, 6.4)), smile=bump(t, 5.0, 5.8, 7.0, 7.8), gaze=(0, LOOKDOWN))

@clip('sit_window', 8.4)
def window(t, D):
    g = 1 if WINDOW.x < 0 else -1; k = track(t, [(.4, 0.), (1.7, 1.), (6.3, 1.), (7.6, 0.)]); kh = track(t, [(.25, 0.), (1.25, 1.), (6.2, 1.), (7.2, 0.)]); d = bump(t, 3.2, 4.0, 5.0, 5.8); sg = bump(t, 1.9, 2.9, 3.1, 4.4)
    torso(t, D, lean=LEAN - 3 * k - 2 * sg, twist=-CFG.get('win_twist', 26) * k * g, side=-3 * k * g, hp=2 - 5 * kh - 3 * d - 2 * sg, hy=(-CFG.get('win_head', 42) * kh + 5 * d) * g, hr=(-5 * kh - 4 * d) * g, shL=(3 * sg, 6 * k * g), shR=(3 * sg, -5 * k * g), hips=(-.004 * k * g, 0)); a, b = ('L', 'R') if g > 0 else ('R', 'L'); G = SG[a]; H = DESKH[a]; tap = [-9 * max(0, math.sin(2 * math.pi * (t - 3.4) / .7 - i * .7)) * bump(t, 3.4, 3.7, 4.9, 5.3) for i in range(4)]
    if YIELD or BODY: home(b); home(a); return dict(gaze=(kh, WINDOW), smile=d * .5)
    pose(a, P_(H['w'] + V((-G * CFG.get('window_x', .055), .010, 0)), V((-G * .62, -.76, .05)), V((-G * .06, 0, -1)), POLE[a], curl_add(H['curl'], tap), flat[a], 2.), k, lift=.010); home(b); return dict(gaze=(kh, WINDOW), smile=d * .5)

@clip('sit_wave', 4.2)
def wave(t, D):
    "小臂带着手左右摆，手掌比小臂慢半拍"
    E = STYLE['wave']; k = track(t, [(.15, 0.), (.95, 1.), (2.8, 1.), (3.7, 0.)]); e = bump(t, .75, 1.15, 2.45, 2.95); fq = 1.55 + .35 * E; a = math.sin(2 * math.pi * fq * (t - .85)) * e * min(1.2, .4 + .6 * E); torso(t, D, lean=LEAN - 3 * k * E, hp=2 - 2 * k, hr=-7 * k + 1.2 * a, side=-2 * k * E - .8 * a, twist=3 * k, shR=(4 * k + .8 * a, 3 * k))
    sh = R.pb[B('R_UpperArm')].head; w = sh + V((-.135 - .036 * a, -.185, (.105 if E > .6 else .03) + .05 * max(0, E - 1) - .008 * a * a)) * KA; P = P_(w, V((-.10 - .20 * a, -.10, 1)), V((.05, -1, -.10)), V((-.75, .05, -1)), curlall(8, 11, 7), open_thumb, 3.5)
    H = HOME['R']['w']; pose('R', P, k, H.lerp(w, k) + V((-.05, -.03, .0)) * math.sin(math.pi * k)); home('L'); return dict(smile=k * min(1, .3 + .7 * E), gaze=(0, LOOKDOWN))

@clip('sit_happy', 4.6)
def happy(t, D):
    st = STYLE['happy']; k = track(t, [(.1, 0.), (.85, 1.), (3.3, 1.), (4.3, 0.)]); e = bump(t, .7, 1.1, 2.7, 3.2)
    if st == 'fists':         # 两只拳头在胸前上下晃，整个人跟着颠
        bob = lambda u: math.sin(2 * math.pi * 2.0 * (u - .7)) * e; s = bob(t); torso(t, D, lean=LEAN - 3 * k, side=3 * math.sin(2 * math.pi * 1.0 * (t - .7)) * e, twist=2 * math.sin(2 * math.pi * 1.0 * (t - .8)) * e, hp=2 - 6 * k + 3 * s, hr=5 * k, shL=(8 * k + 4 * s, 3 * k), shR=(8 * k + 4 * s, 3 * k), breath=1 - .6 * k)
        for S, g in SG.items():
            kk = track(t - LATE[S] * .7, [(.1, 0.), (.85, 1.), (3.3, 1.), (4.2, 0.)]); w = FRONTC(.105 * KA, -.055 + .022 * bob(t - .04 - LATE[S] * .5)) + V((g * .115, 0, 0)); P = P_(w, V((-g * .34, -.52, .80)), V((-g * .66, .66, .15)), V((g * 1., .0, -1)), FIST, FIST_T, 0.); P['fist'] = 1; H = HOME[S]['w']; pose(S, P, kk, H.lerp(w, kk) + V((g * .03, -.03, .02)) * math.sin(math.pi * kk))
        return dict(smile=k)
    if st == 'cover':         # 右手松松掩着嘴笑，头偏开一点
        s = math.sin(2 * math.pi * 2.6 * (t - .9)) * e; torso(t, D, lean=LEAN + 1 * k, side=2 * k, twist=5 * k, hp=2 + 7 * k + 1.4 * s, hy=9 * k, hr=6 * k, shL=(2.2 * s * k, 0), shR=(4 * k + 2.2 * s * k, 5 * k), breath=1 - .5 * k); M_ = headM(); Rm = M_.to_3x3(); c = M_ @ (R.MOUTH + V((-.022, -.052, -.030)))
        P = P_(c, Rm @ V((.62, -.10, .78)), Rm @ V((-.05, 1, .10)), V((-.8, -.1, -1)), curlall(20, 28, 16, .12), side_thumb, 1.5); P['w'] = c - P['hd'] * .080 * KH; pinned('R', near1(k) * .8); H = HOME['R']['w']; pose('R', P, k, H.lerp(P['w'], k) + V((-.03, -.07, .0)) * math.sin(math.pi * k)); home('L'); return dict(smile=k, close=.55 * e, gaze=(0, LOOKDOWN))
    s = math.sin(2 * math.pi * .95 * (t - .7)) * e; s2 = (.5 - .5 * math.cos(2 * math.pi * 1.9 * (t - .7))) * e; torso(t, D, lean=LEAN - 4 * k + 1.5 * s2, side=6 * s, twist=3 * s, hp=2 - 5 * k + 2.5 * s2, hr=STYLE['tilt'] * k + 7 * s, shL=(6 * k, 4 * k), shR=(6 * k, 4 * k), breath=1 - .5 * k); Rm = chestM().to_3x3(); c = FRONTC(CFG.get('clasp', .100) + .022, .030 + .016 * s2)
    mk = lambda x: {S: P_(c + Rm @ V((g * (.0285 + CUFF + x), .030, -.065 * KH)), Rm @ V((-g * (.085 + CUFF * 9), -.50, .86)), Rm @ V((-g, 0, -.02 - CUFF * 9)), V((g * .9, -.05, -.8)), curlall(5, 7, 4), pray_thumb, .8) for S, g in SG.items()}
    for S, P in mk(apart('happy', mk)).items():
        g = SG[S]; w = P['w']; pinned(S, near1(k, .6)); H = HOME[S]['w']; pose(S, P, k, H.lerp(w, k) + V((g * .05, -.02, .03)) * math.sin(math.pi * k))
    return dict(smile=k)

@clip('sit_sad', 5.6)
def sad(t, D):
    po = {s: POLE[s] + V((SG[s] * CFG.get('sad_out', 0.), 0, CFG.get('sad_out', 0.))) for s in 'LR'}          # 手肘往外撑多少：肩膀低的人手收到胸前时，手肘会压进桌面
    k = track(t, [(.1, 0.), (1.3, 1.), (4.2, 1.), (5.4, 0.)]); q = bump(t, 1.6, 2.2, 2.8, 3.6); x = CFG.get('sad_x', 0.); y_ = CFG.get('sad_y', 0.); rub = math.sin(2 * math.pi * (t - 1.7) / 1.5) * bump(t, 1.7, 2.1, 3.6, 4.1)
    torso(t, D, lean=LEAN + CFG.get('sad_lean', 7) * k, side=-2 * k, hp=2 + 17 * k + 3 * q, hy=-6 * k + 1.5 * rub, hr=-5 * k, shL=(-3 * k + 4 * q, 5 * k), shR=(-3 * k + 4 * q, 5 * k), breath=1 + .6 * k); kl = track(t - .15, [(.1, 0.), (1.3, 1.), (4.0, 1.), (5.1, 0.)]); pinned('R', near1(k) * .8); pinned('L', near1(k) * .8)
    if BODY: home('L'); home('R'); return dict(gaze=(k * .8, LOOKDOWN + V((-.05, .02, 0))))
    if YIELD:
        b = YIELD[1]; H = HOME[YIELD[0]]; home(b); f_ = REST[YIELD[0]][4] == 'front'; put(YIELD[0], dict(H, hd=(H['hd'] + V((0, (0 if f_ else .10) * rub, (.05 if f_ else 0) * rub))).normalized()), H['w'] + (-Y * .004 * k if f_ else Z * .0012 * abs(rub))); return dict(gaze=(k * .8, LOOKDOWN + V((-.05, .02, 0))))
    pose('R', P_(V((-.082 - x, -.288 + y_, DESKH['R']['w'].z + .004)), V((.55, -.83, .05)), V((.08, 0, -1)), po['R'], DESKH['R']['curl'], flat['R'], 1.), k, lift=.012); pose('L', P_(V((.073 + x, -.315 + y_, DESKH['L']['w'].z + .041)) + V((.004, .003, 0)) * rub, V((-.70, -.70, .02)), V((-.26, .0, -1)), po['L'], curlall(12, 16, 10), TH(30, -10, 10, 8, -10), 1.), kl, lift=.022)
    return dict(gaze=(k * .8, LOOKDOWN + V((-.05, .02, 0))))

@clip('sit_clap', 4.4)
def clap(t, D):
    E = STYLE['energy']; k = track(t, [(.1, 0.), (.75, 1.), (3.2, 1.), (4.1, 0.)]); e = bump(t, .6, .8, 3.0, 3.25); f = 2.0 + .6 * E; gap = (.5 + .5 * math.cos(2 * math.pi * f * (t - .8))) * e + (1 - e) * .6; b = math.sin(math.pi * f * (t - .8)) * e
    torso(t, D, lean=LEAN - 3 * k, side=2 * b * E, hp=2 - 4 * k + 1.5 * (1 - gap) * e, hr=5 * k + 2 * b, shL=(4 * k + 2 * gap * e, 4 * k), shR=(4 * k + 2 * gap * e, 4 * k), breath=1 - .5 * k); Rm = chestM().to_3x3(); c = FRONTC(CFG.get('clasp', .100), -.02 + .006 * b)
    mk = lambda x, gap=0.: {S: P_(c + Rm @ V((g * (.0235 + CUFF + x + .062 * gap), .030, (-.055 - g * .012) * KH)), Rm @ V((-g * (.10 - .16 * gap + CUFF * 9), -.45, .88)), Rm @ V((-g, 0, -.02 + .10 * gap - CUFF * 9)), V((g * .9, -.05, -.8)), curlall(6 + 5 * gap, 8, 5), pray_thumb, 1.5) for S, g in SG.items()}
    for S, P in mk(apart('clap', mk), gap).items():
        g = SG[S]; w = P['w']; pinned(S, near1(k, .5) * .75); H = HOME[S]['w']; pose(S, P, k, H.lerp(w, k) + V((g * .05, -.02, .03)) * math.sin(math.pi * k))
    return dict(smile=k)

@clip('sit_shrug', 3.8)
def shrug(t, D):
    k = track(t, [(.1, 0.), (.80, 1.), (2.1, 1.), (3.4, 0.)]); q = bump(t, .35, .85, 1.5, 2.3)
    torso(t, D, lean=LEAN - 4 * k, hp=2 - 1 * k + 3 * q, hr=9 * k, hy=-3 * k, side=2 * k, shL=(13 * q, 0), shR=(13 * q, 0), breath=1 - .5 * k)
    for S, g in SG.items():
        kk = track(t - LATE[S] * .8, [(.1, 0.), (.80, 1.), (2.1, 1.), (3.3, 0.)]); H = HOME[S]; w = V((g * .240 * KA, -.262 * KA, DESK + (.140 if not STAND else .12) + .016 * q - (.014 if g > 0 else 0))); P = P_(w, V((g * .62, -.76, .10)), V((-g * .42, -.34, .84)), V((g * .7, .5, -1)), curlall(14, 20, 12, .16), TH(40, 16, 8, 8), 3.); mid = V((-g * .95, -.10, .05)).normalized()
        pl = nlerp(H['palm'], mid, min(1, kk * 2)) if kk < .5 else nlerp(mid, P['palm'], kk * 2 - 1); X_ = mixP(H, P, kk); X_['palm'] = pl; put(S, X_)
    return {}

def rest_down(side, P):
    '把手放低到刚好挨着桌面（拳头杵在桌上用）'
    for _ in range(3): R.arm(side, P['w'], P['hd'], P['palm'], P['pole'], P['curl'], P['thumb'], P['spread'], guard=False); R.upd(); P['w'] = P['w'] + Z * (.0012 - R.desk_gap(side))
    return P['w']
FISTW = {}
CROSS = {}
def cross_solve():
    """抱着胳膊：左小臂平放在桌上，右手搭在左小臂上、四指顺着弯下去。在小臂上找一处手腕弯得最少、右小臂又不碰左臂和身体的位置"""
    if CROSS: return CROSS
    cx = CFG.get('cross', (.0, .013)); torso(3., 6., lean=LEAN + 7, twist=-6, shL=(5, 8), shR=(5, 8), breath=1.)
    L = P_(V((-.045, -.300 - cx[0], DESK + .030)), V((-.985, -.05, -.02)), V((-.04, .10, -1)), V((.9, -.1, -.5)), curlall(10, 14, 8), side_thumb, 1.); put('L', dict(L, free=1.)); R.upd(); co = R.body_now(); E = R.info['L']['elbow']; W = R.pb[B('L_Hand')].head.copy()
    from mathutils.bvhtree import BVHTree
    tree = BVHTree.FromPolygons(co.tolist(), [p for p, k in R.polys if k in ('Lf', 'Lu', 'Lh')])
    def gap(part=None):
        p, w = R.hand('R'); p = p if part is None else p[part(w)]; best = 9.
        for a in p[::2]:
            r = tree.find_nearest(V(a), .06)
            if r[0] is not None: d = V(a) - r[0]; best = min(best, d.length if d.dot(r[1]) > 0 else -d.length)
        return best
    zero = {f: (4, 6, 4) for f in R.FN}; th = TH(36, 8, 14, 12, -6); pole = V((-.9, -.1, -.5)); found = []
    for u in (.10, .20, .30, .42):
        for ang in (-10, 5, 20, 35):
            for a in (.0, .25, .5):
                n = V((0, -a, 1)).normalized(); hd = V((math.cos(math.radians(ang)), math.sin(math.radians(ang)), 0)); hd = (hd - n * hd.dot(n)).normalized(); c = E.lerp(W, u); go = lambda m: R.arm('R', c - hd * .070 * KH + n * m, hd, -n, pole, zero, th, 2., guard=False); lo, hi = .02, .14
                for _ in range(8): m = (lo + hi) / 2; go(m); R.upd(); lo, hi = (lo, m) if gap(lambda q: q == 0) > .0015 else (m, hi)
                go(hi); R.upd(); e = R.info['R']; b = R.body_now(); bad = max(R.inside(b, ['Rf', 'Rh'], ['T', 'Lf', 'Lu', 'Lh']), 0.); low = max(0., .004 - R.desk_gap('R', fore=True)); far = max(0., e['far'] - .93 * (R.L1 + R.L2)); cost = e['bend'] * .10 + abs(e['twist']) * .02 + bad * 900 + low * 500 + far * 200 + abs(ang - 12) * .03 + hi * 12
                found.append((cost, u, ang, a, hi, hd, n, R.pb[B('R_Hand')].head.copy(), e['bend'], bad))
    # 最好的几个位置再把手指放下去试：四根手指要一起搭着，不能食指翘着、小指垂着；伸直就已经扎进袖子里的不要
    best = None
    for f in sorted(found, key=lambda e: e[0])[:7]:
        cost, u, ang, a, m, hd, n, w, bend, bad = f; R.arm('R', w, hd, -n, pole, zero, th, 2., guard=False); R.upd(); curl = R.drape('R', gap, curlall(12, 18, 11, .03), th, 2., touch=.0018, hi=2.2); s_ = [sum(curl[x]) for x in R.FN]; deep = max(0., -gap(lambda q: q >= 4) - .001); c2 = cost + (max(s_) - min(s_)) * .05 + deep * 900
        if best is None or c2 < best[0]: best = (c2, f, curl)
    _, (cost, u, ang, a, m, hd, n, w, bend, bad), curl = best; mid = [sum(curl[x][j] for x in R.FN) / 4 for j in range(3)]; near_ = lambda v, j: min(max(v, mid[j] - (4, 5, 3)[j]), mid[j] + (4, 5, 3)[j]); curl = {x: tuple(near_(curl[x][j], j) for j in range(3)) for x in R.FN}; R.fingers('R', curl, 2., th); R.upd()
    CROSS.update(L=L, R=dict(w=w, hd=hd, palm=-n, pole=pole, curl=curl, thumb=th, spread=2.)); print('CROSS 代价', round(cost, 2), '处', u, '角', ang, '斜', a, '高', round(m, 3), '腕弯', bend, '进身体', round(bad * 1000, 1), '指离', [round(gap(R.finger_part(k)) * 1000, 1) for k in range(4)], {f: [round(x) for x in c] for f, c in curl.items()}); return CROSS
@clip('sit_angry', 6.0)
def angry(t, D):
    k = track(t, [(.1, 0.), (1.0, 1.), (4.4, 1.), (5.7, 0.)]); hk = track(t, [(.5, 0.), (1.2, 1.), (4.1, 1.), (5.2, 0.)]); q = bump(t, 1.4, 1.75, 2.0, 2.7); peek = bump(t, 2.9, 3.3, 3.9, 4.2); gz = dict(gaze=(hk * (1 - peek) * .9, V((-1.2, -1.2, DESK + .45))))
    if STYLE['angry'] == 'puff':        # 攥着小拳头杵在桌上，肩膀耸着，头扭开
        shake = math.sin(2 * math.pi * 3.2 * (t - 1.2)) * bump(t, 1.2, 1.4, 1.9, 2.3); torso(t, D, lean=LEAN + 5 * k, hp=2 + 4 * hk, hy=(-20 + 14 * peek) * hk, hr=-3 * hk, side=.8 * shake, shL=(9 * k + 3 * q, 3 * k), shR=(9 * k + 3 * q, 3 * k), breath=1 + .9 * k)
        for S, g in SG.items():
            kk = track(t - LATE[S], [(.1, 0.), (.95, 1.), (4.4, 1.), (5.5, 0.)]); w = V((g * .125, -.262, DESK + .030)); P = P_(w, V((-g * .25, -.86, -.44)), V((-g * .80, .20, -.45)), V((g * 1., .3, -.8)), FIST, FIST_T, 0.); P['fist'] = 1; P['w'] = FISTW[S] if S in FISTW else FISTW.setdefault(S, rest_down(S, P)); pose(S, P, kk, lift=.03)
        return gz
    torso(t, D, lean=LEAN + 7 * k, twist=-6 * hk, hp=2 - 9 * hk, hy=(-24 + 15 * peek) * hk, hr=4 * hk, shL=(5 * k + 4 * q, 8 * k), shR=(5 * k + 4 * q, 8 * k), breath=1 + .7 * k); cx = CFG.get('cross', (.0, .013)); tap = [-9 * max(0, math.sin(2 * math.pi * (t - 1.9) / .55 - i * .6)) * bump(t, 1.9, 2.2, 4.0, 4.3) for i in range(4)]; pinned('L', near1(k)); pinned('R', near1(k) * .8)
    C = cross_solve(); kl, kr = ([(.1, 0.), (.9, 1.), (4.55, 1.), (5.7, 0.)], [(.22, 0.), (1.1, 1.), (4.35, 1.), (5.5, 0.)]) if not BODY or YIELD else ([(.28, 0.), (1.05, 1.), (4.50, 1.), (5.30, 0.)], [(.05, 0.), (1.10, 1.), (4.35, 1.), (5.80, 0.)])          # 小臂本来就搁在桌上的：右手先抬起来让开，左臂收进来以后再搭上去
    pose('L', dict(C['L'], free=1.), track(t, kl), lift=.015); pose('R', dict(C['R'], free=1., curl=curl_add(C['R']['curl'], tap)), track(t, kr), lift=.045 if not BODY or YIELD else .100); return gz

# ---------------- 托腮：先在很多种摆法里找一个贴着脸、不碰脖子、手腕弯得最少的 ----------------
def face_part(side, part=None):
    Hi = headM().inverted(); p, w = R.hand(side); p = p[::2] if part is None else p[part(w)]; best = .05
    for a in p:
        q = Hi @ V(a); r = R.faceBVH.find_nearest(q, .05)
        if r[0] is not None: d = q - r[0]; best = min(best, d.length if d.dot(r[1]) > 0 else -d.length)
    return best
def lean_in(t, D, k, sway=0., g=1, both=False, nod=0., body=(21., 0., 0.)):
    'body = (多往前倾多少度, 髋往前挪多少米, 头多低多少度)'
    s = 0 if both else 1; ln, hy_, hp_ = body; low = CFG.get('chin_low', 1.); torso(t, D, lean=LEAN + ln * k + 1.2 * nod, side=CFG.get('chin_side', 6) * k * g * s, twist=-5 * k * g * s, hp=2 - (ln + 4 - hp_) * k + 1.5 * sway + nod * 5.5, hy=(3 * k + 2 * sway) * g * s, hr=(12 * k * s + 2 * sway) * g, shL=((4 if g > 0 or both else low) * k, (17 if g > 0 or both else 3) * k), shR=((4 if g < 0 or both else low) * k, (17 if g < 0 or both else 3) * k), tilt=-3 + 3 * k, hips=(0., hy_ * k))
def other_reach(side, both):
    '托腮时另一条小臂要横放在桌上：那边肩膀太高，手肘就够不着桌面。返回还差多少（折成米，和压桌沿一起算代价）'
    if both or not CFG.get('chin_rest'): return 0.
    S_ = R.pb[B(('R' if side == 'L' else 'L') + '_UpperArm')].head; return max(0., .005 - (R.L1 ** 2 - (S_.z - DESK - CFG.get('chin_er', .036)) ** 2 - (CFG['chin_rest'][0] - S_.y) ** 2)) * 4
def chin_solve(side='L', fist=False, both=False, doze=False):
    """托腮：手贴着脸的样子只和头有关，先在头的坐标里找好；再找身体前倾多少、髋往前挪多少，让手肘正好压在桌面里侧"""
    key = (side, fist, both, doze)
    if key in CHINS: return CHINS[key]
    import itertools
    g = SG[side]; lean_in(4., 9., 1., 0., g, both); M_ = headM(); Rm = M_.to_3x3(); Mi = M_.inverted(); Ri = Rm.transposed(); T_ = TH(*CFG.get('chin_thumb', (36, 24, 10, 8, -5))); base = curlall(20, 28, 18, .12)
    if fist: base = curlall(72, 90, 52, .02); T_ = globals()['fist'](base)
    co = R.body_now(); tree = BVHTree.FromPolygons(co.tolist(), [p for p, k in R.polys if k == 'T']); hands = []; c0 = {f: (4, 6, 4) for f in R.FN} if not fist else base
    grid = (((.044, .054), (.028, .042), ((.02, .32, .94), (.10, .12, .98), (.16, .40, .90)), ((-.96, -.05, .10), (-.86, .22, .35), (-.90, -.20, .30)), (.060,)) if fist else ((.030, .042), (.004, .018), ((.16, .42, .89), (.18, .60, .78), (.24, .74, .62), (.36, .62, .70)), ((-.90, .10, .40), (-.76, .05, .65), (-.55, .10, .83)), (.040, .054)))
    for px, pz, h, pl, back in itertools.product(*grid):
        hd = (Rm @ V((g * h[0], h[1], h[2]))).normalized(); palm = Rm @ V((g * pl[0], pl[1], pl[2])); palm = (palm - hd * palm.dot(hd)).normalized(); jaw = M_ @ V((g * px, R.CHIN.y, R.CHIN.z + pz + CFG.get('chin_dz', 0.))); lo, hi = -.02, .08; go = lambda m: R.arm(side, jaw - palm * m - hd * back * KH, hd, palm, V((g * .5, -.1, -1)), c0, T_, 2., guard=False)
        for _ in range(7):
            m = (lo + hi) / 2; go(m); lo, hi = (lo, m) if face_part(side) > .001 else (m, hi)
        go(hi); p, _ = R.hand(side); bd = 0.
        for a in p[::2]:
            r = tree.find_nearest(V(a), .05)
            if r[0] is not None and (V(a) - r[0]).dot(r[1]) < 0: bd = max(bd, r[3])
        q = np.array([Mi @ V(a) for a in p[::3]]); eye = float(((q[:, 2] > R.MOUTH.z + .018) & (np.abs(q[:, 0]) < .050) & (q[:, 1] < R.MOUTH.y + .05)).mean())          # 手指别挡住眼睛
        tipz = float(np.percentile(q[:, 2], 97)) - R.MOUTH.z          # 指尖到耳朵下半截就够，别伸到太阳穴
        hands.append((bd * 1500 + max(0, bd - .003) * 9000 + eye * 260 + (0 if fist else max(0, tipz - .040) * 500) + max(0, face_part(side) * 1000 - 1), Mi @ R.pb[B(side + '_Hand')].head, Ri @ hd, Ri @ palm))
    hands.sort(key=lambda e: e[0]); hands = hands[:40]; rr = .034; pick = None; bodies = []
    for body in itertools.product(CFG.get('chin_lean', (16., 21., 26., 31., 36.)), (0., -.03, -.06, -.09), (-8., -2., 4., 10.)):
        lean_in(4., 9., 1., 0., g, both, 0., body); co = R.body_now(); p = co[R.trunk]; k = (p[:, 2] > DESK - .03) & (p[:, 2] < DESK + .002); edge = max(0., R.EDGE - float(p[k, 1].min())) if k.any() else 0.; bodies.append((body, headM(), R.pb[B(side + '_UpperArm')].head.copy(), edge + other_reach(side, both)))
    for step_ in range(3):
        best = None
        for body, HM, S_, edge in bodies:
            for hc, w_, hd_, pm_ in hands:
                W_ = HM @ w_; E, miss = elbow_on(side, S_, W_, rr); up, step = elbow_seat(E.x, E.y)
                if 0 < up < .03: E, miss = elbow_on(side, S_, W_, rr + up); up, step = elbow_seat(E.x, E.y)
                hd = HM.to_3x3() @ hd_; fd = (W_ - E).normalized(); bend = math.degrees(math.acos(max(-1, min(1, hd.dot(fd))))); ex = E.x * g
                cost = hc + miss * 4000 + edge * (1500 if both else CFG.get('edge_w', 1500)) + max(0, E.y + CFG.get('elbow_y', .285)) * 900 + max(0, -.40 - E.y) * 400 + max(0, .10 - ex) * 500 + max(0, ex - (.17 if both else .215)) * 500 + bend * .15 + max(0, bend - 42) * 1.2 + abs(body[0] - 24) * .25 - body[1] * 60 + abs(body[2]) * .5 + step * 6000 + max(0, up - .008) * 3000
                if best is None or cost < best[0]: best = (cost, body, w_, hd_, pm_, E - S_, bend, miss, edge, up)
        cost, body, w_, hd_, pm_, pole, bend, miss, edge, up = best; lean_in(4., 9., 1., 0., g, both, 0., body); HM = headM(); H3 = HM.to_3x3(); R.arm(side, HM @ w_, H3 @ hd_, H3 @ pm_, pole, c0, T_, 2., guard=False); r2 = elbow_low(side) - CFG.get('elbow_in', .0005)
        if abs(r2 - rr) < .0006: break
        rr = r2
    go = lambda c: R.arm(side, HM @ w_, H3 @ hd_, H3 @ pm_, pole, c, T_, 2., guard=False); go({f: (0, 0, 0) for f in R.FN} if not fist else base); curl = base if fist else R.drape(side, lambda part: face_part(side, part), base, T_, 2., touch=.0015)
    for _ in range(0 if fist else 6):          # 指尖贴过了下巴、戳进脖子的那根手指伸直一点
        go(curl)
        if R.inside(R.body_now(), [side + 'h'], ['T'], 1, bare=True) < .0025 or R.hit[2:-1] not in curl: break
        f = R.hit[2:-1]; curl = dict(curl, **{f: tuple(c * .55 - 2 for c in curl[f])})
    go(curl); e = R.info[side]
    CHINS[key] = dict(w=w_, hd=hd_, palm=pm_, curl=curl, thumb=T_, r=rr, body=body, E=V((e['elbow'].x, e['elbow'].y, DESK + rr + up))); print('CHIN', key, '代价', round(cost, 1), '身体', body, '离脸', round(face_part(side) * 1000, 1), '肘', pv(e['elbow']), '肘下', round(rr * 1000), '垫高', round(up * 1000, 1), '差', round(miss * 1000, 1), '桌沿', round(edge * 1000, 1), '腕弯', e['bend'], '拧', e['twist'])
    if CFG.get('chin_rest') and not both:          # 另一条小臂横放在桌上。原来只有手掌搭着，手肘支在桌沿外面
        o = 'R' if side == 'L' else 'L'; ey, az = CFG['chin_rest']; az_ = math.radians(az + 8); CHINS[key]['other'] = rest_fore(o, (ey, az, -SG[o] * math.sin(az_), -math.cos(az_), 'fore', 'flat'))
    return CHINS[key]
_u = np.linspace(0, 1, 401); _mj = np.array([mj(float(x)) for x in _u])
tau = lambda kh: float(np.interp(kh, _mj, _u))          # 从走到几成反推走了多少时间：手肘、身体按时间排，不在缓动上再套缓动（会越套越急）
def chin_over(kh):
    '手肘还比放稳时高多少：先抬着移到位，最后才竖直往下放；收手时反过来，先竖直抬起来再移开'
    return CFG.get('elbow_over', .035) * (1 - mj((tau(kh) - .52) / .30)) + .0045 * chin_away(tau(kh))
chin_away = lambda x: mj((x - .1) / .5) * (1 - mj((x - .74) / .26))          # 手离脸还有多远（1 = 在外侧，0 = 贴上了）
def chin_way(side, C, kh):
    '手腕、手肘这一刻该在哪。上臂从平时的方向转到撑桌的方向，比手先到；小臂再跟着转过去'
    c = headM() @ C['w']; g = SG[side]; H = HOME[side]['w']; S_ = R.pb[B(side + '_UpperArm')].head.copy()
    x = tau(kh); a = mj((x - .08) / .66); e0 = elbow_at(S_, H, rest_pole(side)); d0 = (e0 - S_).normalized(); d1 = (C['E'] + Z * chin_over(kh) - S_).normalized(); d = (nlerp(d0, d1, a) + Z * .10 * math.sin(math.pi * a)).normalized()
    lo = C['E'].z + chin_over(kh) + .010 * (1 - a); lo = (e0.z + (lo - e0.z) * mj(x / .30) - S_.z) / R.L1; dz = .5 * (d.z + lo + math.sqrt((d.z - lo) ** 2 + .0012)) if a < 1 else d.z; dz = dz + (d.z - dz) * mj(max(0., 1 - x / .12)) if x < .12 else dz          # 有的人手肘平时就比桌面低：先抬过桌沿再往里走
    dz += (d.z - dz) * mj((a - .80) / .20); h_ = V((d.x, d.y, 0)).normalized() * math.sqrt(max(0., 1 - dz * dz)); E = S_ + V((h_.x, h_.y, dz)) * R.L1
    f0, f1 = (H - e0).normalized(), (c - E).normalized(); f = Q().slerp(f0.rotation_difference(f1), mj(x / .72)) @ f0; out = chin_away(x); sw = CFG.get('chin_swing', (0, 0)); arc = math.sin(math.pi * min(1., x / .72)) ** 2          # 小臂和手肘一起转起来，从外侧绕一点，最后才贴上脸
    f = (f + V((g * CFG.get('chin_out', .055), -CFG.get('chin_fwd', .035), 0)) / R.L2 * out + V((g * sw[0], sw[1], 0)) / R.L2 * arc).normalized(); return E + f * R.L2, S_, E
# 撑着的时候谁来迁就手肘：身体各处动一度要付多少“代价”，小的先动。肩膀最灵活，其次是腰，头尽量保持原来想做的样子
GIVE = {'lean': 1., 'twist': 1., 'side': 1., 'hp': 2.5, 'hr': 2.5, 'l0': .30, 'l1': .30, 'r0': .30, 'r1': .30}
def plant(arms, kh):
    """手肘撑在桌上就钉在那一点不动：上臂、前臂都是硬的，所以肩膀只能绕着手肘转，手腕（和靠在手上的脸）也只能绕着手肘转。
    身体原来想怎么晃照旧，再加上最小的一点修正，让这两个长度对得上。原来只保证手肘高度压着桌面，身子一晃手肘就被拖着横滑。
    修正量按“已经撑稳了”算，手快到位时才慢慢加进来，手还在半路上不去拽身体"""
    if L_.mode != 'play': return
    x = tau(kh); u, u2 = mj((x - .10) / .55), mj((x - .44) / .37)
    if u <= 0: return
    ix = [j for j, k in enumerate(CH) if k in GIVE and (k not in ('l0', 'l1', 'r0', 'r1') or k[0].upper() in arms)]; give = np.array([GIVE[CH[j]] for j in ix]); up = Z * chin_over(kh)
    def solve(face):
        'face：靠在手上的脸也要对得上（手已经贴着脸了）；不然只管肩膀'
        def miss():
            out = []
            for s, C in arms.items():
                out.append((R.pb[B(s + '_UpperArm')].head - C['E'] - up * (not C.get('flat'))).length - R.L1)
                if face and not C.get('flat'): out.append((headM() @ C['w'] - C['E'] - up).length - R.L2)
            return np.array(out)
        dv = np.zeros(len(CH)); L_.redo(dv); r = miss()
        for step_ in range(6):
            if np.abs(r).max() < .00008: break
            if step_ in (0, 3):
                J = np.zeros((len(r), len(ix)))
                for n_, j in enumerate(ix): d = dv.copy(); d[j] += .5; L_.redo(d); J[:, n_] = (miss() - r) / .5
            W_ = J / give; dv = dv.copy(); dv[ix] -= W_.T @ np.linalg.solve(W_ @ J.T + np.eye(len(r)) * 1e-8, r); L_.redo(dv); r = miss()
        return dv
    if L_.i not in L_.fixed:
        a = solve(False) if u2 < 1 else 0.; b = solve(True) if u2 > 0 else 0.; L_.fixed[L_.i] = (a * (1 - u2) + b * u2) * u
    L_.redo(L_.fixed[L_.i])
def lean_on(on, go):
    """小臂搁在桌上歇着：手肘、手腕都不动，所以肩膀离手肘的距离也不能变。身体照旧晃，再加上最小的一点修正让它对得上。on = {边: 压得多实}"""
    ix = [j for j, k in enumerate(CH) if k in GIVE and k not in ('hp', 'hr') and (k not in ('l0', 'l1', 'r0', 'r1') or k[0].upper() in on)]; give = np.array([GIVE[CH[j]] for j in ix]); S_ = sorted(on)
    miss = lambda: np.array([(R.pb[B(s + '_UpperArm')].head - HOME[s]['E']).length - R.L1 for s in S_]); dv = np.zeros(len(CH)); r0 = miss(); aim_ = r0 * np.array([1 - on[s] for s in S_]); r = r0 - aim_
    for step_ in range(6):
        if np.abs(r).max() < .00008: break
        if step_ in (0, 3):
            J = np.zeros((len(r), len(ix)))
            for n_, j in enumerate(ix): d = dv.copy(); d[j] += .5; go(d); J[:, n_] = (miss() - aim_ - r) / .5
        W_ = J / give; dv = dv.copy(); dv[ix] -= W_.T @ np.linalg.solve(W_ @ J.T + np.eye(len(r)) * 1e-8, r); go(dv); r = miss() - aim_
    L_.redo = lambda d=None: go(dv if d is None else dv + d)
def holding(fn, D, n, loop):
    '先空跑一遍，看每只手什么时候在老地方搁着、什么时候走了：搁着的时候手肘钉在桌上'
    if not BODY: return
    L_.held = None; far = {s: [] for s in 'LR'}; up = []
    for i in range(n + 1): L_.i, L_.pin = i, {}; fn(i / FPS, D); up.append(L_.rest); [far[s].append((R.pb[B(s + '_Hand')].head - SPOT[s]).length) for s in 'LR']
    L_.st = {}; L_.held = {s: np.clip(smooth(np.array([(1 - mj((d - .012) / .05)) * mj((u - .35) / .6) for d, u in zip(far[s], up)]), .05, loop), 0, 1) for s in 'LR' if 'E' in HOME[s]}
def chin_hand(side, C, t, kh, tap=0.):
    pinned(side, near1(kh, .6))
    M_ = headM(); Rm = M_.to_3x3(); c = M_ @ C['w']; g = SG[side]; tp = lambda i: 5 * max(0, math.sin(2 * math.pi * (t - 4.2) / .9 - i * .7)) * tap
    curl = {f: (max(0, a - tp(i)), b, d) for i, (f, (a, b, d)) in enumerate(C['curl'].items())}; w, S_, E = chin_way(side, C, kh)
    P = P_(c, Rm @ C['hd'], Rm @ C['palm'], (E - S_).normalized() * 1.2, curl, C['thumb'], 2.); P['fist'] = C['curl']['Index'][0] > 60; H_ = HOME[side]; Q_ = mixP(H_, P, kh); Q_['pole'] = E - S_; Q_['free'] = 1.
    x = tau(kh)
    if not P['fist']: Q_['thumb'] = mixt(Q_['thumb'], TH(38, 2, 6, 4, 0), mj((x - .1) / .45) * (1 - mj((x - .70) / .30)))          # 拇指张着过去，贴上脸了再收到下巴底下，不然会先勾到下巴
    f_ = (w - E).normalized(); bd = math.degrees(Q_['hd'].angle(f_)); lim = CFG.get('chin_bend', 58)          # 抬手、放手的半路上手腕别往后折过头：多出来的让手顺着小臂走
    if bd > lim and kh < .999: Q_['hd'] = nlerp(Q_['hd'], f_, (bd - lim) * .8 / bd * mj((1 - kh - .06) / .24))
    put(side, Q_, w)
def chin_other(side, C, k, t, D):
    '托腮时另一只手放哪。小臂横放的：先让到一边，等托腮的手抬过去了再放回来；收的时候反过来'
    o = 'R' if side == 'L' else 'L'; G = SG[o]; A_ = C.get('other')
    if A_:
        if not CFG.get('chin_stay'): k = track(t, [(.85, 0.), (1.95, 1.), (D - 2.6, 1.), (D - 1.5, 0.)])
        u = math.sin(math.pi * k); pose(o, dict(A_, pole=A_['E'] + Z * CFG.get('chin_up', .075) * u - R.pb[B(o + '_UpperArm')].head, free=1.), k, lift=.024 + .030 * u + CFG.get('chin_lift', 0.)); return          # 手肘从桌沿外面进来，先抬过桌沿再放下
    pose(o, P_(DESKH[o]['w'] + V((-G * CFG.get('chin_x', .050), .012, 0)), V((-G * .62, -.76, .05)), V((-G * .06, 0, -1)), POLE[o], DESKH[o]['curl'], flat[o], 2.), k, lift=.024 if REST else .010)
def other_arm(side, C): return {('R' if side == 'L' else 'L'): dict(E=C['other']['E'], flat=True)} if 'other' in C else {}
def chin_clip(t, D, side='L', fist=False, both=False, doze=False):
    C = chin_solve(side, fist, both, doze); C2 = chin_solve('R' if side == 'L' else 'L', fist, both, doze) if both else None; e = D - 9.; g = SG[side]; k = track(t, [(.4, 0.), (1.65, 1.), (7.1 + e, 1.), (8.5 + e, 0.)]); sway = bump(t, 3.2, 4.1, 5.2 + e, 6.1 + e); kh = track(t, [(.35, 0.), (1.9, 1.), (6.85 + e, 1.), (8.5 + e, 0.)]); nod = 0.
    if doze:                 # 打瞌睡：头一点一点往下沉，猛地一惊又抬起来
        for a in (3.2, 6.2): nod += track(t, [(a, 0.), (a + 1.9, 1.), (a + 2.15, 1.), (a + 2.45, 0.)])
        sway = 0.
    lean_in(t, D, k, sway if not both else math.sin(2 * math.pi * (t - 2) / 2.6) * bump(t, 2, 2.6, 6, 6.6), g, both, nod, C['body']); plant({side: C, **({'R' if side == 'L' else 'L': C2} if both else other_arm(side, C))}, kh); chin_hand(side, C, t, kh, 0. if fist or doze else bump(t, 4.2, 4.4, 5.8, 6.1))
    if both: chin_hand('R' if side == 'L' else 'L', C2, t, kh)
    else: chin_other(side, C, k, t, D)
    return dict(gaze=(0, LOOKDOWN), smile=0 if doze else k * .7, elbow=(side if not both else 'LR') if 2.0 < t < D - 2.65 else '', close=(track(t, [(1.6, 0.), (3.0, 1.), (D - 2.4, 1.), (D - 1.9, 0.)]) - .8 * bump(t, 5.25, 5.35, 5.5, 6.0)) if doze else 0)

# ---------------- 手肘撑着桌子、手托着脸想事情（聊天时说“我想想”） ----------------
def think_clip(t, D, side='L', fist=False):
    C = chin_solve(side, fist); g = SG[side]; k = track(t, [(.25, 0.), (1.5, 1.), (D - 1.9, 1.), (D - .5, 0.)]); kh = track(t, [(.2, 0.), (1.7, 1.), (D - 2.1, 1.), (D - .5, 0.)]); up_ = bump(t, 1.5, 2.1, D - 3.0, D - 2.3)
    lean_in(t, D, k, .8 * math.sin(2 * math.pi * (t - 1.5) / 3.2) * bump(t, 1.5, 2.2, D - 2.6, D - 2.0), g, False, 0., C['body']); plant({side: C, **other_arm(side, C)}, kh); chin_hand(side, C, t, kh, 0. if fist else bump(t, 2.0, 2.3, D - 3.0, D - 2.6))
    chin_other(side, C, k, t, D)
    return dict(gaze=(up_ * .8, V((-g * .55, -1.6, 1.75))), elbow=side if 1.9 < t < D - 2.4 else '')

# ---------------- 坐着打哈欠：吸气仰头，嘴越张越大，手抬起来挡着，呼气、眨眨眼 ----------------
YAWN = {}
def yawn_solve(side):
    '手掌挡在嘴前面，离脸 gap 远，只和头有关：在头的坐标里找好'
    if side in YAWN: return YAWN[side]
    torso(0, 9.); g = SG[side]; M_ = headM(); Rm = M_.to_3x3(); hd = (Rm @ V((-g * .74, .06, .66))).normalized(); palm = Rm @ V((-g * .10, .97, -.12)); palm = (palm - hd * palm.dot(hd)).normalized(); curl = {'Index': (12, 16, 9), 'Middle': (15, 19, 11), 'Ring': (19, 23, 13), 'Little': (24, 26, 14)}; T_ = TH(26, 20, 6, 8, 0); at = M_ @ (R.MOUTH + V((-g * .004, 0, -.016))); lo, hi = -.02, .10
    go = lambda m: R.arm(side, at - palm * m - hd * .098 * KH, hd, palm, V((g * 1.0, -.45, -.85)), curl, T_, 1.2, guard=False)
    for _ in range(9):
        m = (lo + hi) / 2; go(m); lo, hi = (lo, m) if face_part(side) > CFG.get('yawn_gap', .010) else (m, hi)
    go(hi); Mi = M_.inverted(); Ri = Rm.transposed(); YAWN[side] = dict(w=Mi @ R.pb[B(side + '_Hand')].head, hd=Ri @ hd, palm=Ri @ palm, curl=curl, thumb=T_); print('YAWN', side, '离脸', round(face_part(side) * 1000, 1), '腕弯', R.info[side]['bend'], '拧', R.info[side]['twist']); return YAWN[side]
def yawn_clip(t, D, side='L'):
    C = yawn_solve(side); g = SG[side]; o = track(t, [(.6, 0.), (1.05, .25), (2.1, 1.), (3.5, 1.), (4.25, .18), (4.6, 0.)]); back = track(t, [(.6, 0.), (2.6, 1.), (3.4, 1.), (4.7, 0.)]); out_ = bump(t, 3.9, 4.8, 5.1, 6.4); kh = track(t, [(1.0, 0.), (2.35, 1.), (4.0, 1.), (5.5, 0.)]); shake = math.sin(2 * math.pi * 1.5 * (t - 4.9)) * bump(t, 4.9, 5.2, 5.6, 6.1)
    torso(t, D, lean=LEAN - 5 * back + 4 * out_, side=-1.5 * g * back, hp=2 - 11 * back + 7 * out_, hy=2.2 * shake, hr=-3 * g * back, shL=(9 * back - 3 * out_, 3 * kh if side == 'L' else 0), shR=(9 * back - 3 * out_, 3 * kh if side == 'R' else 0), breath=1 - back)
    pinned(side, near1(kh, .6) * .85); M_ = headM(); Rm = M_.to_3x3(); c = M_ @ C['w']; H = HOME[side]['w']; tremble = .0012 * math.sin(2 * math.pi * 5.5 * t) * bump(t, 2.5, 2.8, 3.3, 3.5)
    pose(side, P_(c, Rm @ C['hd'], Rm @ C['palm'], V((g * 1.0, -.45, -.85)), C['curl'], C['thumb'], 1.2), kh, H.lerp(c, kh) + V((g * .060, -.045 - .035 * (t > 3.), tremble)) * math.sin(math.pi * kh) + Z * tremble); home('R' if side == 'L' else 'L')
    return dict(open=.95 * o, purse=.18 * bump(t, 4.3, 4.6, 4.8, 5.2), close=max(track(t, [(.9, 0.), (1.7, 1.), (4.1, 1.), (4.6, .35), (5.6, 0.)]), .95 * bump(t, 5.0, 5.12, 5.2, 5.4)), gaze=(0, LOOKDOWN))

@clip('sit_yawn', 6.8)
def yawn(t, D): return yawn_clip(t, D, CFG.get('yawn_side') or (REST['top'] if BODY and REST.get('top') else 'L'))
if not STAND:
    @clip('sit_think', 6.6)
    def think(t, D): return think_clip(t, D, *CFG.get('think', ('L', False)))

# ---------------- 端起杯子喝一口 ----------------
def sip_clip(t, D, G, tilt=34., lipz=None, straw=None, linger=None):
    """G 握法；straw=(吸管头在杯子坐标里的位置) 时不仰杯子，把吸管送到嘴边"""
    G.solve(); g = SG[G.side]; C0 = G.p.pos; CH = G.p.sdf.h; sp = bump(t, 2.55, 3.05, 3.95, 4.35); reach = track(t, [(.55, 0.), (1.35, 1.), (1.9, 1.), (2.6, 0.), (5.0, 0.), (5.95, 1.), (6.65, 1.), (7.5, 0.)]); after = bump(t, 4.1, 4.6, 5.1, 5.6); look = track(t, [(.3, 0.), (.70, 1.), (1.7, 1.), (2.2, 0.), (4.95, 0.), (5.35, 1.), (6.2, 1.), (6.7, 0.)]); s = 1 if G.side == 'R' else -1; near_x = min(1, abs(C0.x) / .15)
    sh = dict(shR=(reach * 2.5 + sp * 5 - after * 1.5, reach * 4), shL=(-after * 1.5, 0)); sh = sh if G.side == 'R' else dict(shL=sh['shR'], shR=sh['shL'])
    torso(t, D, lean=LEAN + reach * CFG.get('sip_reach', 9) - sp * (3 if not straw else -2) - after * 3, twist=reach * 7 * s, hp=2 + look * 14 - sp * (9 if not straw else -4) - after * 4, hy=-look * 13 * s * near_x, hr=(-look * 3 + after * 5) * s, **sh)
    lip = headM() @ R.MOUTH; m_ = tilt / 34.; ta = track(t, [(2.5, 0.), (3.0, 16. * m_), (3.45, tilt), (3.8, tilt), (4.3, 8. * m_), (4.9, 0.)]); q = Q(X, math.radians(-ta)); up = q @ Z; yaw = track(t, [(1.8, 0.), (2.8, 1.), (4.1, 1.), (5.6, 0.)]); HM = V((.80 * s, -.60, 0)).normalized(); hd = q @ G.hd0.lerp(HM, yaw).normalized()
    if straw: mouth = lip + V((0, -.004, .001)) - q @ V(straw)
    else: mouth = lip - up * ((lipz or CH) - .003) - (q @ Y) * (G.p.sdf.r(CH) - .003) + V((0, -.001 - CFG.get('sip_soft', 0.) * bump(t, 2.6, 2.95, 3.12, 3.40), 0))
    near = lip + V((-.045 * s, -.17, -.20)) if not straw else mouth + V((-.02 * s, -.095, -.065))
    if t <= 1.85: cb = C0.copy()
    elif t < 4.0: m = track(t, [(1.85, 0.), (2.95, 1.)]); cb = C0.lerp(mouth, m) + V((-.012 * s, -CFG.get('sip_out', .035), .012)) * math.sin(math.pi * m)
    elif t < 4.85: m = track(t, [(4.0, 0.), (4.75, 1.)]); cb = mouth.lerp(near, m) + V((0, -.022 if straw else 0, 0)) * math.sin(math.pi * m)
    else: m = track(t, [(5.05, 0.), (6.05, 1.)]); cb = near.lerp(C0, m) + V((0, -.01, .02)) * math.sin(math.pi * m)
    w, hdir, palm, c, T, spd = G.fetch(t, cb, up, hd, .60, 1.70, 6.14, 7.5); el = track(t, [(1.8, 0.), (2.8, 1.), (4.2, 1.), (5.6, 0.)]); put(G.side, P_(w, hdir, palm, POLE[G.side].lerp(V((g * .85, .0, -1.1)), el), c, T, spd)); home('L' if G.side == 'R' else 'R'); hold = 1.7 < t < 6.2
    return dict(props={G.name: (cb, G.p.q if t <= 1.85 or t > 6.1 else q @ G.p.q)}, hold={G.name: G.side} if hold else {G.name: G.side} if .9 < t < 7.2 else {}, gaze=(look, C0 + Z * CH * .7), smile=after, open=.16 * bump(t, 2.65, 2.95, 3.05, 3.3), purse=.42 * bump(t, 2.75, 3.05, 3.85, 4.15) + .12 * bump(t, 4.2, 4.3, 4.35, 4.5))

# ---------------- 拿笔写字 ----------------
PENS = []
class Pen:
    """笔在手掌坐标里固定；笔尖要到哪，手腕就跟到哪。拿笔时指尖朝下捏起来，笔绕手的外侧立起来再倒进虎口"""
    def __init__(s, name, top, rows, wr=None): s.name, s.p, s.TOP, s.rows, s.off = name, PROPS[name], top, rows, None; s.WR = wr or P_(V((-.115, -.300, DESK + .05)), V((.42, -.86, -.28)), V((.62, .02, -.78)), V((-.8, .25, -.9)), PINCH['pen']['curl'], PINCH['pen']['thumb'], 1.); s.dir = s.p.q @ Z; PENS.append(s)
    def axis(s):
        pinch = (R.pad('R', 'Index') + R.pad('R', 'Thumb')) / 2; k = R.pb[B('R_Index1')].head; n = (R.pb[B('R_Index1')].head - R.pb[B('R_Little1')].head).normalized(); return pinch, (k + n * .016 * KH + (R.pb[B('R_Hand')].head - k) * .10 - pinch).normalized()
    def setup(s):
        torso(3., 11., lean=LEAN + 8, hp=20, shR=(1.5, 3)); W = s.WR; R.armik('R', W['w'], W['pole'], W['hd'], W['palm']); R.fingers('R', W['curl'], W['spread'], W['thumb']); R.upd(); pinch, ax = s.axis(); w = R.pb[B('R_Hand')].head; low = R.hand('R')[0][:, 2].min(); s.off, s.ax, s.len = pinch - w, ax, max(.022, (pinch.z - low + .0035) / ax.z); s.tip = s.off - ax * s.len; s.lay(); print('PEN', pv(s.off), pv(ax), round(s.len, 3))
    def grab_turn(s):
        '伸手去捏的时候，手比写字时再往下压一点'
        side = V(s.WR['hd']).normalized().cross(Z).normalized(); return Q(Z.cross(side).normalized(), math.radians(-10)) @ Q(side, math.radians(-20))
    def lay(s, turn=-20.):
        '''笔平时怎么搁着：笔尾和握笔时的方向只差 20 度，捏起来以后笔尾抬一抬就进了虎口，路上一点不碰手指（-75 到 -15 度都行，再往拇指那边就会切进食指）。
        原来笔尾朝外，一捏住就得在指间甩过去一百多度，看着像自己飞进手里'''
        a = s.grab_turn() @ s.ax; az = math.atan2(a.y, a.x) - math.radians(turn); s.dir = V((math.cos(az), math.sin(az), 0)); c = CFG.get('pen_at', (.016, -.430)); s.p.pos = V((c[0], c[1], s.p.pos.z)) - s.dir * s.p.sdf.L * .5; s.p.q = aim(s.dir)
    path = USUAL = (50, .6, .15, 6., 0.)
    def swing(s, held, gq, tq, P0, pinch, path=None):
        '笔从平躺转到虎口（held 0→1）：先立起来 top 度，再倒进去。path = (立多高, 立起来占几成时间, 立的时候先转过去几成, 多快进到指间, 刚拿起时笔往外露多少)'
        top, cut, first, rate, slide = path or s.path; ax = s.ax; e1, a1 = math.asin(ax.z), math.atan2(ax.y, ax.x); d0 = tq.inverted() @ s.dir; e0, a0 = math.asin(d0.z), math.atan2(d0.y, d0.x); a1 -= 2 * math.pi * (a1 > a0); top = math.radians(top); u1, u2 = min(1, held / cut), max(0, (held - cut) / (1 - cut)); el = e0 + (top - e0) * u1 + (e1 - top) * u2; az = a0 + (a1 - a0) * (first * u1 + (1 - first) * u2)
        a = V((math.cos(el) * math.cos(az), math.cos(el) * math.sin(az), math.sin(el))); a = gq @ a if held > 0 else s.dir.copy(); return P0.lerp(pinch - a * (s.len + .006 * (1 - held) + slide * max(0., 1 - held * 2)), min(1, held * rate)), a
    def plan(s, tq, P0):
        '手捏在笔上不动，挑一条笔杆不从手指里扫过去的路线'
        import itertools
        pinch = s.axis()[0].copy(); R.upd(); co = R.body_now(); tr = BVHTree.FromPolygons(co.tolist(), [q for q, k in R.polys if k == 'Rh']); L = s.p.sdf.L; res = []
        for path in itertools.product((35, 50, 62, 72, 80), (.35, .5, .65), (0., .15, .35, .6, .85, 1.), (3., 6., 14.), (0., .012, -.012)):
            g = []
            for h in (.012, .04, .09, .16, .25, .35, .47, .6, .74, .88, .97): p, a = s.swing(float(h), tq, tq, P0, pinch, path); g.append(inside_rod(tr, p, a, L))
            res.append((max(0., max(g) - .0030) * 4000 + sum(g) * 300 + abs(path[0] - 50) * .02 + abs(path[4]) * 60, max(g), path))
        res.sort(); s.path = res[0][2]; print('PEN 路线', s.path, '最深', round(res[0][1] * 1000, 1), 'mm，原来', round(next(r[1] for r in res if r[2] == (50, .65, .15, 6., 0.)) * 1000, 1))
    def clip(s, t, D, left=None, think=True):
        if s.off is None: s.setup()
        TOP = s.TOP; W = s.WR; X0, X1, X2, y0, dy = s.rows; k = track(t, [(.4, 0.), (1.2, 1.), (10.25, 1.), (11.25, 0.)]); th = bump(t, 4.7, 5.3, 6.2, 6.8) if think else 0; at = track(t, [(1.70, 0.), (2.62, 1.), (9.05, 1.), (9.80, 0.)]); held = track(t, [(1.46, 0.), (2.56, 1.), (9.10, 1.), (10.00, 0.)]); over = 1 - track(t, [(1.12, 0.), (1.42, 1.), (10.06, 1.), (10.36, 0.)])
        rch = bump(t, .8, 1.4, 1.7, 2.3) + bump(t, 8.9, 9.6, 9.9, 10.6); torso(t, D, lean=LEAN + 8 * k - 4 * th + 5 * rch, twist=(4 + 4 * rch) * k, hp=2 + 19 * k - 16 * th, hy=5 * k - 14 * th, hr=5 * k - 9 * th, shR=(1.5 * k, 6 * k), shL=(1 * k, 2 * k)); line = lambda a, b: max(0, min(1, (t - a) / (b - a))); seg = ((2.66, 4.6), (6.9, 7.8), (8.35, 9.1))
        x = X0 + (X1 - X0) * line(*seg[0]) + (X0 - X1) * track(t, [(5.3, 0.), (6.7, 1.)]) + (X1 - X0) * line(*seg[1]) + (X0 - X1) * track(t, [(7.82, 0.), (8.34, 1.)]) + (X2 - X0) * line(*seg[2]); y = y0 - dy * track(t, [(5.3, 0.), (6.7, 1.)]) - dy * track(t, [(7.82, 0.), (8.34, 1.)]); wr = next((min(1, (t - a) / .18, (b - t) / .18) for a, b in seg if a < t < b), 0); f = 2 * math.pi
        down = max(bump(t, 2.46, 2.66, 4.6, 4.8), bump(t, 6.7, 6.9, 7.8, 7.95), bump(t, 8.2, 8.35, 9.1, 9.25)); tip = V((x + wr * (.0020 * math.sin(f * 4.1 * t) + .0011 * math.sin(f * 6.7 * t + 1)), y + wr * (.0030 * math.sin(f * 3.3 * t + .5) + .0014 * math.sin(f * 7.9 * t)), TOP + .0012 * wr * max(0, math.sin(f * 1.3 * t)) + (1 - down) * .012)) + V((-.030, .035, .045)) * th
        tq = s.grab_turn(); gq = tq.slerp(Q(), at); P0 = s.p.pos; grab = P0 + s.dir * (s.len + .006) + Z * .001 - tq @ s.off; w = grab.lerp(tip - s.tip, at) + Z * (.035 * math.sin(math.pi * at) + .045 * over); H = HOME['R']['w']
        P = dict(W); P['w'] = w; P['hd'] = gq @ V(W['hd']); P['palm'] = gq @ V(W['palm']); pinned('R', max(held, bump(t, 1.0, 1.3, 10.05, 10.3))); pose('R', P, k, H.lerp(w, k) + Z * .045 * math.sin(math.pi * k) + V((0, .035, 0)) * math.sin(math.pi * k)); l = left or V((.040, -.030, 0)); pose('L', P_(DESKH['L']['w'] + l, V((-.30, -.95, .05)), DESKH['L']['palm'], POLE['L'], DESKH['L']['curl'], flat['L'], 2.), k, lift=.010)
        if s.path is s.USUAL and L_.mode == 'play' and .02 < held < .98: s.plan(tq, P0)
        p, a = s.swing(held, gq, tq, P0, s.axis()[0]); p.z = max(p.z, TOP); return dict(props={s.name: (p, aim(a))}, hold={s.name: 'R'} if .9 < t < 10.6 else {}, rod=s.name, gaze=(k * (1 - th), LOOKDOWN))

# ---------------- 摸猫 ----------------
if CFG.get('cat'):
    import cat as KITTY
    if CFG['cat'].get('breed'): KITTY.breed(CFG['cat']['breed'])
    CAT = V(CFG['cat']['at']); CATR = np.array(Mx.Rotation(CFG['cat'].get('yaw', KITTY.YAW), 3, 'Z')); cat_w = lambda p: CAT + V(CATR @ np.asarray(p)); cat_d = lambda d: V(CATR @ np.asarray(d)); PETS = []
    def cat_gap(side, part=None, fore=False):
        p, w = R.hand(side, fore)
        if part is not None: p = p[part(w)]
        q = (p - np.array(CAT)) @ CATR; k = (q[:, 2] < .2) & (np.abs(q[:, 0]) < .2) & (np.abs(q[:, 1]) < .27); return float(KITTY.sdf(q[k]).min()) if k.any() else 9.
    def pet_body(t, D, k, st): torso(t, D, lean=LEAN + (15 - 3 * st) * k, twist=(17 + 3 * st) * k, side=(9 - 2 * st) * k, hp=2 - 3 * k, hy=8 * k, hr=9 * k + 2.5 * math.sin(2 * math.pi * t / 3.2) * k, shL=(2 * k, (15 - 5 * st) * k), shR=(1 * k, 0), tilt=-3 + 4 * k, hips=(.008 * k, 0))
    def pet_solve():
        n_ = CFG['cat'].get('lift_n', (.18, -.20, .10)); h0 = CFG['cat'].get('hd', (.52, -.85)); y0, y1 = CFG['cat'].get('range', (.004, .100))
        for u in np.linspace(0, 1, 7):
            pet_body(4., 9.6, 1., u); y = y0 + y1 * u; p = KITTY.ray((.010, y, .22), (0, 0, -1)); n = V(cat_d(KITTY.grad(p[None])[0])).normalized(); n = (n + V(n_)).normalized(); hd = V((h0[0] + .14 * u, h0[1] + .08 * u, 0)); hd = (hd - n * hd.dot(n)).normalized(); c = cat_w(p); th = TH(34, 8, 14, 10, -10); pole = V((.9, .35, -.7)); go = lambda m: R.arm('L', c - hd * .084 * KH + n * m, hd, -n, pole, {f: (0, 0, 0) for f in R.FN}, th, 3., guard=False); lo, hi = 0., .07
            for _ in range(12): m = (lo + hi) / 2; go(m); lo, hi = (lo, m) if cat_gap('L', lambda q: q == 0) > .0022 else (m, hi)
            go(hi); best = th
            for a in np.linspace(-16, 60, 26):          # 大拇指从翘起来往下放，搭到猫身上就停
                t3 = TH(36, float(a), 14, 12, -10 + .5 * max(0., float(a))); R.fingers('L', {f: (0, 0, 0) for f in R.FN}, 3., t3); R.upd()
                if a > -16 and cat_gap('L', lambda q: (q >= 1) & (q <= 3)) < .0022: break
                best = t3
            curl = R.drape('L', lambda part: cat_gap('L', part), curlall(13, 16, 10, .02), best, 3., touch=.0022, hi=2.6); i = R.info['L']; PETS.append(dict(w=R.pb[B('L_Hand')].head.copy(), hd=hd, palm=-n, curl=curl, thumb=best, n=n, pole=pole, spread=3.)); print('PET', round(float(u), 2), '掌', round(cat_gap('L', lambda q: q == 0) * 1000, 1), '指', [round(cat_gap('L', R.finger_part(j)) * 1000, 1) for j in range(4)], '腕弯', i['bend'], '拧', i['twist'], '远', i['far'], '/', round(R.L1 + R.L2, 3), '小臂', round(cat_gap('L', fore=True) * 1000))
    def pet_at(u): x = max(0., min(1., u)) * (len(PETS) - 1); i = min(int(x), len(PETS) - 2); P = mixP(PETS[i], PETS[i + 1], x - i); P['n'] = nlerp(PETS[i]['n'], PETS[i + 1]['n'], x - i); return P
    @clip('sit_pet', 10.4)
    def pet(t, D):
        if not PETS: pet_solve()
        k = track(t, [(.5, 0.), (1.7, 1.), (8.6, 1.), (9.8, 0.)]); st = up = 0.; S3 = (1.9, 4.1, 6.3)
        for a in S3:
            st += track(t, [(a, 0.), (a + 1.45, 1.)]) - track(t, [(a + 1.42, 0.), (a + 2.12, 1.)]) if a != S3[-1] else track(t, [(a, 0.), (a + 1.6, 1.)])
            if a != S3[-1]: up += bump(t, a + 1.30, a + 1.68, a + 1.84, a + 2.2)
        pet_body(t, D, k, st); P = pet_at(st); lift = .040 * up + .075 * (1 - track(t, [(1.0, 0.), (1.85, 1.), (8.1, 1.), (8.9, 0.)])); P['curl'] = mixc(P['curl'], curlall(12, 15, 9, .02), min(1, lift / .03) * .8); w = P['w'] + P['n'] * lift; pinned('L', near1(k, .6) * (1 - .6 * min(1, up)))
        pose('L', P, k, HOME['L']['w'].lerp(w, k) + V((-.02, .02, .055)) * math.sin(math.pi * k)); home('R'); return dict(gaze=(track(t, [(.3, 0.), (.8, 1.), (8.6, 1.), (9.3, 0.)]), cat_w((0, -.11, .09))), cat=k, smile=k * .9)

# ================================================================ 逐帧生成 + 检查
META = {}
def r4(v, k=4): return [round(float(c), k) for c in v]
def row(p, q, sc=None): return r4(gl(p)) + r4((q.x, q.z, -q.y, q.w)) + ([] if sc is None else r4((sc[0], sc[2], sc[1])))
def inside_rod(tr, a, d, L):
    g = 0.
    for s in np.linspace(0, L, 40):
        q = a + d * float(s); h = tr.find_nearest(q, .03)
        if h[0] is None or (q - h[0]).dot(h[1]) >= 0: continue
        h1, h2 = tr.ray_cast(q, h[1], .2), tr.ray_cast(q, -h[1], .2)
        if h1[0] is not None and h2[0] is not None and h1[1].dot(h[1]) > 0 and h2[1].dot(-h[1]) > 0: g = max(g, h[3])
    return g
def smooth_arms(fn, D, n, loop):
    """先空跑一遍，记下每帧肩膀往前送多少、手肘朝哪，整段抹平，第二遍照着摆。手掌、握着的东西的位置不变。
    不这样的话，手够远处时肩膀一帧之内开始送、一帧之内停；手肘转到圆的边上也会突然甩一下"""
    warm = range(n - 30, n) if loop else (); rec = {s: ([], []) for s in 'LR'}
    for i in (*warm, *range(n + 1)):
        L_.i, L_.pin = i, {}; fn(i / FPS, D)
        if len(rec['L'][0]) == 0 and warm and i != 0: continue
        for s in 'LR':
            q = R.shq[s].inverted() @ R.pb[B(s + '_Shoulder')].rotation_quaternion; q = q if q.w >= 0 else -q; rec[s][0].append(tuple(q.to_axis_angle()[0] * q.angle)); rec[s][1].append(tuple(R.info[s]['p']))
    def gs(a, sg):
        m = 9; g = np.exp(-.5 * (np.arange(-m, m + 1) / sg) ** 2); g /= g.sum(); b = np.concatenate([a[-m - 1:-1], a, a[1:m + 1]]) if loop else np.concatenate([np.repeat(a[:1], m, 0), a, np.repeat(a[-1:], m, 0)]); return np.stack([np.convolve(b[:, j], g, 'valid') for j in range(3)], 1)
    out = {}
    for s in 'LR':
        sh, po = np.array(rec[s][0]), np.array(rec[s][1]); size = np.linalg.norm(sh, axis=1); ix = [max(range(max(0, i - 2), min(n, i + 2) + 1), key=lambda j: (round(size[j], 5), -abs(j - i))) for i in range(n + 1)]; sh, po = gs(sh[ix], 2.6), gs(po, 2.2); out[s] = [(Q(V(a).normalized(), float(np.linalg.norm(a))) if np.linalg.norm(a) > 1e-6 else Q(), V(b).normalized()) for a, b in zip(sh, po)]
    L_.st = {}; return out
def run(name):
    """逐帧生成并检查。每帧量手和桌面；每 2 帧量：手对脸 / 猫 / 东西、袖子对东西、东西对脸和身体、手对手、手臂对身体、拇指对自己的手指"""
    fn, D, loop, busy, alive = CLIPS[name]; n = prepare(name, fn, D, loop, alive); fn = yielding(fn, D, n, loop); holding(fn, D, n, loop); fr, hips, ex, bad = [], [], [], {}; elbows = {'L': [], 'R': []}; mg = {}; high = {}; lifts = farm = bend = twist = 0; prevw = None; R.fix = {}; arms = smooth_arms(fn, D, n, loop); sp = {'L': (0, 0), 'R': (0, 0)}; elb = {'L': (-9, 0), 'R': (-9, 0)}
    add_ = lambda key, t, v, *more: bad.setdefault(key, []).append((round(t, 2), round(v * 1000, 1), *more)); low = lambda key, v: mg.__setitem__(key, min(mg.get(key, 9.), v)); held0 = {}
    if loop:                      # 循环的先空跑一秒，跟随的手接上循环末尾的状态
        for i in range(n - 30, n): L_.i, L_.pin = i, {}; R.fix = {s: arms[s][i] for s in 'LR'}; fn(i / FPS, D)
    for i in range(n + 1):
        t = i / FPS; L_.i, L_.pin = i, {}; R.fix = {s: arms[s][i] for s in 'LR'}; e = fn(t, D); R.upd(); fr.append({b.name: b.rotation_quaternion.copy() for b in R.pb if b.name.startswith('J_Bip')}); hips.append(R.pb[B('C_Hips')].head.copy()); ex.append(e); [elbows[s].append(tuple(R.pb[B(s + '_LowerArm')].head)) for s in 'LR']; W = {s: R.pb[B(s + '_Hand')].head.copy() for s in 'LR'}
        for s in 'LR':
            g = R.desk_gap(s, soft=False) if not e.get('hold') and name not in ('sit_pet', 'sit_read', 'sit_knead') else min(9., R.desk_gap(s, soft=False) if R.TOP is None else float((lambda p: (p[:, 2] - DESK).min())(R.hand(s)[0]))); low('desk', g); low('sleeve', R.desk_gap(s, True)); lifts = max(lifts, R.info[s]['lift']); farm = max(farm, (R.info[s]['far'], round(t, 2), s)) if farm else (R.info[s]['far'], round(t, 2), s); bend = max(bend, (R.info[s]['bend'], round(t, 2), s)) if bend else (R.info[s]['bend'], round(t, 2), s); twist = max(twist, (abs(R.info[s]['twist']), round(t, 2), s)) if twist else (abs(R.info[s]['twist']), round(t, 2), s)
            elb[s] = max(elb[s], (round(R.info[s]['elbow'].z - R.pb[B(s + '_UpperArm')].head.z, 3), round(t, 2)))
            if g < -.0003: add_('桌面' + s, t, g)
            if prevw: v = (W[s] - prevw[s]).length * FPS; sp[s] = max(sp[s], (round(v, 2), round(t, 2)))
        prevw = W
        if i % 2 or name == 'sit_idle' and i % 6: continue
        now = {pn: (e.get('props', {}).get(pn) or (pr.pos, pr.q))[:2] for pn, pr in PROPS.items() if pr.sdf is not None}; co = R.body_now()
        for s in 'LR':
            g, who = R.self_gap(s, *R.last[s]); low('拇指', g)
            if g < -.0015: add_('拇指碰手指' + s, t, g, who)
            if (W[s] - R.pb[B('C_Head')].head).length < .26:
                g = R.face_gap(s); low('face', g)
                if g < -.0015: add_('脸' + s, t, g)
            if CFG.get('cat'):
                for key, f in (('猫', False), ('猫袖', True)):
                    g = cat_gap(s, fore=f); low(key, g)
                    if g < 0: add_(key, t, g)
            for pn, (pos, q) in now.items():
                pr = PROPS[pn]; held = s in e.get('hold', {}).get(pn, '')
                if held and e.get('rod') == pn: continue          # 笔另外查
                g = gap_to(s, pr.sdf, pos, q); low(pn + ('握' if held else ''), g)
                if g < (-pr.tol if held else .0005): add_(pn + s + ('握' if held else ''), t, g)
                g = gap_to(s, pr.sdf, pos, q, fore=True)
                if g < -.002: add_('袖子' + s + pn, t, g)
        # 脚踩在地毯上、手肘别进桌子、身体别碰桌沿和椅背
        for s in 'LR':
            z = float(co[R.legvert[s], 2].min()) - R.FLOOR; up = R.footup[s]; low('脚', z)
            if z < -.002: add_('脚陷地' + s, t, z)
            if z - up > .004: add_('脚悬空' + s, t, z - up)
            el_ = R.info[s]['elbow']; p = co[np.isin(R.vpart, [s + 'f', s + 'u']) & R.bare]; p = p if (np.linalg.norm(p - np.array(el_), axis=1) < .06).sum() > 12 else np.array([el_ + V((0, 0, -min(.026, elbow_low(s)))), el_.lerp(W[s], .5) + V((0, 0, -.024))]); k = (p[:, 1] < R.EDGE + .002) & (p[:, 1] > -.84) & (np.abs(p[:, 0]) < R.HALF) & (p[:, 2] > DESK - .12); z = float((p[k, 2] - R.under(p[k], False)).min()) if k.any() else 9.
            if z < -.006: add_('肘进桌' + s, t, z)
            p = co[np.isin(R.vpart, [s + 'f', s + 'u']) & ~R.bare]; k = (p[:, 1] < R.EDGE - .006) & (np.abs(p[:, 0]) < R.HALF) & (p[:, 2] > DESK - .10) if len(p) else np.zeros(0, bool); z = float((p[k, 2] - DESK).min()) if k.any() else 9.; low('袖离桌', z)
            if z < -.030 and el_.y < R.EDGE + .03: add_('袖进桌沿' + s, t, z)
            if s in (e.get('elbow') or ''):
                z = el_.z - elbow_low(s) - DESK - elbow_seat(el_.x, el_.y)[0]
                low('肘离桌', z); high['肘离桌'] = max(high.get('肘离桌', -9.), z)
                if z > .0025: add_('肘悬空' + s, t, z)
        if R.legout > .003: add_('腿不够长', t, R.legout)
        p = co[R.trunk]; k = (p[:, 2] > DESK - .03) & (p[:, 2] < DESK) & (np.abs(p[:, 0]) < R.HALF)
        if k.any() and float(p[k, 1].min()) < R.EDGE - .004: add_('身体进桌', t, float(p[k, 1].min()) - R.EDGE)
        if not STAND:
            y0, sl, top = CFG.get('back', (.205, .10, .90)); k = (p[:, 2] > .50) & (p[:, 2] < top) & (np.abs(p[:, 0]) < .20)
            if k.any(): v = float((p[k, 1] - (y0 + (p[k, 2] - .5) * sl)).max()); v > .004 and add_('背进椅背', t, v)
        # 拿起来的东西：别插进脸、身体、桌面、别的东西
        moved = [pn for pn, (pos, q) in now.items() if (pos - PROPS[pn].pos).length > .004]
        if moved:
            Hi = np.array((headM()).inverted()); tb = BVHTree.FromPolygons(co.tolist(), [p for p, k in R.polys if k in ('T', 'leg')])
            for pn in moved:
                pos, q = now[pn]; p = PROPS[pn].pts() @ np.array(q.to_matrix()).T + np.array(pos); k = (np.abs(p[:, 0]) < R.HALF) & (p[:, 1] < R.EDGE)
                if k.any() and p[k, 2].min() < DESK - .0015: add_(pn + '进桌面', t, float(p[k, 2].min()) - DESK)
                for a in p[::3]:
                    f = V(Hi[:3, :3] @ a + Hi[:3, 3]); r = R.faceBVH.find_nearest(f, .03)
                    if r[0] is not None and (f - r[0]).dot(r[1]) < 0 and r[3] > .004: add_(pn + '进脸', t, -r[3]); break
                for a in p[::3]:
                    f = V(a); r = tb.find_nearest(f, .03)
                    if r[0] is not None and (f - r[0]).dot(r[1]) < 0 and r[3] > .003:
                        h1, h2 = tb.ray_cast(f, r[1], .3), tb.ray_cast(f, -r[1], .3)
                        if h1[0] is not None and h2[0] is not None and h1[1].dot(r[1]) > 0 and h2[1].dot(-r[1]) > 0: add_(pn + '进身体', t, -r[3]); break
                for o, (op, oq) in now.items():
                    if o != pn: g = float(PROPS[o].sdf((p - np.array(op)) @ np.array(oq.to_matrix())).min()); g < -.0015 and add_(pn + '碰' + o, t, g)
        for key, who, ag in (('双手', ['Lh'], ['Rh']), ('左手身体', ['Lh', 'Lf'], ['T', 'leg', 'Rf', 'Ru']), ('右手身体', ['Rh', 'Rf'], ['T', 'leg', 'Lf', 'Lu'])):
            g = R.inside(co, who, ag)
            if g > .003: add_(key, t, g, R.hit)
        pn = e.get('rod')
        if pn and pn in e['props']:
            tr = BVHTree.FromPolygons(co.tolist(), [q for q, k in R.polys if k == 'Rh']); g = inside_rod(tr, V(e['props'][pn][0]), e['props'][pn][1] @ Z, PROPS[pn].sdf.L)
            if g > .0035: add_(pn + '穿手', t, g)
    # 手肘撑在桌上的那段：手肘在桌面上横着挪了多少（离它平均停的地方最远多少、最快多快）
    slide = {}
    for s in 'LR':
        p = np.array([q for q, e in zip(elbows[s], ex) if s in (e.get('elbow') or '')])
        if len(p) < 3: continue
        m_ = p.mean(0); far_ = lambda a: float(np.linalg.norm(a[:, :2] - m_[:2], axis=1).max()) * 1000; q = np.array(elbows[s]); on = q[(q[:, 2] < m_[2] + .006) & (q[:, 1] < R.EDGE - .03) & (np.linalg.norm(q - np.array(HOME[s].get('E', (9, 9, 9))), axis=1) > .06)]          # on：连刚放下、正要抬起的那几帧也算
        slide[s] = (round(far_(p), 1), round(float(np.linalg.norm(np.diff(p[:, :2], axis=0), axis=1).max()) * FPS * 1000, 1), round(far_(on), 1))
        if far_(p) > 2 or far_(on) > 8: add_('手肘横滑' + s, 0, far_(on) / 1000)
    if os.environ.get('ELBOW_LOG'): np.save(f'{OUT}/{name}_elbow.npy', np.array([elbows['L'], elbows['R']])); print('EDGE', R.EDGE, 'DESK', DESK)
    if slide: print(f'SLIDE {CFG["id"]} {name} 手肘横滑：撑稳后 mm、mm/秒、连同落下抬起 mm {slide}')
    # 最后一小段把残余的差慢慢补到和第一帧一样，接别的动作时不跳
    m = 12
    for b in fr[0]:
        a, z = fr[0][b], fr[-1][b]; z = z if a.dot(z) >= 0 else -z; dq = a @ z.inverted()
        if loop or dq.angle > 1e-4:
            for i in range(m + 1): fr[-1 - m + i][b] = Q().slerp(dq, mj(i / m)) @ fr[-1 - m + i][b]
    J = []; deg = lambda x, y: (lambda d: min(d, 360 - d))(math.degrees(x.rotation_difference(y).angle)); S_ = {}
    for b in fr[0]:
        d = [deg(x[b], y[b]) for x, y in zip(fr, fr[1:])]; S_[b] = np.array(d) * FPS; j = [abs(y - x) for x, y in zip(d, d[1:])]; k = max(range(len(j)), key=j.__getitem__); J.append((round(j[k], 1), b[6:], round(k / FPS, 2)))
    st = lambda keys, th: round(100 * float(np.mean(np.max([S_[B(k)] for k in keys], 0) < th))); fin = lambda s: [f'{s}_{f}{j}' for f in R.FN + ('Thumb',) for j in (1, 2)]
    still = dict(头胸=st(('C_Head', 'C_Neck', 'C_Chest'), 1.5), 左臂=st(('L_UpperArm', 'L_LowerArm', 'L_Hand'), 1.5), 右臂=st(('R_UpperArm', 'R_LowerArm', 'R_Hand'), 1.5), 左指=st(fin('L'), 1.), 右指=st(fin('R'), 1.))
    print(f'== {name} {D}s 最近mm {({k: round(v * 1000, 1) for k, v in mg.items() if v < .5})} 抬手 {lifts*1000:.0f} 伸手 {farm}/{R.L1+R.L2:.3f} 腕弯 {bend} 拧 {twist} 肘比肩 {elb} 最快 {sp} 突变 {sorted(J, reverse=True)[:2]} 停% {still} 肘最高 {({k: round(v * 1000, 1) for k, v in high.items()})} 问题 {({k: (len(v), max(v, key=lambda e: abs(e[1])), v[0][0], v[-1][0]) for k, v in bad.items()})}', flush=True)
    write_vrma(f'{OUT}/{name}.vrma', R, fr, hips); m = dict(duration=D, loop=loop); names = {k for e in ex for k in e.get('props', {})}
    if names: m['props'] = {k: [row(*e['props'][k]) if k in e.get('props', {}) else row(PROPS[k].pos, PROPS[k].q, PROPS[k].size) for e in ex] for k in sorted(names)}
    for k, rows in m.get('props', {}).items():          # 有缩放的整段都写 10 个数
        if any(len(x) > 7 for x in rows): m['props'][k] = [x if len(x) > 7 else x + [1, 1, 1] for x in rows]
    if any(e.get('gaze', (0,))[0] for e in ex): m['gaze'] = [[round(e['gaze'][0], 3)] + r4(gl(e['gaze'][1]), 3) if e.get('gaze') else [0, 0, 0, 0] for e in ex[::3]]
    if busy: m['busy'] = list(busy)
    on = [i / FPS for i, e in enumerate(ex) if e.get('elbow')]
    if on: m['lean'] = [round(on[0], 2), round(on[-1], 2)]          # 手肘撑在桌上的这段：中途要停，得先把手肘抬过桌沿放回去
    for key in ('smile', 'close', 'cat', 'open', 'purse', 'bite'):          # open 张嘴、purse 抿嘴（嚼、喝），bite 吃的东西被咬掉几口（-1 = 保持上次的样子）
        if any(e.get(key) for e in ex): m[key] = [round(float(e.get(key, 0)) if key == 'bite' else max(0., float(e.get(key, 0))), 3) for e in ex[::3]]
    META[name] = m; L_.mode = 'raw'; R.fix = {}; L_.held = None
def main():
    if len(A) > 1 and A[1] == 'list': print('CLIPS ' + ','.join(CLIPS)); return
    for p in PENS: p.setup()          # 先把笔搁到该在的地方：别的动作要拿它的位置查有没有碰到
    if len(A) > 1 and A[1].startswith('person:'):          # 坐好的样子存成静态网格：烘焙她投在椅子和桌上的影子用
        idle(0, 10); R.upd(); dg = bpy.context.evaluated_depsgraph_get(); keep = []
        for o in R.meshes:
            o.hide_viewport = False
        dg.update()
        for o in R.meshes: me = bpy.data.meshes.new_from_object(o.evaluated_get(dg)); n = bpy.data.objects.new('P_' + o.name, me); n.matrix_world = o.matrix_world.copy(); keep.append(n)
        bpy.data.libraries.write(A[1][7:], set(keep), fake_user=True); print('PERSON', len(keep)); return
    if len(A) > 1 and A[1].startswith('stills:'):          # 调姿势用：只摆几个时刻，每个停 1/3 秒，不查穿模。stills:sit_idle@2,9;sit_chin@5
        for x in A[1][7:].split(';'):
            n, ts = x.split('@'); fn, D, *_ = CLIPS[n]; fr, hips = [], []; L_.name, L_.D, L_.loop, L_.noise, L_.mode = n, D, CLIPS[n][2], {}, 'raw'
            for t in map(float, ts.split(',')):
                L_.i = round(t * FPS); L_.pin = {}; fn(t, D); R.upd(); fr += [{b.name: b.rotation_quaternion.copy() for b in R.pb if b.name.startswith('J_Bip')}] * 10; hips += [R.pb[B('C_Hips')].head.copy()] * 10
            write_vrma(f'{OUT}/{n}.vrma', R, fr, hips); print('==', n, {s: (R.info[s]['bend'], R.info[s]['twist']) for s in 'LR'})
        return
    for n in CLIPS:
        if ONLY is None or n in ONLY: run(n)
    rest = {k: row(p.pos, p.q, p.size) for k, p in PROPS.items() if not p.still}
    for k in rest:
        if len(rest[k]) == 7 and any(len(m.get('props', {}).get(k, [[]])[0]) > 7 for m in META.values()): rest[k] += [1, 1, 1]
    json.dump(dict(fps=FPS, **({'builtin': True} if CFG.get('builtin') else {}), props=rest, specs={k: {a: b for a, b in (('shadow', p.shadow), ('hot', p.hot), ('page', p.page)) if b} for k, p in PROPS.items() if not p.still}, cat=r4(gl(CAT)) if CFG.get('cat') else None, **({'top': R.TOP.packed()} if R.TOP else {}), clips=META), open(f'{OUT}/room_{CFG["id"]}_motion.json', 'w'), separators=(',', ':'))
