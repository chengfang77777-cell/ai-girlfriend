"""六间房窗外的景色，白天 / 傍晚 / 夜晚各一张：python sky_rooms.py [房间id..]
天空、云、星星、太阳月亮是一样的画法，下面的景各画各的。"""
import random, math, os, sys
from PIL import Image, ImageDraw, ImageFilter
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'art'); W, Ht = 1480, 920
H = lambda h: tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)); mix = lambda a, b, k: tuple(int(x + (y - x) * k) for x, y in zip(a, b))
def grad(st, w=W, h=Ht):
    im = Image.new('RGB', (1, h))
    for y in range(h):
        t = y / (h - 1)
        for (a, ca), (b, cb) in zip(st, st[1:]):
            if a <= t <= b: im.putpixel((0, y), mix(H(ca), H(cb), (t - a) / (b - a))); break
    return im.resize((w, h))
SKY = {'day': dict(sky=[(0, '6fb2e6'), (.45, 'b5dcf2'), (.75, 'eef6ee'), (1, 'eef6ee')], cl='ffffff', cs='cfe2ef', sun=None),
       'dusk': dict(sky=[(0, '5b6fa8'), (.35, 'd495a0'), (.62, 'ffb377'), (.8, 'ffdca0'), (1, 'ffdca0')], cl='ffc9a8', cs='b9809a', sun=(.70, .60, 62, 'fff1c9')),
       'night': dict(sky=[(0, '0f1738'), (.5, '1f2c5c'), (.8, '3a4377'), (1, '3a4377')], cl='34406f', cs='232d57', sun=(.66, .23, 34, 'fdf6dc'))}
LEAF = {'day': ('4f8a4c', '6ea85a', '9cc873'), 'dusk': ('4a4a4e', '6d5e4c', 'b07a4a'), 'night': ('10182f', '18243f', '223352')}
def base(name, R, clouds=((300, 210, 1.2), (820, 130, .8), (1240, 300, 1.35), (620, 380, .7)), sky=None, sun=None):
    p = SKY[name]; im = grad(sky or p['sky']); d = ImageDraw.Draw(im)
    if name == 'night':
        for _ in range(190): x, y = R.randrange(W), R.randrange(int(Ht * .6)); r = R.choice((0, 0, 1)); d.ellipse((x - r, y - r, x + r, y + r), fill=mix(H('ffffff'), H('6f7db5'), R.random() * .7))
    s = p['sun']
    if s:
        x, y, r, c = (sun or s[:2])[0] * W, (sun or s[:2])[1] * Ht, s[2], s[3]; g = Image.new('L', (W, Ht), 0); ImageDraw.Draw(g).ellipse((x - r * 4, y - r * 4, x + r * 4, y + r * 4), fill=130); g = g.filter(ImageFilter.GaussianBlur(r * 1.6)); im.paste(Image.new('RGB', (W, Ht), H(c)), (0, 0), g); d = ImageDraw.Draw(im); d.ellipse((x - r, y - r, x + r, y + r), fill=H(c))
    for cx, cy, s in clouds:
        for col, off in ((p['cs'], 10), (p['cl'], 0)):
            m = Image.new('L', (W, Ht), 0); e = ImageDraw.Draw(m); q = random.Random(int(cx))
            for i in range(13): x = cx + (i - 6) * 30 * s + q.uniform(-9, 9); r = s * (18 + 44 * math.cos((i - 6) / 6 * 1.45) * q.uniform(.75, 1.1)); e.ellipse((x - r * 1.15, cy - r + off, x + r * 1.15, cy + r * .62 + off), fill=235)
            e.rectangle((0, cy + 16 * s + off, W, Ht), fill=0); im.paste(Image.new('RGB', (W, Ht), H(col)), (0, 0), m.filter(ImageFilter.GaussianBlur(2.2)))
    return im
def tree(d, R, tx, ty, tr, cols, n=330, flat=.8):
    for k, c in enumerate(cols):
        for _ in range(n - 60 * k):
            a = R.uniform(0, 6.28); r = tr * math.sqrt(R.random()) * (1 - .16 * k); X, Y = tx + r * math.cos(a) - k * tr * .08, ty + r * math.sin(a) * flat - k * tr * .13; s = R.uniform(.04, .10) * tr * (1 - .2 * k); d.ellipse((X - s, Y - s * .75, X + s, Y + s * .75), fill=mix(H(c), H(cols[min(2, k + 1)]), R.random() * .35))
def hills(d, y, amp, col, seed, f=1.):
    r = random.Random(seed); ph = [r.uniform(0, 6.28) for _ in range(5)]; d.polygon([(0, Ht)] + [(x, y + amp * sum(math.sin(x / W * f * (2.2 ** i) * 4 + ph[i]) / (1.7 ** i) for i in range(5)) / 2) for x in range(0, W + 6, 6)] + [(W, Ht)], fill=col if isinstance(col, tuple) else H(col))
