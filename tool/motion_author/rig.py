"""做动作的底子：导入一个 VRM，按人物的左右/前后/上下轴摆关节，手臂用两节 IK，
手的每个网格顶点都量得到（离桌面、离脸、离杯子多远），最后写成 .vrma。

坐标：人物在原点、面朝 -Y，她的左手在 +X，Z 朝上，单位米。
"""
import bpy, bmesh, math, json, struct
import numpy as np
from mathutils import Vector as V, Matrix as Mx, Quaternion as Q
from mathutils.bvhtree import BVHTree
FPS = 30
X, Y, Z = V((1, 0, 0)), V((0, 1, 0)), V((0, 0, 1))
B = lambda s: 'J_Bip_' + s
mj = lambda x: 0 if x <= 0 else 1 if x >= 1 else x * x * x * (10 - 15 * x + 6 * x * x)

def track(t, keys):
    'keys=[(时间,值)]：相邻两个关键姿势之间用最小急动度过渡；值相同就是停住'
    if t <= keys[0][0]: return keys[0][1]
    for (a, va), (b, vb) in zip(keys, keys[1:]):
        if t <= b: k = mj((t - a) / (b - a)); return va.lerp(vb, k) if isinstance(va, V) else va + (vb - va) * k
    return keys[-1][1]
def bump(t, a, b, c, d): return track(t, [(a, 0.), (b, 1.), (c, 1.), (d, 0.)])
def bez(t, keys):
    '手的路线：过中间点走弧线、不在中间点停，首尾停'
    if t <= keys[0][0]: return keys[0][1].copy()
    if t >= keys[-1][0]: return keys[-1][1].copy()
    T0, T1 = keys[0][0], keys[-1][0]; tt = T0 + mj((t - T0) / (T1 - T0)) * (T1 - T0)
    for i in range(len(keys) - 1):
        if tt <= keys[i + 1][0]:
            p1, p2 = keys[i][1], keys[i + 1][1]; p0 = keys[i - 1][1] if i else p1; p3 = keys[i + 2][1] if i + 2 < len(keys) else p2; u = (tt - keys[i][0]) / (keys[i + 1][0] - keys[i][0])
            return .5 * ((2 * p1) + (p2 - p0) * u + (2 * p0 - 5 * p1 + 4 * p2 - p3) * u * u + (3 * p1 - p0 - 3 * p2 + p3) * u ** 3)
def flow(t, keys, sg=.035):
    '''keys=[(时间,值)]：一口气经过所有关键点，中间不停也不冲过头，只在首尾和来回折返的地方慢下来。
    track 是每到一个关键点就停一下，用来写“停住”；连贯的一个动作用这个'''
    T = [k[0] for k in keys]; Y_ = [k[1] for k in keys]; h = [b - a for a, b in zip(T, T[1:])]; d = [(b - a) / c for a, b, c in zip(Y_, Y_[1:], h)]
    m = [0.] + [0. if a * b <= 0 else (2 * h1 + h0 + h1 + 2 * h0) / ((2 * h1 + h0) / a + (h1 + 2 * h0) / b) for a, b, h0, h1 in zip(d, d[1:], h, h[1:])] + [0.]
    def at(x):
        if x <= T[0]: return Y_[0]
        if x >= T[-1]: return Y_[-1]
        i = next(j for j in range(len(h)) if x <= T[j + 1]); u = (x - T[i]) / h[i]
        return (1 + 2 * u) * (1 - u) ** 2 * Y_[i] + u * (1 - u) ** 2 * h[i] * m[i] + u * u * (3 - 2 * u) * Y_[i + 1] + u * u * (u - 1) * h[i] * m[i + 1]
    return sum(w * at(t + o * sg) for o, w in ((-2, .06), (-1, .24), (0, .40), (1, .24), (2, .06)))
def nlerp(a, b, k): return a.lerp(b, k).normalized() if a.dot(b) > -.98 else a.slerp(b, k)
def TH(rad, pal, mcp=16., ip=12., phi=-15.):
    """拇指按关节摆：rad 往旁边张开、pal 往掌心前方抬起、mcp/ip 两节弯多少、phi 弯的时候往哪边收（负=顺着手掌，正=对着别的手指）。单位度。
    三节指向哪儿都在手掌坐标里：x 手指方向，y 拇指侧，z 掌心朝向"""
    r, p, f = (math.radians(a) for a in (rad, pal, phi)); d = V((math.cos(r) * math.cos(p), math.sin(r) * math.cos(p), math.sin(p))); u = V((0, -math.cos(f), -math.sin(f))); u = (u - d * u.dot(d)).normalized()
    return tuple(d * math.cos(a) + u * math.sin(a) for a in (0., math.radians(mcp), math.radians(mcp + ip)))
def seg_gap(a0, a1, b0, b1):
    '两条线段最近多远'
    u, v, w = a1 - a0, b1 - b0, a0 - b0; a, b, c, d, e = u @ u, u @ v, v @ v, u @ w, v @ w; D = a * c - b * b; s_ = np.clip((b * e - c * d) / D, 0, 1) if D > 1e-12 else 0.; t = np.clip((b * s_ + e) / c, 0, 1); s_ = np.clip((b * t - d) / a, 0, 1); return float(np.linalg.norm(w + u * s_ - v * t))
def basis(a, b): a = a.normalized(); b = (b - a * b.dot(a)).normalized(); return Mx((a, b, a.cross(b))).transposed()

