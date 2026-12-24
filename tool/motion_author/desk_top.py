"""桌面上每一处真正有多高：纸、本子、书、桌垫都算。从收进应用的 room.glb 里量，手和手肘才不会按光桌面摆，压进书页里。

会拿起来的东西（room_prop_*）和猫另外查，不在这里。坐标和 rig.py 一样：她面朝 -Y，Z 朝上，单位米。
"""
import json, struct
import numpy as np
STEP = .002; X0, X1, Y0, Y1 = -.60, .60, -.80, -.18
class DeskTop:
    def __init__(s, glb: str, desk: float, thick: float = .06) -> None:
        'thick：比桌面高出这么多的（台灯、点心架）不能搁手，记成障碍'
        s.desk = desk; b = open(glb, 'rb').read(); n = struct.unpack('<I', b[12:16])[0]; g = json.loads(b[20:20 + n]); raw = b[28 + n:]; typ = {5126: '<f4', 5123: '<u2', 5125: '<u4', 5121: '<u1'}
        def acc(i):
            a = g['accessors'][i]; v = g['bufferViews'][a['bufferView']]; k = {'SCALAR': 1, 'VEC3': 3}[a['type']]; o = v.get('byteOffset', 0) + a.get('byteOffset', 0); t = np.dtype(typ[a['componentType']])
            if v.get('byteStride') in (None, t.itemsize * k): return np.frombuffer(raw, t, a['count'] * k, o).reshape(-1, k)
            return np.stack([np.frombuffer(raw, t, k, o + v['byteStride'] * j) for j in range(a['count'])])
        s.h = np.zeros((round((X1 - X0) / STEP), round((Y1 - Y0) / STEP)), np.float32)
        for nd in g['nodes']:
            if 'mesh' not in nd or any(w in nd['name'] for w in ('prop_', 'cat', 'sheer', 'sky', 'floor', 'wall', 'curtain')): continue
            for pr in g['meshes'][nd['mesh']]['primitives']:
                p = acc(pr['attributes']['POSITION']).astype(float); p = np.stack([p[:, 0], -p[:, 2], p[:, 1] - desk], 1); t = acc(pr['indices']).reshape(-1, 3).astype(int) if 'indices' in pr else np.arange(len(p)).reshape(-1, 3); q = p[t]
                k = (q[:, :, 2].max(1) > .0004) & (q[:, :, 2].min(1) < .5) & (q[:, :, 0].max(1) > X0) & (q[:, :, 0].min(1) < X1) & (q[:, :, 1].max(1) > Y0) & (q[:, :, 1].min(1) < Y1)
                for a, b_, c in q[k]:
                    d = (b_[0] - a[0]) * (c[1] - a[1]) - (b_[1] - a[1]) * (c[0] - a[0])
                    if abs(d) < 1e-10: continue
                    i0, j0 = (max(0, int((min(a[m], b_[m], c[m]) - lo) / STEP)) for m, lo in ((0, X0), (1, Y0))); i1, j1 = int((max(a[0], b_[0], c[0]) - X0) / STEP) + 1, int((max(a[1], b_[1], c[1]) - Y0) / STEP) + 1
                    i, j = np.mgrid[i0:min(i1 + 1, s.h.shape[0]), j0:min(j1 + 1, s.h.shape[1])]; x, y = X0 + i * STEP, Y0 + j * STEP; u = ((x - a[0]) * (c[1] - a[1]) - (y - a[1]) * (c[0] - a[0])) / d; v = ((b_[0] - a[0]) * (y - a[1]) - (b_[1] - a[1]) * (x - a[0])) / d; m = (u >= -.01) & (v >= -.01) & (u + v <= 1.01); z = a[2] + u * (b_[2] - a[2]) + v * (c[2] - a[2])
                    np.maximum.at(s.h, (i[m], j[m]), z[m])
        s.tall = s.h > thick; s.h[s.h < .0004] = 0.
        # 搁手用的：只算薄的东西（两厘米以内）；边缘放宽 6 毫米再抹平，手从纸边挪上去时不会一下子跳起来
        a = np.where(s.h > .022, 0., s.h); m = a.copy()
        for i in range(-3, 4):
            for j in range(-3, 4):
                if i * i + j * j <= 9: m = np.maximum(m, np.roll(np.roll(a, i, 0), j, 1))
        g = np.exp(-.5 * (np.arange(-5, 6) / 2.) ** 2); g /= g.sum(); s.thin = a; s.soft = np.apply_along_axis(lambda r: np.convolve(r, g, 'same'), 1, np.apply_along_axis(lambda r: np.convolve(r, g, 'same'), 0, m)).astype(np.float32)
    def at(s, x, y, soft: bool = False):
        '这些点下面的东西比桌面高多少。soft：搁手用的那张，边缘是斜的'
        i, j = np.clip(((np.asarray(x) - X0) / STEP).round().astype(int), 0, s.h.shape[0] - 1), np.clip(((np.asarray(y) - Y0) / STEP).round().astype(int), 0, s.h.shape[1] - 1); return (s.soft if soft else s.h)[i, j]
    def packed(s, step: int = 2) -> dict:
        '给页面用的小图（4 毫米一格，一格一个字节 = 0.1 毫米）：袖子搭在纸上、书边上时，压到那一处真正的高度。行 = 从里往外，列 = 从她右手到左手'
        import base64
        a = np.clip(np.round(s.soft[::step, ::step].T * 10000), 0, 255).astype(np.uint8); return dict(rect=[X0, Y0, X1, Y1], size=[a.shape[1], a.shape[0]], data=base64.b64encode(a.tobytes()).decode())
    def around(s, x, y, r: float, soft: bool = False):
        '以 (x, y) 为中心、半径 r 的圆里：(最低, 最高)'
        a = np.linspace(-r, r, 11); gx, gy = np.meshgrid(a, a); k = gx ** 2 + gy ** 2 <= r * r * 1.01; v = s.at(x + gx[k], y + gy[k], soft); return float(v.min()), float(v.max())
if __name__ == '__main__':
    import sys
    from PIL import Image
    d = DeskTop(sys.argv[1], float(sys.argv[2])); im = np.clip(d.h / .03, 0, 1) ** .5 * 255; Image.fromarray(im.T[::1].astype('uint8')).save(sys.argv[3])