def block(d, R, name, bx, bw, by, body, side, win, roof=None, sx=62, sy=62, ww=38, wh=36, lit=.55):
    d.rectangle((bx, by, bx + bw, Ht), fill=H(body)); d.rectangle((bx + bw * .86, by, bx + bw, Ht), fill=H(side))
    if roof: d.rectangle((bx - 12, by - 16, bx + bw + 12, by + 4), fill=H(roof))
    for j in range(int((Ht - by) / sy)):
        for i in range(int((bw * .86 - 20) / sx)):
            X, Y = bx + 20 + i * sx, by + 26 + j * sy; on = name == 'day' or R.random() < (lit if name == 'night' else lit * .7); d.rectangle((X, Y, X + ww, Y + wh), fill=H(win) if on else mix(H(side), (20, 24, 40), .35))
soft = lambda im, r=1.6: im.filter(ImageFilter.GaussianBlur(r))
def xiaoman(n, R):
    'day: 操场看台、红色跑道、球馆，远处教学楼'
    im = base(n, R, ((180, 260, 1.1), (700, 160, 1.3), (1200, 230, .9))); d = ImageDraw.Draw(im); C = {'day': ('cfe0e6', 'e8ecec', 'c3cdd2', '86b4cc', 'c96a55', '78b35e', 'f4f0e6'), 'dusk': ('b98a94', 'd8a58f', 'a97878', 'ffd98f', 'a5544c', '7a7450', 'ffe0b4'), 'night': ('1b2449', '2b3463', '20284f', 'ffd487', '3a2a48', '1a2c3e', '8fa0e0')}[n]
    x = 0
    while x < W: w = R.randrange(60, 140); h = R.randrange(30, 120); d.rectangle((x, 600 - h, x + w, Ht), fill=mix(H(C[0]), H(SKY[n]['sky'][-1][1]), R.uniform(0, .3))); x += w
    block(d, R, n, 90, 420, 440, C[1], C[2], C[3], C[2]); block(d, R, n, 560, 330, 520, C[1], C[2], C[3], C[2], 54, 54, 34, 30)
    d.pieslice((930, 470, 1420, 860), 180, 360, fill=H(C[1])); d.pieslice((960, 500, 1390, 860), 180, 360, fill=H(C[2])); [d.rectangle((985 + i * 66, 600, 1030 + i * 66, 668), fill=H(C[3])) for i in range(6)]
    d.rectangle((0, 690, W, Ht), fill=H(C[5])); d.ellipse((160, 700, 1330, 980), fill=H(C[4])); d.ellipse((290, 738, 1200, 960), fill=H(C[5]))
    for k in range(3): d.arc((190 + k * 32, 708 + k * 10, 1300 - k * 32, 972 - k * 8), 180, 360, fill=H(C[6]), width=3)
    for x in (120, 1390): d.line((x, 690, x, 330), fill=H(C[2]), width=9); d.rectangle((x - 34, 306, x + 34, 344), fill=H('fff6cf' if n != 'day' else 'e9eef0'))
    im = soft(im); d = ImageDraw.Draw(im); [tree(d, R, x, y, r, LEAF[n]) for x, y, r in ((-20, 800, 200), (210, 880, 150), (1330, 860, 170), (1500, 770, 200))]; return im
def xianing(n, R):
    '窗前一排银杏，后面是老图书馆的砖楼和草坪'
    im = base(n, R, ((420, 150, 1.1), (1120, 210, 1.2))); d = ImageDraw.Draw(im); C = {'day': ('b5694f', '96543f', 'dfeaf0', '8a9a8c', '8fbb62'), 'dusk': ('9c5a4c', '7d4640', 'ffd48a', '6f5a5a', '8d7a48'), 'night': ('2c2444', '221c38', 'ffcf80', '1a2042', '18283a')}[n]
    hills(d, 560, 60, mix(H(C[3]), H(SKY[n]['sky'][-1][1]), .45), 5); block(d, R, n, 380, 700, 430, C[0], C[1], C[2], C[3], 74, 104, 34, 66, .7); d.polygon([(620, 430), (745, 300), (870, 430)], fill=H(C[0])); d.ellipse((718, 348, 772, 402), fill=H(C[2])); d.rectangle((0, 760, W, Ht), fill=H(C[4]))
    im = soft(im); d = ImageDraw.Draw(im); G = {'day': ('c9952f', 'e6b93f', 'f7dc7a'), 'dusk': ('8c5a34', 'c9803a', 'f0a850'), 'night': ('1d2036', '2a2c44', '3c3a50')}[n]; tk = {'day': '6b5440', 'dusk': '4a3638', 'night': '0f1428'}[n]
    for x, y, r in ((60, 470, 260), (560, 640, 170), (1010, 620, 180), (1420, 430, 290)): d.polygon([(x - r * .07, Ht), (x + r * .07, Ht), (x + r * .03, y), (x - r * .03, y)], fill=H(tk)); tree(d, R, x, y, r, G, 420, .95)
    [tree(d, R, x, 900, 130, LEAF[n], 240) for x in (250, 760, 1220)]; return im
