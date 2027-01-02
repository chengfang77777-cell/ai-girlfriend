"""把 outside.py 渲出来的景合成窗外那张图：空气感、天空、云、太阳月亮星星、光晕、一点景深，最后调色。
python outside_post.py <npz 目录> <输出目录> [房间,..] [时段,..] [install]   最后加 install 就直接放进 assets/scenes"""
import sys, math, os
import numpy as np
from scipy.ndimage import gaussian_filter, zoom
from PIL import Image
SRC, OUT = sys.argv[1:3]; ROOMS = sys.argv[3].split(',') if len(sys.argv) > 3 and sys.argv[3] else 'suwan xiaoman xianing zhiyi wennian ram rem'.split(); MODES = sys.argv[4].split(',') if len(sys.argv) > 4 else ['day', 'dusk', 'night', 'late']
H = lambda h: np.array([int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]) ** 2.2
# 天空按仰角走的几个颜色、云的受光面和背光面、雾的颜色、曝光
LOOK = dict(day=dict(sky=[(-.1, 'e4eef0'), (.02, 'd9eaf2'), (.14, 'a8d2ef'), (.34, '6aaee2'), (.8, '3c83c8')], lit='ffffff', shade='a9bfd6', haze='c9dfec', ev=.50, sat=1.06),
            dusk=dict(sky=[(-.1, 'ffc98c'), (.02, 'ffc488'), (.10, 'ffa67c'), (.22, 'e58c92'), (.40, '9c7bb0'), (.8, '4f5f9e')], lit='ffc79a', shade='8f6a94', haze='f3ab86', ev=.86, sat=1.10),
            night=dict(sky=[(-.1, '4c5f90'), (.03, '3c4f80'), (.16, '243460'), (.40, '152044'), (.8, '0c1430')], lit='5a6aa6', shade='1d2856', haze='2c3a72', ev=1.8, sat=1.08),
            late=dict(sky=[(-.1, '32416a'), (.03, '293760'), (.16, '1a264a'), (.40, '0f1936'), (.8, '090f26')], lit='46548a', shade='151d44', haze='202b5a', ev=1.75, sat=1.04))
FAR = dict(suwan=900, xiaoman=950, xianing=900, zhiyi=2600, wennian=700, ram=1700, rem=1700)          # 空气有多透：到这么远时褪掉六成
# 云：(横向 0~1, 竖向 0~1, 大小)。露在窗户里的那块各不一样
CLOUDS = dict(suwan=((.16, .80, .15), (.47, .69, .17), (.64, .86, .09), (.93, .74, .15)), xiaoman=((.10, .78, .13), (.42, .66, .15), (.60, .83, .12), (.86, .72, .17)), xianing=((.08, .86, .14), (.30, .78, .12), (.66, .84, .15), (.95, .76, .13)), zhiyi=((.07, .83, .11), (.28, .74, .13), (.56, .86, .10), (.78, .78, .15), (.97, .88, .10)), wennian=((.14, .77, .15), (.40, .86, .11), (.58, .70, .17), (.90, .80, .14)), ram=((.12, .84, .13), (.34, .76, .12), (.52, .90, .14), (.84, .80, .16)), rem=((.10, .84, .12), (.33, .80, .15), (.55, .90, .11), (.86, .80, .16)))


def fbm(h, w, seed, size, octaves=6, stretch=1.):
    r = np.random.RandomState(seed); out = np.zeros((h, w)); amp = 1.; s = size
    for _ in range(octaves):
        a, b = max(2, int(h / s * 1.) + 3), max(2, int(w / s / stretch) + 3); g = zoom(r.rand(a, b), (h / (a - 2.999), w / (b - 2.999)), order=3, mode='nearest', grid_mode=True)[:h, :w]
        out += amp * (np.pad(g, ((0, h - g.shape[0]), (0, w - g.shape[1])), 'edge') - .5); amp *= .52; s /= 2.03
        if s < 2: break
    return out


CLOUDS = {k: [(u, .55 + (v - .66) * .9, s * .92) for u, v, s in c] + [(.26, .93, .12), (.76, .92, .13)] for k, c in CLOUDS.items()}          # 窗里看得到的多半是下半张，云压低一点


