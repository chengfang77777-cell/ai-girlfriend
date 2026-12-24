"""窗外：校园里的树、对面的宿舍楼、远处的城。白天 / 傍晚 / 夜晚各一张。"""
import random, math, os
from PIL import Image, ImageDraw, ImageFilter, ImageChops
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'art'); W, Ht = 1480, 920
H = lambda h: tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)); mix = lambda a, b, k: tuple(int(x + (y - x) * k) for x, y in zip(a, b))
def grad(st):
    im = Image.new('RGB', (1, Ht))
    for y in range(Ht):
        t = y / (Ht - 1)
        for (a, ca), (b, cb) in zip(st, st[1:]):
            if a <= t <= b: im.putpixel((0, y), mix(H(ca), H(cb), (t - a) / (b - a))); break
    return im.resize((W, Ht))
P = {'day': dict(sky=[(0, '6fb2e6'), (.45, 'b5dcf2'), (.75, 'eef6ee'), (1, 'eef6ee')], cl='ffffff', cs='cfe2ef', far='a9c6d6', b='e9dcc8', bs='cdbca6', win='8fb0c4', roof='b98a74', t=('4f8a4c', '6ea85a', '9cc873'), sun=None),
     'dusk': dict(sky=[(0, '5b6fa8'), (.35, 'd495a0'), (.62, 'ffb377'), (.8, 'ffdca0'), (1, 'ffdca0')], cl='ffc9a8', cs='b9809a', far='a3788f', b='c79583', bs='9a6f70', win='ffd98f', roof='86565a', t=('4a4a4e', '6d5e4c', 'b07a4a'), sun=(1060, 560, 62, 'fff1c9')),
     'night': dict(sky=[(0, '0f1738'), (.5, '1f2c5c'), (.8, '3a4377'), (1, '3a4377')], cl='34406f', cs='232d57', far='1c2549', b='2a315a', bs='20264a', win='ffd487', roof='1a2042', t=('10182f', '18243f', '223352'), sun=(1010, 210, 34, 'fdf6dc'))}
for name, p in P.items():
    R = random.Random(11); im = grad(p['sky']); d = ImageDraw.Draw(im)
    if name == 'night': 
        for _ in range(170): x, y = R.randrange(W), R.randrange(int(Ht * .6)); r = R.choice((0, 0, 1)); d.ellipse((x - r, y - r, x + r, y + r), fill=mix(H('ffffff'), H('6f7db5'), R.random() * .7))
    if p['sun']:
        x, y, r, c = p['sun']; g = Image.new('L', (W, Ht), 0); ImageDraw.Draw(g).ellipse((x - r * 4, y - r * 4, x + r * 4, y + r * 4), fill=130); g = g.filter(ImageFilter.GaussianBlur(r * 1.6)); im.paste(Image.new('RGB', (W, Ht), H(c)), (0, 0), g); d = ImageDraw.Draw(im); d.ellipse((x - r, y - r, x + r, y + r), fill=H(c))
    # 云：下面平、上面一团团
    for cx, cy, s in ((300, 210, 1.2), (820, 130, .8), (1240, 300, 1.35), (620, 380, .7)):
        for col, off in ((p['cs'], 10), (p['cl'], 0)):
            m = Image.new('L', (W, Ht), 0); e = ImageDraw.Draw(m); q = random.Random(int(cx))
            for i in range(13): x = cx + (i - 6) * 30 * s + q.uniform(-9, 9); r = s * (18 + 44 * math.cos((i - 6) / 6 * 1.45) * q.uniform(.75, 1.1)); e.ellipse((x - r * 1.15, cy - r + off, x + r * 1.15, cy + r * .62 + off), fill=235)
            e.rectangle((0, cy + 16 * s + off, W, Ht), fill=0); im.paste(Image.new('RGB', (W, Ht), H(col)), (0, 0), m.filter(ImageFilter.GaussianBlur(2.2)))
    d = ImageDraw.Draw(im); x = 0
    while x < W: w = R.randrange(40, 110); h = R.randrange(40, 170); d.rectangle((x, 640 - h, x + w, Ht), fill=mix(H(p['far']), H(p['sky'][-1][1]), R.uniform(.0, .28))); [d.rectangle((x + 8 + i * 13, 652 - h + j * 17, x + 12 + i * 13, 658 - h + j * 17), fill=H('ffd98f')) for i in range((w - 12) // 13) for j in range(h // 17) if name != 'day' and R.random() < (.45 if name == 'night' else .18)]; x += w + R.randrange(-6, 14)
    # 对面的宿舍楼
    for bx, bw, by in ((60, 430, 430), (980, 380, 470)):
        d.rectangle((bx, by, bx + bw, Ht), fill=H(p['b'])); d.rectangle((bx + bw - 60, by, bx + bw, Ht), fill=H(p['bs'])); d.rectangle((bx - 12, by - 16, bx + bw + 12, by + 4), fill=H(p['roof']))
        for j in range(8):
            for i in range((bw - 90) // 62):
                X, Y = bx + 24 + i * 62, by + 30 + j * 62; lit = name == 'day' or R.random() < (.55 if name == 'night' else .4); d.rectangle((X, Y, X + 38, Y + 36), fill=H(p['win']) if lit else mix(H(p['bs']), (20, 24, 40), .35)); d.line((X + 19, Y, X + 19, Y + 36), fill=H(p['b']), width=3); d.rectangle((X - 4, Y + 40, X + 42, Y + 46), fill=H(p['bs']))
    im = im.filter(ImageFilter.GaussianBlur(1.6)); d = ImageDraw.Draw(im)
    # 近处的树冠
    for tx, ty, tr in ((-10, 770, 210), (300, 820, 180), (560, 765, 200), (820, 820, 190), (1130, 800, 200), (1430, 750, 230)):
        for k, c in enumerate(p['t']):
            for _ in range(330 - 60 * k):
                a = R.uniform(0, 6.28); r = tr * math.sqrt(R.random()) * (1 - .16 * k); X, Y = tx + r * math.cos(a) - k * 16, ty + r * math.sin(a) * .8 - k * 26; s = R.uniform(8, 20) * (1 - .2 * k); d.ellipse((X - s, Y - s * .75, X + s, Y + s * .75), fill=mix(H(c), H(p['t'][min(2, k + 1)]), R.random() * .35))
    # 镜头对着她，窗外虚一点
    im.filter(ImageFilter.GaussianBlur(5)).save(f'{OUT}/sky_{name}.png')