class Rig:
    def __init__(s, path, seat, desk, desk_edge=-.20, fit=None):
        bpy.ops.wm.read_homefile(use_empty=True); bpy.ops.import_scene.vrm(filepath=path); s.sc = bpy.context.scene
        s.ob = next(o for o in s.sc.objects if o.type == 'ARMATURE'); s.meshes = [o for o in s.sc.objects if o.type == 'MESH']
        s.face = next(o for o in s.meshes if o.name.startswith('Face')); s.body = next(o for o in s.meshes if o.name.startswith('Body'))
        bpy.context.view_layer.objects.active = s.ob; bpy.ops.object.mode_set(mode='EDIT')
        for e in s.ob.data.edit_bones:
            if e.name == B('C_Hips'): e.use_connect = False
        bpy.ops.object.mode_set(mode='OBJECT'); s.pb = s.ob.pose.bones; s.bones = s.ob.data.bones
        for b in s.pb: b.rotation_mode = 'QUATERNION'
        s.REST = {b.name: b.matrix_local.copy() for b in s.bones}; s.SEAT, s.DESK, s.EDGE = seat, desk, desk_edge; s.HALF = .81; s.LEGS = {'L': (-86, 84, 2), 'R': (-84, 98, -10)}      # 坐姿的大腿、小腿、脚；站着的人改成 0
        L = lambda a, b: (s.bones[B(a)].head_local - s.bones[B(b)].head_local).length
        s.L1, s.L2 = L('L_UpperArm', 'L_LowerArm'), L('L_LowerArm', 'L_Hand')
        for o in s.meshes: o.hide_viewport = True
        if fit: s.fit_sleeves(*fit)
        # 手和小臂的顶点权重，自己算蒙皮（只算这几千个点，比整个模型求值快得多）
        s.skin = {}; me = s.body.data; names = [g.name for g in s.body.vertex_groups]; mw = s.ob.matrix_world.inverted() @ s.body.matrix_world
        for side in 'LR':
            hb = [B(side + '_Hand')] + [B(f'{side}_{f}{j}') for f in ('Thumb', 'Index', 'Middle', 'Ring', 'Little') for j in (1, 2, 3)]; allb = hb + [B(side + '_LowerArm'), B(side + '_UpperArm')]
            vi, W, part = [], [], []
            for v in me.vertices:
                w = {names[g.group]: g.weight for g in v.groups if g.weight > 0}; h = sum(w.get(n, 0) for n in hb); fa = w.get(allb[-2], 0) + sum(q for n, q in w.items() if f'J_Sec_{side}_' in n or 'Sleeve' in n)
                if h > .5 or fa > .5:
                    row = [w.get(n, 0) for n in allb]; tot = sum(row)
                    if tot < .3: continue
                    vi.append(v.index); W.append([r / tot for r in row]); part.append(max(range(len(hb)), key=lambda i: row[i]) if h > .5 else -1)
            co = np.array([[*(mw @ me.vertices[i].co), 1.] for i in vi]); part = np.array(part); hy = s.bones[hb[0]].head_local.y
            # 有些衣服的袖口是挂在手骨上的（夹克、宽袖）：比手宽一圈的那块布算袖子，不算手掌，不然手永远放不平
            for m in range(len(me.materials)):
                if 'SKIN' in me.materials[m].name: continue
                own = {v for p in me.polygons if p.material_index == m for v in p.vertices}; own = np.array([i in own for i in vi]); k = own & (part == 0)
                if k.any() and np.abs(co[k, 1] - hy).max() > .042: part[own] = -1
            s.skin[side] = (allb, np.array(W), co, part)
        # 整个身体（连衣服）的蒙皮，查手和身体、手和手有没有穿插；挂在飘带骨骼上的归到最近的身体骨骼
        bn = [n for n in s.REST if n.startswith('J_Bip')]; bi = {n: i for i, n in enumerate(bn)}; up = {}
        for b in s.bones:
            p = b
            while p and p.name not in bi: p = p.parent
            up[b.name] = bi[p.name] if p else 0
        ids, ws = np.zeros((len(me.vertices), 4), int), np.zeros((len(me.vertices), 4))
        for v in me.vertices:
            w = {}
            for g in v.groups: w[up.get(names[g.group], 0)] = w.get(up.get(names[g.group], 0), 0) + g.weight
            for j, (i, q) in enumerate(sorted(w.items(), key=lambda e: -e[1])[:4]): ids[v.index, j], ws[v.index, j] = i, q
        ws /= np.maximum(ws.sum(1, keepdims=True), 1e-6); s.allco = np.array([[*(mw @ v.co), 1.] for v in me.vertices]); s.allid, s.allw, s.allbn = ids, ws, bn
        main = [bn[i][6:] for i in ids[:, 0]]; hb = ('Hand', 'Thumb', 'Index', 'Middle', 'Ring', 'Little')
        s.vpart = np.array([(m[0] + ('h' if m[2:].startswith(hb) else 'f' if 'LowerArm' in m else 'u' if 'UpperArm' in m or 'Shoulder' in m else 't')) if m[0] in 'LR' and 'Leg' not in m and 'Foot' not in m and 'Toe' not in m else 'T' if 'Leg' not in m and 'Foot' not in m and 'Toe' not in m else 'leg' for m in main])
        hv = [v for p in me.polygons if 'HAIR' in me.materials[p.material_index].name for v in p.vertices]; s.vpart[hv] = 'H'          # 头发会自己让开，不算身体
        s.polys = [(tuple(p.vertices), s.vpart[p.vertices[0]]) for p in me.polygons]; s.bare = np.zeros(len(me.vertices), bool); s.barep = ['SKIN' in me.materials[p.material_index].name for p in me.polygons]
        for p, b in zip(me.polygons, s.barep):
            if b: s.bare[list(p.vertices)] = True
        # 脸的碰撞网格（静止姿势，挂在头骨上）
        fm = s.ob.matrix_world.inverted() @ s.face.matrix_world; bm = bmesh.new(); bm.from_mesh(s.face.data); bm.transform(fm)
        skin = [i for i, m in enumerate(s.face.data.materials) if 'SKIN' in m.name]; bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index not in skin], context='FACES'); bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:]); s.faceV = [v.co.copy() for v in bm.verts]; s.faceBVH = BVHTree.FromBMesh(bm); bm.free()
        mi = [i for i, m in enumerate(s.face.data.materials) if 'FaceMouth' in m.name][0]; mv = [fm @ s.face.data.vertices[v].co for p in s.face.data.polygons if p.material_index == mi for v in p.vertices]; mz = sum(v.z for v in mv) / len(mv)
        s.MOUTH = min((v for v in s.faceV if abs(v.x) < .008 and abs(v.z - mz) < .02), key=lambda v: abs(v.z - mz) + v.y).copy(); s.CHIN = min((v for v in s.faceV if abs(v.x) < .01 and v.y < -.02), key=lambda v: v.z).copy()
        s.leg_setup(); s.log = {}; s._tips = {}; s.shq = {}; s.shmv = {}; s.fix = {}
    def fit_sleeves(s, back, out, squeeze, reach):
        '大袖口往小臂方向收一截、收窄一圈；和页面 vrm_viewer.html 的 fitSleeves 是同一个算法，改一边要改另一边'
        me = s.body.data; mw = s.ob.matrix_world.inverted() @ s.body.matrix_world; mi = mw.inverted(); cloth = {v for q in me.polygons if 'CLOTH' in me.materials[q.material_index].name for v in q.vertices} - {v for q in me.polygons if 'SKIN' in me.materials[q.material_index].name for v in q.vertices}
        for side in 'LR':
            w, e = s.REST[B(side + '_Hand')].translation, s.REST[B(side + '_LowerArm')].translation; ax = (w - e).normalized()
            for i in cloth:
                p = mw @ me.vertices[i].co - w; al = p.dot(ax); r = p - ax * al
                if al < -back or al > .2 or r.length > .16: continue
                t = min(1., (al + back) / (back + reach)); me.vertices[i].co = mi @ (w + ax * (-back + t * (back + out)) + r * (1 - squeeze * t * t * (3 - 2 * t)))
        me.update()
    def upd(s): bpy.context.view_layer.update()
    def rot(s, name, *r):
        q = Q()
        for ax, d in r: q = Q(ax, math.radians(d)) @ q
        s.rotq(name, q)
    def rotq(s, name, q): m = s.REST[name].to_quaternion(); s.pb[name].rotation_quaternion = m.inverted() @ q @ m
    def setworld(s, name, R3): m = (R3 @ s.REST[name].to_3x3()).to_4x4(); m.translation = s.pb[name].head; s.pb[name].matrix = m
    # ---- 手的网格 ----
    def hand(s, side, fore=False):
        allb, W, co, part = s.skin[side]; Ms = np.array([np.array(s.pb[n].matrix @ s.REST[n].inverted()) for n in allb]); k = part >= 0 if not fore else part < 0
        return np.einsum('vb,bij,vj->vi', W[k], Ms, co[k])[:, :3], part[k]
    TOP = None          # 桌上的纸、书有多厚（desk_top.py 的 DeskTop）；没有就当光桌面
    def under(s, p, soft=True): return s.DESK + (s.TOP.at(p[:, 0], p[:, 1], soft) if s.TOP and len(p) else 0.)
    def desk_gap(s, side, fore=False, part=None, soft=True):
        '最低的点离桌面（或者桌上的纸、书）多高（只看在桌子范围里的；负数 = 穿进去）'
        p, w = s.hand(side, fore); k = (p[:, 1] < s.EDGE + .004) & (np.abs(p[:, 0]) < s.HALF)
        if part is not None: k &= part(w)
        return float((p[k, 2] - s.under(p[k], soft)).min()) if k.any() else 9.
    def face_gap(s, side):
        '手离脸最近多远（负数 = 穿进脸里）'
        Hi = (s.pb[B('C_Head')].matrix @ s.REST[B('C_Head')].inverted()).inverted(); p, _ = s.hand(side); best = 9.
        for a in p[::2]:
            q = Hi @ V(a); r = s.faceBVH.find_nearest(q, .12)
            if r[0] is not None: d = (q - r[0]); best = min(best, d.length if d.dot(r[1]) > 0 else -d.length)
        return best
    def body_now(s):
        Ms = np.array([np.array(s.pb[n].matrix @ s.REST[n].inverted()) for n in s.allbn]); return np.einsum('vk,vkij,vj->vi', s.allw, Ms[s.allid], s.allco)[:, :3]
    def inside(s, co, who, against, step=2, near=.03, bare=False):
        '一组顶点（按部位名）有没有钻进另一组面里：返回最深多少米（正数 = 穿进去）。bare：只看皮肤，不算衣服'
        fs = [p for (p, k), b in zip(s.polys, s.barep) if k in against and (b or not bare)]; tree = BVHTree.FromPolygons(co.tolist(), fs); worst = 0.; k = np.isin(s.vpart, who) & (s.bare | (not bare)); lo, hi = co[np.isin(s.vpart, against)].min(0) - .005, co[np.isin(s.vpart, against)].max(0) + .005
        s.hit = ''
        for a, j in zip(co[k][::step], np.flatnonzero(k)[::step]):
            if (a < lo).any() or (a > hi).any(): continue
            q = V(a); r = tree.find_nearest(q, near)
            if r[0] is not None and (q - r[0]).dot(r[1]) < 0:
                # 真在里面：往两个相反方向射线都得先碰到背面
                h1, h2 = tree.ray_cast(q, r[1], .2), tree.ray_cast(q, -r[1], .2)
                if h1[0] is not None and h2[0] is not None and h1[1].dot(r[1]) > 0 and h2[1].dot(-r[1]) > 0 and r[3] > worst: worst = r[3]; s.hit = s.allbn[s.allid[j, 0]][6:]
        return worst
    # ---- 身体 ----
    def torso(s, t, dur, lean=6., twist=0., side=0., hp=2., hy=0., hr=0., shL=(0, 0), shR=(0, 0), hips=(0, 0), tilt=-3., breath=1., cyc=None, chain=None, feet=None):
        """lean 前倾 twist 往她左转 side 往她左歪；hp 低头 hy 往她左转头 hr 往她左歪头；shX=(抬肩, 往前)"""
        c = cyc or max(1, round(dur / 3.3)); br = math.sin(2 * math.pi * c * t / dur) * breath; w = lambda a, n, p=0.: a * math.sin(2 * math.pi * n * t / dur + p); s.br = br; r = s.rot
        s.pb[B('C_Hips')].location = s.REST[B('C_Hips')].to_3x3().inverted() @ V((hips[0] + w(.0015, 1), hips[1], -s.SEAT)); r(B('C_Hips'), (X, tilt + w(.3, 1, 1)), (Y, side * .15))
        l, tw, sd, p_, y_, r_ = chain or ((lean,) * 3, (twist,) * 3, (side,) * 3, (hp,) * 2, (hy,) * 2, (hr,) * 2)
        r(B('C_Spine'), (X, l[0] * .45), (Z, tw[0] * .3), (Y, sd[0] * .35 + w(.4, 1, .5))); r(B('C_Chest'), (X, l[1] * .35 - br * .7), (Z, tw[1] * .4), (Y, sd[1] * .3)); r(B('C_UpperChest'), (X, l[2] * .2 - br * .8), (Z, tw[2] * .3), (Y, sd[2] * .2))
        a, b, c = w(.6, 2, .3) + w(.4, 3, 1) + br * .5, w(.8, 1, 2) + w(.4, 2), w(.5, 1, 1); r(B('C_Neck'), (X, (p_[0] + a) * .4), (Z, (y_[0] + b) * .4), (Y, (r_[0] + c) * .4)); r(B('C_Head'), (X, (p_[1] + a) * .6), (Z, (y_[1] + b) * .6), (Y, (r_[1] + c) * .6))
        for S, g, sh in (('L', 1, shL), ('R', -1, shR)):
            r(B(S + '_Shoulder'), (Y, -g * (br * 1.2 + sh[0])), (Z, -g * (3 + sh[1]))); s.shq[S] = s.pb[B(S + '_Shoulder')].rotation_quaternion.copy(); s.shmv[S] = False
        s.upd(); s.legs(feet or {}); s.upd()
    # ---- 腿：脚踩在地上不动，膝盖按腿长反算 ----
    FLOOR = 0.; STANCE = None          # STANCE = {边: dict(x, y 脚踝在地面上的位置, yaw 脚尖往外多少度, pitch 正=踮脚 负=翘脚尖, knee 膝盖往外偏多少)}
    def leg_setup(s):
        s.LEG = {}; s.footup = {}; s.legout = 0.; nm = np.array([s.allbn[i][6:] for i in s.allid[:, 0]])
        for S in 'LR':
            a = {n: s.REST[B(f'{S}_{n}')].translation.copy() for n in ('UpperLeg', 'LowerLeg', 'Foot')}; f = s.allco[np.isin(nm, [S + '_Foot', S + '_ToeBase'])][:, :3]; low = f[f[:, 2] < f[:, 2].min() + .012]; s.LEG[S] = dict(a=a, L=((a['UpperLeg'] - a['LowerLeg']).length, (a['LowerLeg'] - a['Foot']).length), h=a['Foot'].z - f[:, 2].min(), toe=low[:, 1].min() + .012 - a['Foot'].y, heel=low[:, 1].max() - a['Foot'].y, v=f - np.array(a['Foot']))
        hair = {v for p in s.body.data.polygons if 'HAIR' in s.body.data.materials[p.material_index].name for v in p.vertices}; s.trunk = np.isin(nm, ['C_Hips', 'C_Spine', 'C_Chest', 'C_UpperChest']) & np.array([i not in hair for i in range(len(nm))])
        s.legvert = {S: np.flatnonzero(np.isin(nm, [S + '_Foot', S + '_ToeBase'])) for S in 'LR'}
    def legs(s, feet):
        for S, g in (('L', 1), ('R', -1)):
            q = dict(s.STANCE[S]); [q.__setitem__(k, q.get(k, 0.) + v) for k, v in feet.get(S, {}).items()]; e = s.LEG[S]; pt = q.get('pitch', 0.); yaw = Mx.Rotation(math.radians(g * q.get('yaw', 0.)), 3, 'Z'); tip = V((0, e['toe'] if pt > 0 else e['heel'], 0)); Rf = yaw @ Mx.Rotation(math.radians(pt), 3, 'X')
            ank = V((q['x'], q['y'], s.FLOOR + .0006 + q.get('lift', 0.))) + yaw @ tip + Rf @ (V((0, 0, e['h'])) - tip); ank.z = s.FLOOR + .0008 + q.get('lift', 0.) - float((e['v'] @ np.array(Rf).T)[:, 2].min()); hip = s.pb[B(S + '_UpperLeg')].head.copy(); d = ank - hip; L1, L2 = e['L']; far = min(d.length, (L1 + L2) * .9985); d.normalize(); ca = (L1 * L1 + far * far - L2 * L2) / (2 * L1 * far); pole = V((g * q.get('knee', 0.), -1, .6)); p = (pole - d * pole.dot(d)).normalized()
            kn = hip + d * L1 * ca + p * L1 * math.sqrt(max(0, 1 - ca * ca)); an = hip + d * far; fwd = (p if (p - d * p.dot(d)).length > 1e-6 else V((0, -1, 0)))
            for n, a, b, a0, b0 in (('UpperLeg', hip, kn, e['a']['UpperLeg'], e['a']['LowerLeg']), ('LowerLeg', kn, an, e['a']['LowerLeg'], e['a']['Foot'])):
                u, u0 = (b - a).normalized(), (b0 - a0).normalized(); f0 = V((0, -1, 0)); s.setworld(B(f'{S}_{n}'), basis(u, fwd - u * fwd.dot(u)) @ basis(u0, f0 - u0 * f0.dot(u0)).transposed()); s.upd()
            s.setworld(B(S + '_Foot'), Rf); s.kneez = max(getattr(s, 'kneez', 0), kn.z) if S == 'R' else kn.z; s.legout = (ank - an).length; s.footup[S] = q.get('lift', 0.)
    # ---- 手指、手臂 ----
    FN = ('Index', 'Middle', 'Ring', 'Little')
    def fingers(s, side, curl, spread=1.5, thumb=None):
        'curl: 每根手指三节的角度 {指:(a,b,c)}'
        g = -1 if side == 'R' else 1
        for i, f in enumerate(s.FN):
            for j in (1, 2, 3): s.rot(B(f'{side}_{f}{j}'), (Y, g * curl[f][j - 1]), *([(Z, -g * spread * (1.5 - i))] if j == 1 else []))
        prev = Q()
        for n, q in zip((1, 2, 3), s.thumb_q(side, thumb)): s.rotq(B(f'{side}_Thumb{n}'), prev.inverted() @ q); prev = q
    def thumb_q(s, side, thumb):
        '拇指按“在手掌坐标里指向哪”来摆：x 手指方向 y 拇指侧 z 掌心朝向'
        g = -1 if side == 'R' else 1; roll = 42. * max(0., min(1., (thumb[0][2] - .10) / .55)); out = []
        for n, d in zip((1, 2, 3), thumb):
            b = s.bones[B(f'{side}_Thumb{n}')]; d = V((g * d[0], -d[1], -d[2])).normalized(); out.append(Q(d, math.radians(g * s.ROLL * roll)) @ (b.tail_local - b.head_local).normalized().rotation_difference(d))
        return out
    ROLL = 1
    def hand_pts(s, side, curl, thumb, spread=1.5):
        '手腕不动，只换手指的姿势时整只手的网格在哪。不改骨架，纯算，一次零点几毫秒'
        allb, W, co, part = s.skin[side]; g = -1 if side == 'R' else 1; k = part >= 0; Hd = s.pb[allb[0]].matrix @ s.REST[allb[0]].inverted(); Ms = [Hd]; piv = lambda n, q: Mx.Translation(s.bones[n].head_local) @ q.to_matrix().to_4x4() @ Mx.Translation(-s.bones[n].head_local); M_ = Hd; prev = Q()
        for n, q in zip((1, 2, 3), s.thumb_q(side, thumb)): M_ = M_ @ piv(B(f'{side}_Thumb{n}'), prev.inverted() @ q); prev = q; Ms.append(M_)
        for i, f in enumerate(s.FN):
            M_ = Hd
            for j in (1, 2, 3):
                q = Q(Y, math.radians(g * curl[f][j - 1]))
                if j == 1: q = Q(Z, math.radians(-g * spread * (1.5 - i))) @ q
                M_ = M_ @ piv(B(f'{side}_{f}{j}'), q); Ms.append(M_)
        Ms += [s.pb[n].matrix @ s.REST[n].inverted() for n in allb[len(Ms):]]; return np.einsum('vb,bij,vj->vi', W[k], np.array([np.array(m) for m in Ms]), co[k])[:, :3], part[k]
    def tips(s, side):
        '每根手指网格的指尖离最后一节骨头根部多远（骨头比网格长，不能拿骨头末端当指尖）'
        if side not in s._tips:
            allb, W, co, part = s.skin[side]; out = {}
            for i, f in enumerate(('Thumb',) + s.FN):
                b = s.bones[B(f'{side}_{f}3')]; a = (b.tail_local - b.head_local).normalized(); out[f] = max((V(c[:3]) - b.head_local).dot(a) for c in co[part == 3 + i * 3])
            s._tips[side] = out
        return s._tips[side]
    def pad(s, side, f):
        '指腹的中心（离指尖几毫米、骨头正中），骨架坐标，要先 upd'
        b = s.pb[B(f'{side}_{f}3')]; return b.head + (b.tail - b.head).normalized() * (s.tips(side)[f] * .74)
    RAD = dict(Thumb=(.0105, .0085, .0060), Index=(.0076, .0066, .0054), Middle=(.0078, .0068, .0056), Ring=(.0074, .0064, .0052), Little=(.0066, .0056, .0046))
    def bones_at(s, side, curl, thumb, spread):
        '手指骨架在手掌坐标里的折线（手腕为原点）：{指: 4 个点}。查手指自己互相有没有穿'
        g = -1 if side == 'R' else 1; o = s.bones[B(side + '_Hand')].head_local; out = {}; T_ = s.tips(side)
        def chain(f, qs):
            p = s.bones[B(f'{side}_{f}1')].head_local - o; ps = [p]
            for j, q in enumerate(qs):
                b = s.bones[B(f'{side}_{f}{j + 1}')]; v = b.tail_local - b.head_local
                if j < 2: v = s.bones[B(f'{side}_{f}{j + 2}')].head_local - b.head_local
                else: v = v.normalized() * T_[f] * .84
                p = p + q @ v; ps.append(p)
            return np.array([(g * a.x, -a.y, -a.z) for a in ps])
        out['Thumb'] = chain('Thumb', s.thumb_q(side, thumb))
        for i, f in enumerate(s.FN):
            q = Q(); qs = []
            for j in (0, 1, 2):
                r = Q(Y, math.radians(g * curl[f][j])); q = q @ (Q(Z, math.radians(-g * spread * (1.5 - i))) @ r if j == 0 else r); qs.append(q)
            out[f] = chain(f, qs)
        return out
    def self_gap(s, side, curl, thumb, spread=1.5, thumb_only=False):
        '拇指和四指之间（以及相邻手指之间）最近的皮肤间隙，负数 = 穿进去；返回 (间隙, 哪两根)'
        P = s.bones_at(side, curl, thumb, spread); kh = (s.bones[B('L_Hand')].head_local - s.bones[B('L_Middle3')].head_local).length / .126; best = (9., '')
        for f in s.FN:
            for i in ((1, 2) if True else ()):
                for j in range(3): best = min(best, (seg_gap(P['Thumb'][i], P['Thumb'][i + 1], P[f][j], P[f][j + 1]) - (s.RAD['Thumb'][i] + s.RAD[f][j]) * kh, f'Thumb{i + 1}-{f}{j + 1}'))
        return best
    def thumb_fit(s, side, curl, spread, cost, seed=None, box=((6, 62), (-8, 66), (-4, 58), (-4, 70), (-30, 60)), n=420):
        '找一个拇指姿势让 cost 最小：先撒点，再在最好的几个附近缩小范围。cost(三节方向, 参数)'
        rng = np.random.RandomState(7); lo, hi = np.array(box, float).T; c0 = np.array((32, 24, 18, 14, 0) if seed is None else seed, float); sg = (hi - lo) / 3; best = (cost(TH(*c0), c0), c0)
        for i in range(n):
            q = np.clip(best[1] + rng.normal(size=5) * sg * max(.03, (1 - i / n) ** 2), lo, hi) if i > 60 or i % 2 else lo + (hi - lo) * rng.rand(5); v = cost(TH(*q), q)
            if v < best[0]: best = (v, q)
        return TH(*best[1]), best
    comfy = staticmethod(lambda q: ((q[0] - 34) / 30) ** 2 + ((q[1] - 28) / 30) ** 2 + (max(0, q[2] - 25) / 25) ** 2 + (max(0, q[3] - 30) / 25) ** 2 + ((q[4] - 5) / 45) ** 2)
    def armik(s, side, wrist, pole, hd, palm):
        g = -1 if side == 'R' else 1; u0, b0 = V((g, 0, 0)), V((0, -1, 0)); L1, L2 = s.L1, s.L2; at = lambda n: s.REST[B(f'{side}_{n}')].translation
        # 有的模型初始姿势胳膊不是完全水平的，按它自己的骨头方向算，手腕才落得准
        ua, ub = (at('LowerArm') - at('UpperArm')).normalized(), (at('Hand') - at('LowerArm')).normalized(); R0, R0b = (basis(k, (b0 - k * b0.dot(k)).normalized()) for k in (ua, ub))
        # 够远处的东西时肩膀跟着往前送，手肘不会一下子绷直（绷直的瞬间小臂会跳）
        sb = B(side + '_Shoulder'); ub_ = B(side + '_UpperArm')
        fix = s.fix.get(side)          # 第二遍：肩膀和手肘的走向已经整段抹平过（stage.py 的 smooth_arms），照着摆
        if fix: s.pb[sb].rotation_quaternion = s.shq[side] @ fix[0]; s.shmv[side] = True; s.upd()
        elif s.shmv.get(side): s.pb[sb].rotation_quaternion = s.shq[side]; s.shmv[side] = False; s.upd()
        sh = s.pb[ub_].head.copy(); need = (wrist - sh).length - (L1 + L2) * .88
        if need > 0 and side in s.shq and not fix:
            o = s.pb[sb].head.copy(); c = sh - o; dn = (wrist - sh).normalized(); ax = c.cross(dn); lever = ax.length
            if lever > 1e-4: s.setworld(sb, Q(ax.normalized(), .42 * math.tanh(need * need / (need + .028) / lever / .42)).to_matrix() @ (s.pb[sb].matrix.to_3x3() @ s.REST[sb].to_3x3().inverted())); s.shmv[side] = True; s.upd()
        sh = s.pb[ub_].head.copy(); d = wrist - sh; far = d.length; L = min(far, (L1 + L2) * .995); d.normalize(); ca = (L1 * L1 + L * L - L2 * L2) / (2 * L1 * L); pole = fix[1] if fix else pole; p = (pole - d * pole.dot(d)).normalized()
        el = sh + d * L1 * ca + p * L1 * math.sqrt(max(0, 1 - ca * ca)); w = sh + d * L; u = (el - sh).normalized(); f = (w - el).normalized(); b = f - u * f.dot(u); h = u.cross(b).normalized()
        s.setworld(B(side + '_UpperArm'), basis(u, b) @ R0.transposed()); s.upd(); Rf = basis(f, h.cross(f)) @ R0b.transposed(); Rh = basis(hd, palm) @ basis(u0, V((0, 0, -1))).transposed()
        rel = (Rf.transposed() @ Rh).to_quaternion(); tw = 2 * math.atan2(V((rel.x, rel.y, rel.z)).dot(ub), rel.w); tw = (tw + math.pi) % (2 * math.pi) - math.pi
        s.setworld(B(side + '_LowerArm'), Rf @ Mx.Rotation(tw * .55, 3, ub)); s.upd(); s.setworld(B(side + '_Hand'), Rh); s.upd()
        bend = math.degrees(math.acos(max(-1, min(1, hd.normalized().dot(f))))); s.info[side] = dict(fd=(round(f.x, 2), round(f.y, 2), round(f.z, 2)), twist=round(math.degrees(tw)), far=round(far, 3), elbow=el, bend=round(bend), lift=0., p=p); return el
    def arm(s, side, wrist, hd, palm, pole, curl, thumb, spread=1.5, guard=True):
        '摆一只手；guard：手的网格有一点低过桌面就整只手抬高'
        s.fingers(side, curl, spread, thumb); w = wrist.copy(); s.armik(side, w, pole, hd, palm); lift = 0
        if guard:
            for _ in range(3):
                gap = s.desk_gap(side)
                if gap > .0008: break
                lift += .001 - gap; s.armik(side, w + Z * lift, pole, hd, palm)
        s.info[side]['lift'] = lift; return lift
    def finger_part(s, i): return lambda q: (q >= 4 + i * 3) & (q < 7 + i * 3)
    def drape(s, side, gap, curl, thumb, spread, touch=.0012, hi=2.4, only=(0, 1, 2, 3)):
        '手腕不动，四根手指各自弯到刚好贴上（gap(部位) = 离目标多远）；够不着的停在自然弯度'
        out = dict(curl); base = {f: tuple(max(a, 6) for a in curl[f]) for f in s.FN}
        for i in only:
            f = s.FN[i]; part = s.finger_part(i); lo, best = 0., None
            for m in np.linspace(0, hi, 13):          # 从伸直往里弯，第一次碰上就停
                out[f] = tuple(a * m for a in base[f]); s.fingers(side, out, spread, thumb); s.upd()
                if gap(part) < touch: break
                best = m
            if best is None: best = 0.
            elif best < hi - .01:
                a, b = best, best + hi / 12
                for _ in range(6):
                    m = (a + b) / 2; out[f] = tuple(x * m for x in base[f]); s.fingers(side, out, spread, thumb); s.upd(); a, b = (m, b) if gap(part) > touch else (a, m)
                best = a
            else: best = 1.
            out[f] = tuple(x * best for x in base[f])
        s.fingers(side, out, spread, thumb); s.upd(); return out
    def wrap(s, side, gap, thumb, spread, touch=.0010, only=(0, 1, 2, 3), curl=None, ratio=(1., 1.12, .66)):
        """握东西：每根手指先整根均匀地弯到碰上，再把中节、末节接着往里收到贴住。gap(顶点) = 离目标多远"""
        out = {f: (6., 7., 4.) for f in s.FN} if curl is None else dict(curl)
        for i in only:
            f = s.FN[i]
            def ok(c, j=0):
                out[f] = tuple(c); p, w = s.hand_pts(side, out, thumb, spread); return gap(p[(w >= 4 + i * 3 + j) & (w < 7 + i * 3)]) > touch
            def close(fn, lo, hi, j=0):
                'fn(角度) 给三节的弯度：从 lo 往 hi 弯，第一次碰上就停'
                if not ok(fn(lo), j): return lo
                for a in np.linspace(lo, hi, 16)[1:]:
                    if not ok(fn(a), j): hi = a; break
                    lo = a
                else: return lo
                for _ in range(7): m = (lo + hi) / 2; lo, hi = (m, hi) if ok(fn(m), j) else (lo, m)
                return lo
            a = close(lambda a: [a * r for r in ratio], -8., 72.); c = [a * r for r in ratio]; c[1] = close(lambda b: [c[0], b, max(c[2], b * .45)], c[1], min(100., c[1] + 40), 1); c[2] = max(c[2], c[1] * .45); c[2] = close(lambda b: [c[0], c[1], b], c[2], max(c[2], c[1] * .7 + 10), 2); out[f] = tuple(c)
        return out
    def settle(s, side, xy, hd, palm, pole, thumb, spread=2., base=(20, 24, 14)):
        '手平放在桌上：掌根贴桌面，每根手指弯到指尖刚好碰到桌面'
        curl = {f: base for f in s.FN}; s.fingers(side, {f: (0, 0, 0) for f in s.FN}, spread, TH(*thumb) if isinstance(thumb, (list, np.ndarray)) else thumb); w = V((*xy, s.DESK + .03))
        for _ in range(3): s.armik(side, w, pole, hd, palm); w.z += .0012 - s.desk_gap(side, part=lambda q: q == 0)
        for i, f in enumerate(s.FN):
            lo, hi = 0., 2.2
            for _ in range(14):
                m = (lo + hi) / 2; curl[f] = tuple(a * m for a in base); p, k = s.hand_pts(side, curl, TH(*thumb) if isinstance(thumb, (list, np.ndarray)) else thumb, spread); q = p[(k >= 4 + i * 3) & (k < 7 + i * 3)]; gp = float((q[:, 2] - s.under(q)).min()); lo, hi = (m, hi) if gp > .0012 else (lo, m)
            curl[f] = tuple(a * lo for a in base)
        if isinstance(thumb, (list, np.ndarray)):          # 给的是关节角度：把 pal 找到拇指刚好碰到桌面
            q = list(thumb); lo, hi = -14., 40.
            for _ in range(10):
                q[1] = (lo + hi) / 2; p, k = s.hand_pts(side, curl, TH(*q), spread); z = p[:, 2] - s.under(p); lo, hi = (q[1], hi) if z[k == 3].min() > .0015 and z[k == 2].min() > .0008 else (lo, q[1])
            q[1] = lo; thumb = TH(*q)
        s.fingers(side, curl, spread, thumb); s.upd(); return dict(w=w, hd=hd, palm=palm, pole=pole, curl=curl, thumb=thumb, spread=spread)