def zhiyi(n, R):
    '二十几层看出去：一层层高楼，中间一条江'
    im = base(n, R, ((260, 180, 1.), (980, 120, 1.2))); d = ImageDraw.Draw(im); C = {'day': ('b9cfdc', 'd9e3e8', '9db4c4', 'eaf4fa', 'a9c8d8'), 'dusk': ('a5809a', 'b98a8c', '7a5f78', 'ffdf9a', 'e8a888'), 'night': ('1a2450', '17204a', '0f1738', 'ffd890', '26346c')}[n]
    for layer, (y0, lo, hi, k) in enumerate(((560, 60, 230, .5), (640, 80, 330, .22), (760, 60, 330, 0.))):
        x = -20
        while x < W:
            w = R.randrange(46, 104) + layer * 14; h = R.randrange(lo, hi); c = mix(H(C[0] if layer < 2 else C[2]), H(SKY[n]['sky'][-1][1]), k * R.uniform(.7, 1.2)); 
            if layer < 2 or not 560 < x < 900:
                d.rectangle((x, y0 - h, x + w, Ht), fill=c); d.rectangle((x + w * .74, y0 - h, x + w, Ht), fill=mix(c, H(C[2]), .4))
                if R.random() < .25: d.line((x + w * .4, y0 - h, x + w * .4, y0 - h - 46), fill=c, width=4)
                st = 9 + layer * 4; [d.rectangle((x + 6 + i * st, y0 - h + 10 + j * st * 1.25, x + 6 + i * st + st * .5, y0 - h + 10 + j * st * 1.25 + st * .62), fill=mix(H(C[3]), H(R.choice(('ffb86a', 'fff2d0', '9fc4ff'))), R.random() * .6)) for i in range(int((w - 10) / st)) for j in range(int(min(h + 200, 420) / st / 1.25)) if (R.random() < .5 if n == 'night' else R.random() < .22 if n == 'dusk' else (i + j) % 2 == 0)]
            x += w + R.randrange(-4, 16)
        if layer == 1: d.polygon([(560, 640), (840, 640), (1010, Ht), (430, Ht)], fill=H(C[4])); [d.line((R.randrange(500, 900), y, R.randrange(520, 940), y), fill=mix(H(C[3]), H(C[4]), .4), width=3) for y in range(660, 900, 9)]
    # 一座塔
    t = H(C[2]); d.polygon([(1090, 620), (1130, 620), (1116, 170), (1104, 170)], fill=t); d.ellipse((1072, 330, 1148, 392), fill=t); d.line((1110, 170, 1110, 80), fill=t, width=5)
    if n != 'day': [d.ellipse((1080 + i * 11, 354, 1086 + i * 11, 362), fill=H('ff9ec4')) for i in range(6)]; d.ellipse((1105, 76, 1115, 86), fill=H('ff6a6a'))
    return soft(im, 1.2)
def wennian(n, R):
    '矮矮的小区楼、红瓦、晾着的床单、远处的小山'
    im = base(n, R, ((340, 170, 1.4), (900, 260, 1.), (1300, 130, .9))); d = ImageDraw.Draw(im); C = {'day': ('b9d6b8', '97c08e', 'fbf0dc', 'e3d3b8', 'a6cbdc', 'd98a68'), 'dusk': ('a98a90', '8d7a70', 'e8b79a', 'b98878', 'ffdc92', 'a55a4c'), 'night': ('1f2b54', '1a2546', '2d3462', '222a52', 'ffd587', '2a2348')}[n]
    hills(d, 540, 90, C[0], 3); hills(d, 610, 60, C[1], 9, 1.4)
    for x, w, y in ((40, 330, 600), (420, 260, 650), (740, 340, 590), (1140, 300, 640)): block(d, R, n, x, w, y, C[2], C[3], C[4], None, 66, 70, 36, 38); d.polygon([(x - 24, y + 4), (x + w * .5, y - 80), (x + w + 24, y + 4)], fill=H(C[5])); d.polygon([(x + w * .5, y - 80), (x + w + 24, y + 4), (x + w * .72, y + 4)], fill=mix(H(C[5]), (30, 20, 30), .15))
    im = soft(im); d = ImageDraw.Draw(im); d.line((420, 690, 1140, 700), fill=mix(H(C[3]), (60, 60, 70), .4), width=3); [d.rectangle((470 + i * 92, 692, 540 + i * 92, 770), fill=mix(H(c), H(SKY[n]['sky'][1][1]), .0 if n == 'day' else .55)) for i, c in enumerate(('ffffff', 'f7c5c0', 'fdf0b8', 'bfe0ea', 'ffffff', 'd8c8ea'))]
    [tree(d, R, x, y, r, LEAF[n]) for x, y, r in ((-10, 850, 190), (330, 900, 160), (700, 890, 170), (1090, 890, 170), (1470, 820, 220))]; return im