def cumulus(h, w, spots, seed, light):
    '''一朵朵积云：大球上再长小球，像花菜。返回 (厚度 0~1, 受光 0~1)。light 是光从哪来 (右, 上, 朝我们)'''
    top = np.full((h, w), -1e3); r = np.random.RandomState(seed); yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    def ball(cx, cy, cz, q):
        x0, x1, y0, y1 = int(max(0, cx - q)), int(min(w, cx + q + 1)), int(max(0, cy - q)), int(min(h, cy + q + 1))
        if x1 <= x0 or y1 <= y0: return
        d = q * q - (xx[y0:y1, x0:x1] - cx) ** 2 - (yy[y0:y1, x0:x1] - cy) ** 2; k = d > 0; t = top[y0:y1, x0:x1]; t[k] = np.maximum(t[k], cz + np.sqrt(d[k]))
    for u, v, s in spots:
        cx, cy, S = u * w, (1 - v) * h, s * w * .62
        for i in range(11):
            a = (i - 5) / 5; q = S * .44 * (1 - .62 * abs(a) ** 1.5) * r.uniform(.8, 1.15); x, y = cx + a * S * 1.05, cy - q * .55 + S * .10 * r.normal(); ball(x, y, 0, q)
            for _ in range(15):
                b = r.uniform(-.25, math.pi + .25); e = r.uniform(0, 1); z = q * .8 * e; p = q * math.sqrt(1 - .6 * e * e); k = q * r.uniform(.20, .46); X, Y = x + p * .86 * math.cos(b), y - p * .86 * math.sin(b); ball(X, Y, z, k)
                for _ in range(5): c = r.uniform(-.3, math.pi + .3); ball(X + k * .8 * math.cos(c), Y - k * .8 * math.sin(c), z + k * .4, k * r.uniform(.25, .5))
    unit = w * .05; solid = top > -500; z = np.where(solid, top, -unit * .2); n = fbm(h, w, seed + 1, w * .03, 5) * unit * .55; z = gaussian_filter(z, w * .0022) + n
    base = np.full((h, w), 0.)          # 云底是平的，虚着收掉
    for u, v, s in spots: cy = (1 - v) * h; base = np.maximum(base, np.exp(-(((xx - u * w) / (s * w * .72)) ** 4)) * (1 / (1 + np.exp((yy - cy - s * w * .05 - n * .35) / (s * w * .035)))))
    thick = gaussian_filter(solid.astype(float), w * .0016); edge = np.clip(thick * 1.5 - .25 + fbm(h, w, seed + 2, w * .022, 5) * .9 * gaussian_filter(solid.astype(float), w * .004) * (1 - gaussian_filter(solid.astype(float), w * .006)), 0, 1) * np.clip(base * 1.25, 0, 1)
    gy, gx = np.gradient(gaussian_filter(z, w * .0030)); nrm = np.sqrt(gx * gx + gy * gy + 1); L = np.array(light) / np.linalg.norm(light); lam = (-gx * L[0] + gy * L[1] + L[2]) / nrm
    low = np.zeros((h, w))
    for u, v, s in spots: low = np.maximum(low, np.exp(-(((xx - u * w) / (s * w * .8)) ** 2)) * np.clip(((1 - v) * h - yy) / (s * w * .42) + .25, 0, 1))
    return gaussian_filter(edge, w * .0009), np.clip(.5 + .5 * lam, 0, 1) * (.42 + .58 * low)


def sky(mode, view, h, w, sun, seed, room):
    L = LOOK[mode]; tx = np.linspace(view[0], view[1], w)[None]; ty = np.linspace(view[3], view[2], h)[:, None]; el = ty / np.sqrt(1 + tx * tx); ks = [k for k, _ in L['sky']]; img = np.stack([np.interp(el, ks, [H(c)[i] for _, c in L['sky']]) for i in range(3)], -1); out = {}
    az, e = np.radians(sun); s = np.array((math.sin(az) * math.cos(e), math.cos(az) * math.cos(e), math.sin(e))); d = np.stack([tx * np.ones_like(ty), np.ones((h, w)), ty * np.ones_like(tx)], -1); d /= np.linalg.norm(d, axis=-1, keepdims=True); ang = np.degrees(np.arccos(np.clip(d @ s, -1, 1)))
    px = lambda a, b: ((math.tan(a) - view[0]) / (view[1] - view[0]) * w, (view[3] - math.tan(b) / math.cos(a)) / (view[3] - view[2]) * h)
    wisp = np.clip(gaussian_filter(fbm(h, w, seed + 40, w * .20, 6, 4.), w * .002) * 1.1, 0, 1)[..., None] * np.clip((el - .10) / .2, 0, 1)[..., None]          # 高处一缕一缕的薄云
    if mode == 'day': img += np.exp(-ang / 16)[..., None] * H('fff0cf') * .55; img = img * (1 - .50 * wisp) + .50 * wisp * 1.02
    elif mode == 'dusk': img += np.exp(-ang / 13)[..., None] * H('ffb060') * 1.05 + np.exp(-(ang / 2.4) ** 2)[..., None] * H('ffdd9a') * 1.3 + (1 / (1 + np.exp((ang - 1.0) * 12)))[..., None] * H('fff0c8') * 5; img = img * (1 - .6 * wisp) + .6 * wisp * (H('ff9c86') * 1.05)
    else:
        r = np.random.RandomState(seed); m = np.zeros((h, w)); k = int(520 * w * h / 1776 / 1100)
        for _ in range(k): x, y, b = r.randint(w), int(r.rand() ** 1.3 * h * .8), r.rand() ** 5; m[y, x] = .35 + 2.6 * b
        img += (gaussian_filter(m, .62 * w / 1776 + .2) * 2.2 * np.clip((el[..., None][..., 0] - .06) / .12, 0, 1))[..., None] * H('dfe8ff'); img = img * (1 - .45 * wisp) + .45 * wisp * H(L['lit']) * .55
        mu, mv = MOON[room]; mx, my, q = mu * w, (1 - mv) * h, .0125 * w; yy, xx = np.mgrid[0:h, 0:w]; rr = np.hypot(xx - mx, yy - my); soft = lambda x: 1 / (1 + np.exp(np.clip(x, -50, 50))); disc = soft((rr - q) / (.0007 * w)); dark = soft((np.hypot(xx - mx - q * .62, yy - my + q * .16) - q * .94) / (.0009 * w)); face = .86 + .30 * gaussian_filter(r.rand(h, w) - .5, q * .22) * q * .5; out['moon'] = (disc * (1 - dark * (mode == 'night')) * face)[..., None] * H('fff6dc') * 2.3; img += np.exp(-(rr / q / 3.2) ** .9)[..., None] * H('93a8e6') * .38
    a, b = cumulus(h, w, CLOUDS[room], seed, ((math.sin(az), .62, .55) if mode != 'dusk' else (math.sin(az) * 1.5, -.05, .35))); b = np.clip((b - .22) / .52, 0, 1)[..., None]; c = H(L['shade']) * (1 - b) + H(L['lit']) * b; c = c * .86 + img * .14
    if mode == 'dusk': c += np.exp(-ang / 15)[..., None] * H('ff9a50') * .8 * (1 - .5 * a[..., None])
    a = a[..., None] * (.97 if mode in ('day', 'dusk') else .62); c = c * (1.06 if mode == 'day' else 1.); img = img * (1 - a) + c * a
    if 'moon' in out: img += out['moon'] * (1 - a)
    return img, ang, el