# ---------------------------------------------------------------- 写 .vrma
HUMAN = {'C_Hips': 'hips', 'C_Spine': 'spine', 'C_Chest': 'chest', 'C_UpperChest': 'upperChest', 'C_Neck': 'neck', 'C_Head': 'head'}
for S, n in (('L', 'left'), ('R', 'right')):
    for a, b in (('Shoulder', 'Shoulder'), ('UpperArm', 'UpperArm'), ('LowerArm', 'LowerArm'), ('Hand', 'Hand'), ('UpperLeg', 'UpperLeg'), ('LowerLeg', 'LowerLeg'), ('Foot', 'Foot')): HUMAN[f'{S}_{a}'] = n + b
    for f in ('Index', 'Middle', 'Ring', 'Little'):
        for j, p in ((1, 'Proximal'), (2, 'Intermediate'), (3, 'Distal')): HUMAN[f'{S}_{f}{j}'] = n + f + p
    for j, p in ((1, 'Metacarpal'), (2, 'Proximal'), (3, 'Distal')): HUMAN[f'{S}_Thumb{j}'] = n + 'Thumb' + p
gl = lambda v: (v[0], v[2], -v[1])          # Blender -> glTF（人物朝 +Z，VRMA 的约定）
def write_vrma(path, rig, frames, hips):
    'frames: 每帧 {骨骼: 局部旋转}；hips: 每帧髋的位置（骨架坐标）'
    names = list(HUMAN); idx = {n: i for i, n in enumerate(names)}; nodes = []
    for n in names:
        b = rig.bones[B(n)]; p = b.parent
        while p and p.name[6:] not in idx: p = p.parent
        nodes.append(dict(name=n, translation=[round(c, 6) for c in gl(b.head_local - (p.head_local if p else V((0, 0, 0))))], _p=idx[p.name[6:]] if p and p.name[6:] in idx else -1))
    for i, n in enumerate(nodes):
        if n['_p'] >= 0: nodes[n['_p']].setdefault('children', []).append(i)
    for n in nodes: del n['_p']
    buf = b''; views, acc, samp, chan = [], [], [], []
    def put(a, typ):
        nonlocal buf
        views.append(dict(buffer=0, byteOffset=len(buf), byteLength=a.nbytes)); e = dict(bufferView=len(views) - 1, componentType=5126, count=len(a), type=typ)
        if typ == 'SCALAR': e.update(min=[float(a.min())], max=[float(a.max())])
        buf += a.tobytes(); acc.append(e); return len(acc) - 1
    T = put(np.arange(len(frames), dtype=np.float32) / FPS, 'SCALAR')
    for n in names:
        m = rig.REST[B(n)].to_quaternion(); q = np.zeros((len(frames), 4), np.float32); prev = None
        for i, fr in enumerate(frames):
            r = m @ fr[B(n)] @ m.inverted(); v = np.array([r.x, r.z, -r.y, r.w]); v = -v if prev is not None and v @ prev < 0 else v; prev = v; q[i] = v / np.linalg.norm(v)
        if np.abs(q - q[0]).max() < 1e-5: q = q[:1]; ti = put(np.zeros(1, np.float32), 'SCALAR')
        else: ti = T
        samp.append(dict(input=ti, output=put(q, 'VEC4'), interpolation='LINEAR')); chan.append(dict(sampler=len(samp) - 1, target=dict(node=idx[n], path='rotation')))
    samp.append(dict(input=T, output=put(np.array([gl(h) for h in hips], np.float32), 'VEC3'), interpolation='LINEAR')); chan.append(dict(sampler=len(samp) - 1, target=dict(node=0, path='translation')))
    js = dict(asset=dict(version='2.0', generator='motion_author/rig.py'), extensionsUsed=['VRMC_vrm_animation'], extensions=dict(VRMC_vrm_animation=dict(specVersion='1.0', humanoid=dict(humanBones={HUMAN[n]: dict(node=idx[n]) for n in names}))), scene=0, scenes=[dict(nodes=[0])], nodes=nodes, animations=[dict(name='motion', channels=chan, samplers=samp)], buffers=[dict(byteLength=len(buf))], bufferViews=views, accessors=acc)
    j = json.dumps(js, separators=(',', ':')).encode(); j += b' ' * (-len(j) % 4); buf += b'\0' * (-len(buf) % 4)
    open(path, 'wb').write(struct.pack('<III', 0x46546C67, 2, 28 + len(j) + len(buf)) + struct.pack('<II', len(j), 0x4E4F534A) + j + struct.pack('<II', len(buf), 0x004E4942) + buf)