def garden(n, R, wood=False):
    '宅邸的花园：远山、森林、修剪整齐的树篱和喷泉；厨房那边看出去是菜园和林子'
    im = base(n, R, ((260, 200, 1.2), (860, 140, 1.1), (1290, 270, 1.2))); d = ImageDraw.Draw(im); C = {'day': ('b5cbdc', '94b4c0', '6f9a7c', '8cc06a', '4f8450', 'e6dfd0', 'e88a9a'), 'dusk': ('a78aa8', '8a7490', '6a6260', '9a8a50', '4c5040', 'd9b49a', 'c0606a'), 'night': ('28346c', '202b5a', '182446', '1c3048', '101c30', '3a4576', '4a3a68')}[n]
    hills(d, 470, 130, C[0], 21, .9); hills(d, 540, 90, C[1], 8, 1.3); hills(d, 600, 40, C[2], 4, 2.2); [d.polygon([(x - s * .32, 640), (x + s * .32, 640), (x, 640 - s)], fill=mix(H(C[2]), H(C[4]), R.random() * .8)) for x, s in ((x, R.uniform(70, 170)) for x in range(-20, W + 30, 26))]
    d.rectangle((0, 640, W, Ht), fill=H(C[3]))
    if wood: [d.rectangle((60 + i * 250, 720 + (i % 2) * 40, 250 + i * 250, 760 + (i % 2) * 40), fill=mix(H(C[4]), (90, 60, 40), .4)) for i in range(6)]; [d.ellipse((70 + i * 250 + j * 32, 700 + (i % 2) * 40, 102 + i * 250 + j * 32, 730 + (i % 2) * 40), fill=H((C[4], C[6])[j % 3 == 1])) for i in range(6) for j in range(6)]
    else:
        d.polygon([(620, 640), (820, 640), (1120, Ht), (330, Ht)], fill=H(C[5])); d.ellipse((600, 690, 850, 760), fill=H(C[5])); d.ellipse((620, 696, 830, 744), fill=mix(H(C[0]), (255, 255, 255), .25 if n != 'night' else .05)); d.rectangle((716, 610, 734, 720), fill=H(C[5])); d.ellipse((676, 640, 774, 668), fill=H(C[5])); [d.arc((690 - k * 14, 580 - k * 4, 760 + k * 14, 690), 190, 350, fill=(255, 255, 255) if n != 'night' else (150, 170, 230), width=2) for k in range(3)]
        for s in (-1, 1):
            for k in range(4): x = 725 + s * (190 + k * 120); y = 660 + k * 26; r = 34 + k * 9; d.ellipse((x - r, y - r * 2.1, x + r, y + r * .5), fill=H(C[4])); d.ellipse((x - r * .8, y - r * 2, x + r * .3, y - r * .4), fill=mix(H(C[4]), H(C[3]), .5))
            d.rectangle((725 + s * 420 - 280, 800, 725 + s * 420 + 280, 860), fill=H(C[4])); [d.ellipse((x - 9, y - 7, x + 9, y + 7), fill=mix(H(C[6]), H('ffffff'), R.random() * (.5 if n == 'day' else .1))) for x, y in ((725 + s * 420 + R.uniform(-270, 270), R.uniform(792, 850)) for _ in range(46))]
    im = soft(im); d = ImageDraw.Draw(im); [tree(d, R, x, y, r, LEAF[n]) for x, y, r in (((-40, 620, 270), (1510, 600, 290)) if not wood else ((-10, 560, 280), (420, 860, 120), (1130, 850, 150), (1480, 560, 300)))]; return im
ram = garden; rem = lambda n, R: garden(n, R, True)
if __name__ == '__main__':
    for r in sys.argv[1:] or ('xiaoman', 'xianing', 'zhiyi', 'wennian', 'ram', 'rem'):
        for n in SKY: globals()[r](n, random.Random(11)).filter(ImageFilter.GaussianBlur(4 if r != 'zhiyi' else 2.6)).save(f'{OUT}/sky_{r}_{n}.png')