SOFT = dict(suwan=1.7, xiaoman=1.7, xianing=1.9, zhiyi=1.3, wennian=1.8, ram=1.7, rem=1.8)
MOON = dict(suwan=(.385, .605), xiaoman=(.665, .58), xianing=(.455, .60), zhiyi=(.53, .595), wennian=(.47, .595), ram=(.44, .635), rem=(.41, .645))


def bloom(img, w, cut, k):
    e = np.maximum(img - cut, 0); e = np.minimum(e, 6.); return img + k * sum(a * np.stack([gaussian_filter(e[..., i], w * s) for i in range(3)], -1) for s, a in ((.0035, .55), (.011, .5), (.035, .35)))


def tone(x):
    'ACES 的近似曲线：高光慢慢收住，不死白'
    return np.clip((x * (2.51 * x + .03)) / (x * (2.43 * x + .59) + .14), 0, 1)


for room in ROOMS:
    for mode in MODES:
        p = f'{SRC}/{room}_{mode}.npz'
        if not os.path.exists(p): print('没有', p); continue
        D = np.load(p); rgb, a, z, view = D['rgb'].astype(np.float32), D['a'].astype(np.float32)[..., None], D['z'], D['view']; h, w = z.shape; L = LOOK[mode]; S, ang, el = sky(mode, view, h, w, D['sun'], 7 + len(room), room)
        ev = L['ev'] * 2; rgb = np.nan_to_num(rgb) * ev; z = np.where(a[..., 0] > .02, z, 1e5); k = (1 - np.exp(-.92 * (np.minimum(z, 2e4) / FAR[room]) ** 1.15))[..., None] * (.97 if mode in ('day', 'dusk') else .9)
        haze = H(L['haze']) * (1. if mode != 'day' else .96) + (np.exp(-ang / 17)[..., None] * H('ffb56a') * 1.0 if mode == 'dusk' else 0); rgb = rgb * (1 - k) + haze * a * k; img = rgb + S * (1 - a)
        near = np.clip(1 - z / 34, 0, 1)[..., None]; f = lambda s: np.stack([gaussian_filter(img[..., i], s * w / 1776) for i in range(3)], -1); img = bloom(img, w, 1.0 if mode == 'day' else .8, .16 if mode == 'day' else .34 if mode == 'dusk' else .50); img = f(SOFT[room]) * (1 - near) + f(SOFT[room] * 2.6) * near          # 镜头对着她，窗外虚一点，越近的越虚
        g = img.mean(-1, keepdims=True); img = np.maximum(g + (img - g) * L['sat'], 0); out = tone(img * .92) ** (1 / 2.2); Image.fromarray((out * 255 + .5).astype(np.uint8)).save(f'{OUT}/sky_{room}_{mode}.png')
        if 'install' in sys.argv: Image.open(f'{OUT}/sky_{room}_{mode}.png').save(f'{os.path.dirname(os.path.abspath(__file__))}/../../assets/scenes/{room}/sky_{mode}.webp', quality=90, method=6)
        print(room, mode, out.mean().round(3))
