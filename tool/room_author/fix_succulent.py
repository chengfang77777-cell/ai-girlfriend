"""温念窗台上的多肉，烘焙之后补一次：珠子多肉（粉盆）烘出来几乎全黑，按旁边仙人球同一朝向受到的光，在四套贴图里补上颜色。
python fix_succulent.py [--shape]
  --shape：连网格一起挪——珠子原来悬在土上、垂盆的藤穿过窗台。只对 4.7 以前烘的 room.glb 用一次；wennian.py 里的尺寸已经改对，以后重新烘的不用加"""
import json, os, struct, sys, numpy as np
from PIL import Image, ImageDraw
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../assets/scenes/wennian/'); b = open(D + 'room.glb', 'rb').read(); n = struct.unpack('<I', b[12:16])[0]; j = json.loads(b[20:20 + n]); B = b[28 + n:]
def acc(i):
    a = j['accessors'][i]; v = j['bufferViews'][a['bufferView']]; c = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3}[a['type']]; return np.frombuffer(B, {5126: 'f4', 5123: 'u2', 5125: 'u4'}[a['componentType']], a['count'] * c, v.get('byteOffset', 0) + a.get('byteOffset', 0)).reshape(-1, c)
m = next(m for m in j['meshes'] if m['name'].startswith('room'))['primitives'][0]; P, U = acc(m['attributes']['POSITION']).astype(float), acc(m['attributes']['TEXCOORD_0']); X = acc(m['indices']).reshape(-1, 3).astype(int); SILL = .90; px = lambda i: -1.48 + i * .205
N = np.cross(P[X[:, 1]] - P[X[:, 0]], P[X[:, 2]] - P[X[:, 0]]); N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-12
def parts(i):
    '第 i 盆拆成一个个连着的小件：[(三角形, 顶点)]'
    ids = np.where((np.abs(P[:, 0] - px(i)) < .075) & (P[:, 1] < 1.04) & (P[:, 1] > .70) & (P[:, 2] < -1.7))[0]; inside = np.zeros(len(P), bool); inside[ids] = True; T = np.where(inside[X].all(1))[0]; key = {int(q): tuple(np.round(P[q], 5)) for q in ids}; up = {k: k for k in key.values()}
    def find(k):
        while up[k] != k: up[k] = up[up[k]]; k = up[k]
        return k
    for t in T:
        r = [find(key[int(q)]) for q in X[t]]; up[r[1]] = r[0]; up[find(r[2])] = find(r[0])
    g = {}
    for t in T: g.setdefault(find(key[int(X[t][0])]), []).append(t)
    return [(np.array(t), np.unique(X[t])) for t in g.values()]
size = lambda v: np.ptp(P[v], axis=0)
beads = [(t, v) for t, v in parts(3) if size(v).max() < .026]; trail = {i: parts(i) for i in (2, 6)}; Q = P.copy()
if '--shape' in sys.argv:
    for t, v in beads: Q[v, 1] -= .0132
    for i, s in ((2, 1.2), (6, 1.05)):
        top = SILL + .046 * s; hang = [(t, v) for t, v in trail[i] if size(v)[0] < .06 and size(v)[2] < .06]; lo = min(P[v, 1].min() for t, v in hang); f = lambda y: np.where(y < top, top - (top - y) * (top - SILL - .004) / max(1e-6, top - lo), y)
        for t, v in hang:
            if size(v).max() < .016: c = P[v, 1].mean(); Q[v, 1] += max(float(f(c)) - c, SILL + .001 - P[v, 1].min())       # 小珠子整颗挪，不压扁
            else: Q[v, 1] = f(P[v, 1])
    a = j['accessors'][m['attributes']['POSITION']]; o = 28 + n + j['bufferViews'][a['bufferView']].get('byteOffset', 0) + a.get('byteOffset', 0); out = bytearray(b); out[o:o + Q.size * 4] = Q.astype('<f4').tobytes(); open(D + 'room.glb', 'wb').write(out); print('挪了', int((np.abs(Q - P).max(1) > 1e-6).sum()), '个点')
lin = lambda c: (np.asarray(c, float) / 255) ** 2.2; ball = np.concatenate([t for t, v in parts(1) if .05 < size(v).max() < .085 and size(v)[1] > .05 and P[v, 1].min() > .93]); ball = ball[P[X[ball]].mean(1)[:, 1] > .962]; small = [t for i in (2, 6) for t, v in trail[i] if size(v)[0] < .06 and size(v)[2] < .06]
JOBS = ((np.concatenate([t for t, v in beads]), lin([156, 196, 140]), 42), (np.concatenate(small), lin([143, 192, 168]), 26)); CACTUS = lin([127, 174, 122])
for mode in ('day', 'dusk', 'night', 'late'):
    im = Image.open(f'{D}room_{mode}.webp').convert('RGB'); A = np.asarray(im); H, W = A.shape[:2]; pix = lambda t: A[np.clip((U[X[t]].mean(1)[:, 1] * H).astype(int), 0, H - 1), np.clip((U[X[t]].mean(1)[:, 0] * W).astype(int), 0, W - 1)]
    c = pix(ball).astype(float); ok = c.max(1) > (22 if mode in ('day', 'dusk') else 8); g, light = ball[ok], lin(c[ok]) / CACTUS; d = ImageDraw.Draw(im); count = []
    for tris, color, dark in JOBS:
        todo = tris[pix(tris).max(1) < dark]; count.append(len(todo))
        for t in todo:
            w = np.exp((N[g] @ N[t] - 1) * 9); L = (light * w[:, None]).sum(0) / w.sum(); q = [tuple(p) for p in U[X[t]] * (W, H) - .5]; col = tuple(int(v) for v in np.clip((color * L) ** (1 / 2.2) * 255, 0, 255)); d.polygon(q, fill=col, outline=col)
    im.save(f'{D}room_{mode}.webp', quality=92, method=6); print(mode, '参考面', len(g), '补了', count)
