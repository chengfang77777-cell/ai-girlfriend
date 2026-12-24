"""六间房里要贴的图：海报、照片墙、菜单、设计稿、菜谱……全部现画，不用外部素材。
python art_rooms.py [房间id..]"""
import math, random, sys, os
from PIL import Image, ImageDraw, ImageFont, ImageFilter
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'art'); R = random.Random(5)
FD = 'C:/Windows/Fonts/'
def F(s, b=False, serif=False, hand=False, it=False): return ImageFont.truetype(FD + ('georgiai.ttf' if it else 'STXINGKA.TTF' if hand and os.path.exists(FD + 'STXINGKA.TTF') else 'simsun.ttc' if serif else 'msyhbd.ttc' if b else 'msyh.ttc'), int(s))
H = lambda h: tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)); mixc = lambda a, b, k: tuple(int(x + (y - x) * k) for x, y in zip(H(a), H(b)))
def grad(w, h, stops):
    im = Image.new('RGB', (1, h))
    for y in range(h):
        t = y / (h - 1)
        for (a, ca), (b, cb) in zip(stops, stops[1:]):
            if a <= t <= b: im.putpixel((0, y), mixc(ca, cb, (t - a) / (b - a))); break
    return im.resize((w, h))
def new(w, h, c): im = Image.new('RGB', (w, h), H(c)); return im, ImageDraw.Draw(im)
def save(im, n): im.save(f'{OUT}/{n}.png')
def ridge(d, w, h, base, amp, color, seed, f=1.):
    r = random.Random(seed); ph = [r.uniform(0, 6.28) for _ in range(5)]; d.polygon([(0, h)] + [(x, base + amp * sum(math.sin(x / w * f * (2.2 ** i) * 4 + ph[i]) / (1.7 ** i) for i in range(5)) / 2) for x in range(0, w + 4, 4)] + [(w, h)], fill=H(color))
def rays(d, cx, cy, r, c1, n=24): [d.pieslice((cx - r, cy - r, cx + r, cy + r), i * 360 / n, (i + .5) * 360 / n, fill=H(c1)) for i in range(n)]
def star(d, x, y, r, c, k=.45, n=5, rot=-90): d.polygon([(x + (r if i % 2 == 0 else r * k) * math.cos(math.radians(rot + i * 180 / n)), y + (r if i % 2 == 0 else r * k) * math.sin(math.radians(rot + i * 180 / n))) for i in range(n * 2)], fill=H(c) if isinstance(c, str) else c)
def heart(d, x, y, s, c): d.polygon([(x + s * 16 * math.sin(t) ** 3 / 16, y - s * (13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)) / 16) for t in (i * math.pi / 30 for i in range(60))], fill=H(c))
def racket(d, x, y, s, c, rot=0.):
    P = lambda u, v: (x + s * (u * math.cos(rot) - v * math.sin(rot)), y + s * (u * math.sin(rot) + v * math.cos(rot))); ring = [P(.32 * math.cos(a), -.55 + .42 * math.sin(a)) for a in (i * math.pi / 24 for i in range(49))]
    for i in range(-5, 6): u = i * .055; q = .42 * math.sqrt(max(0, 1 - (u / .32) ** 2)); d.line([P(u, -.55 - q), P(u, -.55 + q)], fill=(255, 255, 255), width=1)
    for i in range(-7, 8): v = i * .055; q = .32 * math.sqrt(max(0, 1 - (v / .42) ** 2)); d.line([P(-q, -.55 + v), P(q, -.55 + v)], fill=(255, 255, 255), width=1)
    d.line(ring, fill=H(c), width=max(3, int(s * .05)), joint='curve'); d.line([P(0, -.13), P(0, .55)], fill=H(c), width=max(3, int(s * .04))); d.line([P(0, .55), P(0, .95)], fill=(40, 40, 48), width=max(5, int(s * .075)))
def shuttle(d, x, y, s, rot=0.):
    P = lambda u, v: (x + s * (u * math.cos(rot) - v * math.sin(rot)), y + s * (u * math.sin(rot) + v * math.cos(rot))); d.polygon([P(-.16, 0), P(.16, 0), P(.42, -.8), P(-.42, -.8)], fill=(250, 250, 246)); [d.line([P(u * .4, 0), P(u, -.8)], fill=(190, 196, 200), width=2) for u in (-.3, -.1, .1, .3)]; q = [P(.17 * math.cos(a), .02 + .2 * math.sin(a)) for a in (i * math.pi / 12 for i in range(13))]; d.polygon(q, fill=(214, 92, 72))
def face(d, x, y, r, hair, long=True, bg=None, eyes=True, bangs=True):
    if long: d.rounded_rectangle((x - r * 1.12, y - r * .9, x + r * 1.12, y + r * 1.7), r * .8, fill=H(hair))
    d.ellipse((x - r * 1.1, y - r * 1.15, x + r * 1.1, y + r * 1.05), fill=H(hair)); d.ellipse((x - r * .85, y - r * .75, x + r * .85, y + r * .98), fill=H('fbe0cd'))
    if bangs: d.pieslice((x - r * .98, y - r * 1.1, x + r * .98, y + r * .75), 180, 360, fill=H(hair)); d.polygon([(x - r * .3, y - r * .2), (x + r * .1, y - r * .2), (x - r * .1, y + r * .18)], fill=H(hair))
    if eyes: [d.arc((x + g * r * .42 - r * .17, y + r * .15, x + g * r * .42 + r * .17, y + r * .45), 180, 360, fill=(80, 50, 46), width=max(2, int(r * .08))) for g in (-1, 1)]; d.arc((x - r * .16, y + r * .4, x + r * .16, y + r * .65), 10, 170, fill=(190, 90, 84), width=max(2, int(r * .06))); [d.ellipse((x + g * r * .55 - r * .14, y + r * .42, x + g * r * .55 + r * .14, y + r * .58), fill=H('f7b9ab')) for g in (-1, 1)]
def cat_ico(d, x, y, r, c, eye='3a2a26'):
    d.ellipse((x - r, y - r * .82, x + r, y + r * .82), fill=H(c)); [d.polygon([(x + g * r * .92, y - r * .25), (x + g * r * .82, y - r * 1.15), (x + g * r * .25, y - r * .72)], fill=H(c)) for g in (-1, 1)]; [d.ellipse((x + g * r * .4 - r * .1, y - r * .1, x + g * r * .4 + r * .1, y + r * .14), fill=H(eye)) for g in (-1, 1)]; d.polygon([(x - r * .08, y + r * .2), (x + r * .08, y + r * .2), (x, y + r * .3)], fill=H('d9776f'))
def paste_rot(im, a, x, y, deg, border=0, bc=(252, 250, 244)):
    if border: b = Image.new('RGB', (a.width + border * 2, a.height + int(border * 3.4)), bc); b.paste(a, (border, border)); a = b
    m = Image.new('L', a.size, 255); a2 = a.rotate(deg, expand=True, resample=Image.BICUBIC); m2 = m.rotate(deg, expand=True, resample=Image.BICUBIC); sh = m2.filter(ImageFilter.GaussianBlur(5)).point(lambda v: v * .35); im.paste((40, 28, 20), (int(x - a2.width / 2 + 4), int(y - a2.height / 2 + 7)), sh); im.paste(a2, (int(x - a2.width / 2), int(y - a2.height / 2)), m2)
def text(d, xy, t, s, c='3a3230', b=False, a='mm', **k): d.multiline_text(xy, t, font=F(s, b, **k), fill=H(c), anchor=a, align='center', spacing=s * .35)
def lines(d, x0, x1, y0, n, dy, c='8a8580', w=5, seed=1):
    r = random.Random(seed)
    for i in range(n): d.line((x0, y0 + i * dy, x1 - (r.uniform(.05, .5) * (x1 - x0) if i % 5 == 4 else 0), y0 + i * dy), fill=H(c), width=w)

def scene(kind, w=300, h=230):
    if kind == 'sea': a = grad(w, h, [(0, '9fc9e6'), (.5, 'e9f1ee'), (.52, '4f93a8'), (1, '8fc4c0')]); d = ImageDraw.Draw(a); d.polygon([(0, h), (0, h * .82), (w * .5, h * .9), (w, h * .8), (w, h)], fill=H('ecd9b0'))
    elif kind == 'night': a = grad(w, h, [(0, '1f2a4d'), (1, '6a4f6d')]); d = ImageDraw.Draw(a); [d.rectangle((x, h - R.randrange(60, 150), x + 26, h), fill=H('27253f')) for x in range(0, w, 28)]; [d.rectangle((x, y, x + 4, y + 5), fill=H('ffd98a')) for x, y in ((R.randrange(6, w - 8), R.randrange(int(h * .5), h - 6)) for _ in range(70))]
    elif kind == 'market': a = grad(w, h, [(0, '2a2140'), (1, '7a3f3a')]); d = ImageDraw.Draw(a); [d.ellipse((x - 16, 30 + (i % 2) * 16, x + 16, 66 + (i % 2) * 16), fill=H('ff7a4a')) for i, x in enumerate(range(20, w, 44))]; [d.polygon([(x, 120), (x + 84, 120), (x + 74, 96), (x + 10, 96)], fill=H(c)) for x, c in ((4, 'd9584a'), (100, 'f0b34a'), (198, '4aa39a'))]; d.rectangle((0, 150, w, h), fill=H('4a2c30')); [d.ellipse((x - 5, 134, x + 5, 144), fill=H('ffe2a0')) for x in range(14, w, 22)]
    elif kind == 'court': a, d = new(w, h, '4f9a72'); d.polygon([(w * .12, h), (w * .3, h * .42), (w * .7, h * .42), (w * .88, h)], outline=(255, 255, 255), width=4); d.line((0, h * .58, w, h * .58), fill=(240, 240, 240), width=5); d.rectangle((0, 0, w, h * .36), fill=H('d8e2dc')); shuttle(d, w * .62, h * .3, 60, .6); racket(d, w * .28, h * .5, 90, 'e2574a', -.5)
    elif kind == 'food': a, d = new(w, h, '7a4a38'); d.ellipse((w * .2, h * .08, w * .8, h * .94), fill=H('f4efe6')); d.ellipse((w * .27, h * .18, w * .73, h * .85), fill=H('c23a24')); [d.ellipse((x, y, x + 26, y + 20), fill=H(c)) for x, y, c in ((110, 70, 'f2d6a0'), (150, 90, '6f9a4d'), (120, 120, 'e0a050'), (165, 125, 'f6ead8'), (140, 150, '7fab58'), (110, 145, 'd8603a'))]
    elif kind == 'girls': 
        a = grad(w, h, [(0, 'bfe0ee'), (.7, 'f6e8d6'), (1, 'a9c88a')]); d = ImageDraw.Draw(a)
        for x, c, s in ((w * .24, '7a4a38', 'f0a05a'), (w * .5, '3a3a44', '5fa8b8'), (w * .76, 'b8845a', 'e2756a')): d.rounded_rectangle((x - 34, h * .72, x + 34, h + 20), 20, fill=H(s)); face(d, x, h * .5, 28, c, x != w * .24)
    elif kind == 'kids':
        a = grad(w, h, [(0, 'cfe8f2'), (1, 'f8edd0')]); d = ImageDraw.Draw(a)
        for x, c, s in ((w * .14, '4a3a36', 'f0b04a'), (w * .34, '6b4a3a', 'e2756a'), (w * .66, '2f2b33', '6fb08a'), (w * .86, '5a3c30', '7a9ad0')): d.rounded_rectangle((x - 24, h * .78, x + 24, h + 20), 14, fill=H(s)); face(d, x, h * .66, 21, c, False)
        d.rounded_rectangle((w * .5 - 32, h * .62, w * .5 + 32, h + 20), 18, fill=H('f6ead8')); face(d, w * .5, h * .4, 30, '2b2428')
    elif kind == 'cat': a = grad(w, h, [(0, 'b9d3a0'), (1, '7fa36b')]); d = ImageDraw.Draw(a); d.ellipse((w * .22, h * .5, w * .78, h * 1.2), fill=H('dcdcda')); cat_ico(d, w * .5, h * .46, 52, 'dcdcda')
    elif kind == 'sunset': a = grad(w, h, [(0, '6a6fa8'), (.5, 'f0a07a'), (1, 'ffdca0')]); d = ImageDraw.Draw(a); d.ellipse((w * .4, h * .45, w * .62, h * .45 + w * .22), fill=H('fff0c9')); ridge(d, w, h, h * .8, h * .1, '5a4560', 4, 1.4)
    else: a = grad(w, h, [(0, 'f4d7da'), (1, 'e9b8a8')]); d = ImageDraw.Draw(a); [heart(d, R.randrange(w), R.randrange(h), 12, 'fff4f0') for _ in range(9)]
    return a.filter(ImageFilter.GaussianBlur(.7))

def xiaoman():
    # 打羽毛球的海报
    w, h = 600, 840; im, d = new(w, h, 'f7c948'); rays(d, w * .5, h * .52, 900, 'f3b52e'); d.ellipse((70, 230, 530, 690), fill=H('fff3cf')); racket(d, 300, 520, 330, 'e2574a', .55); shuttle(d, 420, 330, 130, 2.5); [d.line((455 + i * 16, 250 - i * 6, 540 + i * 14, 190 - i * 12), fill=H('e2574a'), width=9) for i in range(3)]; text(d, (w / 2, 110), '杀球！', 130, 'd1392e', True); text(d, (w / 2, 200), '羽毛球社 · 秋季招新', 38, '5a3a2a', True); d.rectangle((0, 742, w, h), fill=H('d1392e')); text(d, (w / 2, 792), '每周二、四 16:30　体育馆二楼', 34, 'fff3cf', True); save(im, 'xm_smash')
    # 手游海报
    im = grad(600, 840, [(0, '2b2f77'), (.55, '7a4fc0'), (1, 'f07aa8')]); d = ImageDraw.Draw(im); [star(d, R.randrange(600), R.randrange(600), R.uniform(3, 11), 'fff4c0', .3, 4) for _ in range(60)]; d.polygon([(300, 170), (470, 330), (430, 600), (300, 690), (170, 600), (130, 330)], fill=H('ffd257')); d.polygon([(300, 210), (435, 345), (402, 580), (300, 650), (198, 580), (165, 345)], fill=H('5fd0e8')); star(d, 300, 440, 118, 'fff6d8', .48); d.polygon([(40, 520), (130, 470), (150, 610)], fill=H('ffd257')); d.polygon([(560, 520), (470, 470), (450, 610)], fill=H('ffd257')); text(d, (300, 100), '星火争锋', 104, 'ffffff', True); text(d, (300, 760), 'S6 赛季　今天也要上分', 40, 'fff4c0', True); save(im, 'xm_game')
    # 一整块软木板：照片、贴纸、票根、课程表
    w, h = 1500, 1000; im, d = new(w, h, 'cfa06c'); px = im.load(); [px.__setitem__((R.randrange(w), R.randrange(h)), H(R.choice(('b98a58', 'dfb684', 'a87848')))) for _ in range(90000)]; im = im.filter(ImageFilter.GaussianBlur(.8)); d = ImageDraw.Draw(im)
    for k, x, y, r in (('girls', 230, 210, 5), ('court', 600, 180, -4), ('market', 250, 560, -6), ('food', 620, 540, 6), ('sea', 980, 200, 3), ('night', 1290, 230, -5)): paste_rot(im, scene(k), x, y, r, 14)
    tb, t = new(430, 360, 'fbf8ee'); text(t, (215, 30), '大一上 课程表', 28, '3a3230', True)
    for i in range(6): t.line((14 + i * 80.4, 56, 14 + i * 80.4, 346), fill=(150, 150, 150), width=2)
    for j in range(6): t.line((14, 56 + j * 58, 416, 56 + j * 58), fill=(150, 150, 150), width=2)
    for i, j, s, c in ((0, 1, '高数', 'f6b9a8'), (0, 3, '体育', 'b9dcc0'), (1, 2, '英语', 'bcd6f0'), (2, 1, '高数', 'f6b9a8'), (2, 4, '思政', 'e6dcc0'), (3, 2, '专业课', 'd8c6ec'), (4, 1, '英语', 'bcd6f0'), (4, 3, '实验', 'f8df9a')): t.rectangle((16 + i * 80.4, 58 + j * 58, 12 + (i + 1) * 80.4, 54 + (j + 1) * 58), fill=H(c)); text(t, (54 + i * 80.4, 85 + j * 58), s, 22)
    [text(t, (54 + i * 80.4, 85), s, 22, b=True) for i, s in enumerate('一二三四五')]; paste_rot(im, tb, 1040, 580, 2)
    for s, c, x, y, r in (('别赖床!!', 'ffe27a', 1370, 520, -6), ('AA火锅\n欠小雨38', 'f6b7a8', 1385, 740, 5), ('冲王者！', 'b9dcc0', 760, 850, -3), ('球拍换线', 'bcd6f0', 470, 860, 6)): a, t = new(190, 170, c); text(t, (95, 85), s, 36, b=True); paste_rot(im, a, x, y, r)
    a, t = new(330, 130, 'e2574a'); text(t, (150, 48), '新生杯羽毛球赛', 30, 'fff4e0', True); text(t, (150, 94), '女单 亚军', 34, 'ffe27a', True); [t.ellipse((302, 6 + i * 20, 318, 22 + i * 20), fill=H('cfa06c')) for i in range(6)]; paste_rot(im, a, 200, 860, 3)
    d = ImageDraw.Draw(im)
    for x, y, k in ((430, 390, 0), (820, 380, 1), (1180, 400, 2), (80, 400, 3), (820, 700, 4), (1040, 850, 5), (1210, 880, 0), (430, 700, 2)):
        d.ellipse((x - 50, y - 50, x + 50, y + 50), fill=(255, 255, 255)); d.ellipse((x - 43, y - 43, x + 43, y + 43), fill=H(('ffd257', '7fd0c0', 'f79ab0', '9ab8f0', 'ffb27a', 'c8a4e8')[k]))
        if k == 0: d.ellipse((x - 18, y - 12, x - 8, y + 2), fill=(70, 50, 40)); d.ellipse((x + 8, y - 12, x + 18, y + 2), fill=(70, 50, 40)); d.arc((x - 18, y - 6, x + 18, y + 24), 10, 170, fill=(70, 50, 40), width=5)
        elif k == 1: star(d, x, y, 32, 'ffffff')
        elif k == 2: heart(d, x, y, 28, 'ffffff')
        elif k == 3: cat_ico(d, x, y + 4, 28, 'ffffff')
        elif k == 4: shuttle(d, x, y + 12, 44)
        else: text(d, (x, y), '绝了', 34, 'ffffff', True)
    save(im, 'xm_board')
    im, d = new(520, 150, '2f8f8a'); d.polygon([(0, 0), (520, 75), (0, 150)], fill=H('2f8f8a')); d.rectangle((0, 0, 16, 150), fill=H('f7c948')); text(d, (190, 75), '江城大学', 52, 'fff6dc', True); save(im, 'xm_flag')
    im, d = new(300, 420, 'fbfaf4'); text(d, (150, 44), '麻辣烫（重辣）', 30, '2a2624', True); lines(d, 20, 280, 90, 9, 26, '9a9590', 4, 3); text(d, (150, 350), '备注：多放醋！\n再加一份宽粉', 26, 'c2392e', True); save(im, 'xm_receipt')
    im, d = new(600, 430, 'f6f7f2'); [d.line((0, 40 + i * 34, 600, 40 + i * 34), fill=(200, 214, 224), width=2) for i in range(12)]; text(d, (30, 58), '高数作业　P37', 34, '3b4a78', a='lm'); [text(d, (40, 124 + i * 68), s, 32, '3b4a78', a='lm') for i, s in enumerate(('lim (1+1/x)^x = e', "f'(x) = 3x²-2x ……?", '这题不会，明天问学委', 'ZZZ…'))]; racket(d, 510, 280, 90, 'e2574a', .4); save(im, 'xm_home')
def xianing():
    # 牌子：分区、安静
    im, d = new(760, 200, '3d2a20'); d.rectangle((10, 10, 749, 189), outline=H('c9a45c'), width=5); text(d, (380, 78), '三层东　自习区', 66, 'f4e4bc', True); text(d, (380, 150), 'READING ROOM', 30, 'c9a45c', it=True); save(im, 'xn_sign')
    im, d = new(300, 300, 'f6f0e0'); d.ellipse((20, 20, 280, 280), outline=H('8c3b34'), width=9); text(d, (150, 128), '静', 130, '8c3b34', True); text(d, (150, 226), '请轻声', 30, '8c3b34', True); save(im, 'xn_quiet')
    # 银杏的植物图谱
    im, d = new(560, 760, 'f3ead2'); [d.point((R.randrange(560), R.randrange(760)), fill=H('d9c9a4')) for _ in range(9000)]; d.rectangle((24, 24, 535, 735), outline=H('8a6a42'), width=3)
    d.line([(280, 640), (275, 420), (290, 220)], fill=H('7a5a3a'), width=8)
    for x, y, r, a in ((290, 200, 100, -90), (165, 310, 82, -150), (405, 330, 86, -35), (200, 470, 70, 165), (385, 500, 66, 20)):
        bx, by = 280 + (x - 280) * .15, y + 90; d.line([(bx, by), (x - r * .1 * math.cos(math.radians(a)), y - r * .1 * math.sin(math.radians(a)))], fill=H('8a7040'), width=4); P = [(x, y)] + [(x + (r * (1 - .10 * abs(math.sin(4 * t)) - (.35 if abs(t) < .06 else 0))) * math.cos(math.radians(a) + t), y + (r * (1 - .10 * abs(math.sin(4 * t)) - (.35 if abs(t) < .06 else 0))) * math.sin(math.radians(a) + t)) for t in (i * .05 for i in range(-22, 23))]; d.polygon(P, fill=H('d9a93a')); [d.line([(x, y), (x + r * .9 * math.cos(math.radians(a) + t), y + r * .9 * math.sin(math.radians(a) + t))], fill=H('b98826'), width=1) for t in (i * .16 for i in range(-6, 7))]
    text(d, (280, 690), 'Ginkgo biloba L.', 34, '5a4530', it=True); save(im, 'xn_ginkgo')
    # 地图、抽象的夜航船
    im, d = new(820, 560, 'e8d8b2'); d.rectangle((16, 16, 803, 543), outline=H('6a5136'), width=4)
    for sd, (cx, cy, rr) in enumerate(((190, 180, 95), (250, 380, 70), (440, 170, 84), (450, 350, 92), (620, 190, 120), (690, 420, 56))): q = random.Random(sd); P = [(cx + rr * q.uniform(.65, 1.25) * math.cos(t), cy + rr * .8 * q.uniform(.65, 1.25) * math.sin(t)) for t in (i * math.pi / 14 for i in range(28))]; d.polygon(P, fill=H(('c9a86a', 'b98f5a', 'a9b07a', 'c98f6a')[sd % 4]), outline=H('6a5136'))
    [d.line((16 + i * 98.5, 16, 16 + i * 98.5, 543), fill=H('b9a274'), width=1) for i in range(9)]; [d.line((16, 16 + i * 88, 803, 16 + i * 88), fill=H('b9a274'), width=1) for i in range(7)]; star(d, 94, 470, 44, '8c3b34', .3, 4); save(im, 'xn_map')
    # 笔记（工整）、题目、书页
    im, d = new(560, 780, 'fbf8ef'); [d.line((0, 74 + i * 36, 560, 74 + i * 36), fill=(206, 214, 226), width=2) for i in range(20)]; d.line((70, 0, 70, 780), fill=(226, 160, 150), width=2); text(d, (90, 52), '概率论 · 第四章', 32, '2f3f6a', True, a='lm')
    for i, (s, c) in enumerate((('4.1 数学期望', 'c2453a'), ('E(X)=∑ x·p(x)', '2f3f6a'), ('E(aX+b)=aE(X)+b', '2f3f6a'), ('4.2 方差', 'c2453a'), ('D(X)=E(X²)-[E(X)]²', '2f3f6a'), ('※ 必考！！', 'c2453a'), ('独立 → 不相关', '2f3f6a'), ('不相关 ≠ 独立', '2f3f6a'), ('例 3  P102', '4a7a5a'), ('  设 X~N(μ,σ²)…', '2f3f6a'), ('4.3 协方差', 'c2453a'))): text(d, (90, 128 + i * 52), s, 28, c, a='lm')
    d.rectangle((84, 214, 420, 252), outline=H('f0b04a'), width=4); d.rectangle((84, 370, 440, 408), outline=H('f0b04a'), width=4); save(im, 'xn_note')
    im, d = new(560, 780, 'f7f3e8'); text(d, (280, 60), '期中模拟卷（二）', 34, '2c2a2e', True); lines(d, 40, 520, 120, 17, 36, '8a867e', 6, 8); [text(d, (24, 120 + i * 180), f'{i + 1}.', 26, '2c2a2e', True, a='lm') for i in range(4)]; d.arc((380, 20, 520, 110), 0, 350, fill=H('c2453a'), width=6); text(d, (450, 66), '98', 52, 'c2453a', True); save(im, 'xn_exam')
    for n, sd in (('xn_page_l', 3), ('xn_page_r', 4)):
        im, d = new(420, 600, 'f6f0e2'); lines(d, 44, 376, 60, 24, 21, '8f8a80', 5, sd)
        if sd == 4: d.rectangle((90, 210, 330, 370), fill=H('e6ddc8')); d.line([(110, 350), (110, 225)], fill=H('5a544c'), width=3); d.line([(110, 350), (320, 350)], fill=H('5a544c'), width=3); d.line([(110 + i * 4, 350 - 110 * math.exp(-((i - 25) / 10) ** 2)) for i in range(52)], fill=H('c2453a'), width=4)
        save(im, n)
    for n, c, t in (('xn_n1', 'ffe27a', '明早8点\n占座!!'), ('xn_n2', 'c8e0b4', '抹茶蛋糕\n≠ 奖励你')): im, d = new(200, 200, c); text(d, (100, 100), t, 36, '4a3c34', True); save(im, n)
def zhiyi():
    # 大幅抽象画：几块叠着的颜色，一道金线
    w, h = 900, 1100; im, d = new(w, h, 'e9e2d6')
    for pts, c, a in (([(0, 0), (900, 0), (900, 300), (380, 470), (0, 360)], '3f4c6b', 235), ([(0, 330), (420, 440), (560, 1100), (0, 1100)], 'b7a3b8', 225), ([(900, 260), (430, 460), (520, 820), (900, 900)], 'd9a184', 230), ([(520, 800), (900, 870), (900, 1100), (560, 1100)], '56607a', 235)):
        m = Image.new('L', (w, h), 0); ImageDraw.Draw(m).polygon(pts, fill=a); m = m.filter(ImageFilter.GaussianBlur(9)); g = Image.effect_noise((w, h), 26).filter(ImageFilter.GaussianBlur(3)); t = Image.new('RGB', (w, h), H(c)); im.paste(t, (0, 0), Image.composite(m, m.point(lambda v: int(v * .82)), g.point(lambda v: 255 if v > 126 else 0).filter(ImageFilter.GaussianBlur(5))))
    d = ImageDraw.Draw(im); d.ellipse((330, 330, 620, 620), fill=H('f3ead8')); d.arc((90, 120, 760, 980), 200, 345, fill=H('c9a45c'), width=13); d.line([(120, 900), (430, 700), (820, 760)], fill=H('c9a45c'), width=6); save(im, 'zy_abs')
    # 改到第七版的方案
    im, d = new(1000, 700, 'fbfaf7'); text(d, (40, 48), 'MOSS & SALT　品牌焕新提案', 38, '2c2c34', True, a='lm'); text(d, (960, 48), 'V7', 42, 'b04a40', True, a='rm'); d.line((40, 84, 960, 84), fill=H('2c2c34'), width=3)
    for i, c in enumerate(('3d5a4c', 'c9a45c', 'e8ded0', '6b7a8c', 'b5684f')): d.rectangle((40 + i * 78, 110, 112 + i * 78, 190), fill=H(c)); text(d, (76 + i * 78, 206), '#' + c.upper(), 13, '7a7672')
    d.ellipse((90, 270, 330, 510), outline=H('3d5a4c'), width=16); d.arc((130, 310, 290, 470), 200, 520, fill=H('c9a45c'), width=14); text(d, (210, 560), 'moss & salt', 40, '3d5a4c', it=True)
    [(d.rounded_rectangle((520 + (i % 2) * 220, 110 + (i // 2) * 190, 720 + (i % 2) * 220, 280 + (i // 2) * 190), 10, fill=H(c)), text(d, (620 + (i % 2) * 220, 195 + (i // 2) * 190), t, 34, f, it=True)) for i, (c, f, t) in enumerate((('3d5a4c', 'e8ded0', 'moss'), ('e8ded0', '3d5a4c', '& salt'), ('6b7a8c', 'fbfaf7', 'since 24'), ('c9a45c', '3d2c20', 'M&S')))]
    lines(d, 520, 940, 520, 5, 26, 'a8a29a', 5, 4); d.arc((500, 95, 740, 300), 0, 350, fill=H('d0463a'), width=7); text(d, (820, 640), '甲方：要不还是第一版？', 30, 'd0463a', True); save(im, 'zy_plan')
    im, d = new(700, 990, 'f7f5f0'); text(d, (50, 70), '传播节奏', 48, '2c2c34', True, a='lm')
    for i, (t, a, b, c) in enumerate((('预热', 0, .3, 'c9a45c'), ('发布', .25, .5, 'b5684f'), ('联名', .45, .8, '3d5a4c'), ('快闪', .6, .95, '6b7a8c'))): text(d, (50, 170 + i * 80), t, 28, a='lm'); d.rounded_rectangle((150 + a * 500, 150 + i * 80, 150 + b * 500, 190 + i * 80), 18, fill=H(c))
    lines(d, 50, 650, 520, 14, 30, '9a948c', 5, 6); text(d, (560, 920), 'ZY.S', 34, '6b7a8c', it=True); save(im, 'zy_brief')
    # 杂志、展览海报、书页
    im = grad(480, 640, [(0, 'd9c3b8'), (1, 'a98a90')]); d = ImageDraw.Draw(im); d.ellipse((120, 210, 360, 450), fill=H('f3e7da')); d.rectangle((210, 330, 270, 640), fill=H('5a4a5c')); d.pieslice((130, 220, 350, 440), 200, 340, fill=H('5a4a5c')); text(d, (240, 80), 'FORM', 110, 'fbf6ee', True); text(d, (240, 590), '静物与房间', 34, 'fbf6ee', True); save(im, 'zy_mag')
    im, d = new(560, 800, '20253a'); [d.ellipse((280 - r, 400 - r, 280 + r, 400 + r), outline=H(c), width=16) for r, c in ((60, 'e8c98a'), (110, 'c98a7a'), (165, '9a8ac0'), (220, '5f7fb5'))]; text(d, (280, 90), '光的房间', 76, 'f3ead8', True); text(d, (280, 720), 'LIGHT ROOMS　2026.10 — 12', 26, 'c9b9a0'); save(im, 'zy_show')
    im, d = new(420, 420, 'c9c4be'); [d.rectangle((x, y, x + s, y + s2), fill=H(c)) for x, y, s, s2, c in ((40, 60, 340, 170, 'e8e4de'), (40, 250, 160, 120, '8f8a92'), (220, 250, 160, 120, 'b9a9b8'))]; cat_ico(d, 210, 150, 64, '8f99a8', 'e0a040'); save(im, 'zy_photo')
def crayon(d, pts, c, w=9, r=None):
    '蜡笔线：几道抖动的细线叠在一起'
    q = r or R
    for k in range(4): d.line([(x + q.uniform(-2.2, 2.2), y + q.uniform(-2.2, 2.2)) for x, y in pts], fill=mixc(c, 'ffffff', q.random() * .3), width=max(2, w // 2), joint='curve')
def wennian():
    circ = lambda x, y, r, r2=None: [(x + r * math.cos(t), y + (r2 or r) * math.sin(t)) for t in (i * .25 for i in range(27))]
    def scrib(d, x0, y0, x1, y1, c, n=26): crayon(d, [(x0 + (x1 - x0) * i / n, y0 if i % 2 else y1) for i in range(n + 1)], c, 8)
    # 小朋友画的画
    im, d = new(420, 320, 'fffdf6'); scrib(d, 10, 255, 410, 310, '7fb35a', 40); crayon(d, circ(350, 60, 34), 'f2b63c', 12); scrib(d, 330, 45, 370, 78, 'f2b63c', 10); crayon(d, [(120, 250), (120, 150), (220, 150), (220, 250)], 'd9584a', 10); crayon(d, [(105, 150), (170, 85), (235, 150)], '8c5a3a', 11); crayon(d, [(155, 250), (155, 200), (185, 200), (185, 250)], '5f8fc4', 8)
    for x, h, c in ((275, 60, 'f79ab0'), (320, 38, '5f8fc4')): crayon(d, circ(x, 240 - h, 15), '4a3a36', 6); crayon(d, [(x, 255 - h), (x, 285 - h * .4)], c, 12); crayon(d, [(x - 16, 262 - h * .8), (x + 16, 262 - h * .8)], c, 6)
    save(im, 'wn_kid_a')
    im, d = new(320, 400, 'fff6ea'); crayon(d, circ(160, 160, 74), '4a3a36', 9); crayon(d, circ(160, 155, 88)[10:24], '2b2428', 26); [crayon(d, circ(x, 160, 7), '3a2a26', 8) for x in (134, 186)]; crayon(d, [(135, 192), (160, 206), (185, 192)], 'd9584a', 7); crayon(d, [(100, 330), (120, 245), (200, 245), (220, 330)], 'b79ae0', 13); scrib(d, 118, 250, 202, 325, 'd8c4f0', 14); text(d, (160, 366), '温念老师', 38, 'd9584a', True); save(im, 'wn_kid_b')
    im, d = new(420, 320, 'f3fbff'); [crayon(d, [(210 + r * math.cos(t), 290 - r * math.sin(t)) for t in (i * math.pi / 20 for i in range(21))], c, 15) for r, c in ((230, 'e2574a'), (208, 'f2a03c'), (186, 'f5d64a'), (164, '6fb36a'), (142, '5f8fc4'), (120, '9a7ad0'))]; [crayon(d, circ(x, 262, 34, 22), 'a8c4d8', 12) for x in (60, 360)]; save(im, 'wn_kid_c')
    im, d = new(320, 320, 'fffaf0'); crayon(d, circ(160, 170, 84), 'b98a5c', 12); [crayon(d, circ(160 + g * 66, 96, 26), 'b98a5c', 11) for g in (-1, 1)]; scrib(d, 100, 130, 220, 225, 'd9b48a', 22); [crayon(d, circ(160 + g * 30, 155, 6), '3a2a26', 9) for g in (-1, 1)]; crayon(d, circ(160, 182, 11, 8), '3a2a26', 9); crayon(d, [(140, 206), (160, 215), (180, 206)], '3a2a26', 6); save(im, 'wn_kid_d')
    # 烤饼干的卡片、贴纸表、照片、绘本、琴谱、月历
    im, d = new(420, 560, 'fff4dc'); d.rounded_rectangle((12, 12, 407, 547), 22, outline=H('e8a06a'), width=6); text(d, (210, 60), '小熊饼干', 52, 'a5603a', True)
    for i, t in enumerate(('黄油 100g　软化', '糖粉 40g', '低筋面粉 160g', '蛋黄 1 个', '170℃　12 分钟')): d.ellipse((44, 122 + i * 54, 60, 138 + i * 54), fill=H('e8a06a')); text(d, (76, 130 + i * 54), t, 30, '6b4a3a', a='lm')
    text(d, (210, 440), '※ 耳朵容易焦！\n用锡纸盖住耳朵', 28, 'd9584a', True); [d.ellipse((x, 490, x + 34, 524), fill=H('d9a060')) for x in (150, 236)]; save(im, 'wn_recipe')
    im, d = new(520, 400, 'eaf5e6'); text(d, (260, 40), '小班　本周小红花', 34, '4a7a5a', True); cs = ('朵朵', '安安', '乐乐', '小满', '豆豆')
    for j, n in enumerate(cs): text(d, (66, 104 + j * 58), n, 28, '4a4a44'); [star(d, 146 + i * 72, 104 + j * 58, 24, ('f2594a', 'f2b63c', 'f79ab0')[(i + j) % 3]) for i in range((3, 5, 2, 4, 5)[j])]
    save(im, 'wn_stars')
    for k, n in (('kids', 'wn_ph_a'), ('sunset', 'wn_ph_b')): b = Image.new('RGB', (340, 330), (252, 250, 244)); b.paste(scene(k), (20, 20)); save(b, n)
    im = grad(600, 420, [(0, 'bfe3f0'), (.62, 'eaf6e0'), (.63, 'a9d08a'), (1, '8fc070')]); d = ImageDraw.Draw(im); d.ellipse((60, 60, 150, 150), fill=H('ffe08a')); d.ellipse((200, 190, 340, 340), fill=H('c99a68')); [d.ellipse((200 + g * 84, 160, 256 + g * 84, 216), fill=H('c99a68')) for g in (0, 1)]; d.ellipse((238, 250, 302, 305), fill=H('ecd0a4')); [d.ellipse((x, 236, x + 12, 250), fill=H('3a2a26')) for x in (236, 292)]; d.ellipse((262, 260, 278, 272), fill=H('3a2a26')); d.rounded_rectangle((400, 220, 520, 340), 12, fill=H('f0e2c8')); d.polygon([(385, 225), (460, 150), (535, 225)], fill=H('d9785a')); d.rectangle((300, 0, 303, 420), fill=H('9ab8b0')); text(d, (450, 385), '小熊去谁家呀？', 28, '4a5a3a', True); save(im, 'wn_book')
    im, d = new(500, 680, 'fdfbf4'); text(d, (250, 50), '小星星', 40, '3a3430', True)
    for s_ in range(6):
        y = 120 + s_ * 92; [d.line((40, y + i * 10, 460, y + i * 10), fill=(120, 116, 110), width=2) for i in range(5)]; q = random.Random(s_)
        for i in range(10): x = 78 + i * 38; yy = y + q.choice((0, 5, 10, 15, 20, 25, 30, 35)); d.ellipse((x - 7, yy - 5, x + 7, yy + 5), fill=(40, 38, 36)); d.line((x + 6, yy, x + 6, yy - 32), fill=(40, 38, 36), width=3)
    save(im, 'wn_score')
def damask(c, c2, n, w=360, h=480):
    '大马士革花纹墙纸'
    im, d = new(w, h, c)
    def motif(x, y, s):
        for k in range(8): a = k * math.pi / 4; r = s * (.62 if k % 2 else .95); d.ellipse((x + r * math.cos(a) * .6 - s * .20, y + r * math.sin(a) - s * .26, x + r * math.cos(a) * .6 + s * .20, y + r * math.sin(a) + s * .26), fill=H(c2))
        d.ellipse((x - s * .34, y - s * .5, x + s * .34, y + s * .5), fill=H(c)); d.polygon([(x, y - s * .42), (x + s * .22, y), (x, y + s * .42), (x - s * .22, y)], fill=H(c2)); d.polygon([(x, y - s * 1.75), (x + s * .20, y - s * 1.3), (x, y - s * 1.1), (x - s * .20, y - s * 1.3)], fill=H(c2))
        for g in (-1, 1): d.arc((x + g * s * .75 - s * .4, y - s * 1.35, x + g * s * .75 + s * .4, y - s * .55), 90 if g > 0 else 0, 300 if g > 0 else 250, fill=H(c2), width=max(2, int(s * .11)))
    for r_ in range(4):
        for q in range(3): motif((q + .5 + (r_ % 2) * .5) * w / 3 - (w / 6 if r_ % 2 else 0) * 0, (r_ + .5) * h / 4, 34)
    save(im, n)
def oil(im, seed=3, k=5):
    '一点油画笔触'
    a = im.convert('RGB'); r = random.Random(seed); d = ImageDraw.Draw(a); px = im.convert('RGB').load(); W, H_ = a.size
    for _ in range(int(W * H_ / 55)): x, y = r.randrange(W), r.randrange(H_); c = px[x, y]; j = r.randint(-9, 9); t = r.uniform(-.7, .7); l = r.uniform(k, k * 2.4); d.line((x - l * math.cos(t), y - l * math.sin(t), x + l * math.cos(t), y + l * math.sin(t)), fill=tuple(max(0, min(255, v + j)) for v in c), width=r.randint(2, k))
    return a.filter(ImageFilter.GaussianBlur(.6))
def ram():
    damask('6f3343', '7c3d4d', 'rm_damask'); damask('5a2a3a', '663243', 'rm_damask2')
    # 双胞胎姐妹的画像
    im = grad(560, 640, [(0, '4a4256'), (.6, '6d5a62'), (1, '3c3038')]); d = ImageDraw.Draw(im); d.ellipse((60, 30, 500, 520), fill=H('75636c')); im = im.filter(ImageFilter.GaussianBlur(30)); d = ImageDraw.Draw(im)
    for x, hair, eye, g in ((190, 'f28fb0', 'd83a6a', 1), (372, '86bdf0', '3a78d0', -1)):
        d.polygon([(x - 92, 640), (x - 70, 430), (x + 70, 430), (x + 92, 640)], fill=H('2b2830')); d.ellipse((x - 104, 418, x - 40, 520), fill=H('f4f0ee')); d.ellipse((x + 40, 418, x + 104, 520), fill=H('f4f0ee')); d.polygon([(x - 48, 470), (x + 48, 470), (x + 62, 640), (x - 62, 640)], fill=H('f7f3f0')); d.rectangle((x - 20, 372, x + 20, 424), fill=H('f6d9c8'))
        d.rounded_rectangle((x - 92, 190, x + 92, 400), 70, fill=H(hair)); d.ellipse((x - 72, 222, x + 72, 396), fill=H('fbe3d4')); d.pieslice((x - 90, 180, x + 90, 372), 180, 360, fill=H(hair)); d.polygon([(x - g * 88, 262), (x + g * 6, 262), (x - g * 22, 340), (x - g * 84, 350)], fill=H(hair)); ex = x + g * 32; d.ellipse((ex - 13, 292, ex + 13, 326), fill=H(eye)); d.ellipse((ex - 6, 297, ex + 1, 306), fill=(255, 255, 255)); d.arc((x + g * 10 - 14, 346, x + g * 10 + 14, 364), 20, 160, fill=H('b0605a'), width=3)
        for q in range(-3, 4): d.ellipse((x + q * 24 - 11, 176 + abs(q) * 9 - 11, x + q * 24 + 11, 176 + abs(q) * 9 + 11), fill=H('fbf8f6'))
        d.polygon([(x - 24, 424), (x, 434), (x - 24, 446)], fill=H('1f1c24')); d.polygon([(x + 24, 424), (x, 434), (x + 24, 446)], fill=H('1f1c24'))
    save(oil(im, 4, 4), 'rm_sisters')
    im = grad(600, 420, [(0, '8fb0cf'), (.45, 'e6d8c4'), (.55, '8aa07a'), (1, '4f6a48')]); d = ImageDraw.Draw(im); ridge(d, 600, 420, 210, 26, '6f8a8a', 3); d.rectangle((210, 120, 390, 230), fill=H('d8c8b0')); d.polygon([(200, 122), (300, 70), (400, 122)], fill=H('5a6a80')); [d.rectangle((226 + i * 32, 150, 240 + i * 32, 178), fill=H('4a4a58')) for i in range(5)]; [d.polygon([(x - 20, 124), (x, 40), (x + 20, 124)], fill=H('4f6078')) for x in (212, 388)]; ridge(d, 600, 420, 262, 30, '5d7a50', 8, 2); d.polygon([(280, 420), (296, 240), (306, 240), (350, 420)], fill=H('dccbaa')); save(oil(im, 6, 5), 'rm_mansion')
    im, d = new(440, 560, 'e9dcc4'); d.ellipse((90, 330, 350, 520), fill=H('8c6a50')); [(d.ellipse((x - 46, y - 40, x + 46, y + 40), fill=H(c)), d.ellipse((x - 24, y - 22, x + 24, y + 22), fill=H(c2))) for x, y, c, c2 in ((150, 200, 'e8a0ac', 'c9697c'), (260, 160, 'f3e4de', 'd9b0a8'), (320, 250, 'a8c0e0', '7a98c8'), (200, 290, 'c9697c', '963f56'), (120, 300, 'f0c89a', 'd0986a'))]; save(oil(im, 9, 5), 'rm_flowers')
    im = Image.new('RGB', (512, 512), H('5a2030')); d = ImageDraw.Draw(im)
    for a, b, c in ((14, 498, 'c49a5a'), (24, 488, '5a2030'), (52, 460, '2f3550'), (62, 450, 'c49a5a'), (70, 442, '6d2838')): d.rectangle((a, a, b, b), fill=H(c))
    for q in range(18): a = q * math.pi / 9; [d.ellipse((256 + r * math.cos(a) - z, 256 + r * math.sin(a) - z, 256 + r * math.cos(a) + z, 256 + r * math.sin(a) + z), fill=H(c)) for r, z, c in ((130, 15, 'c49a5a'), (130, 8, '2f3550'), (84, 11, 'd9b98a'), (164, 6, 'd9b98a'))]
    d.ellipse((216, 216, 296, 296), fill=H('c49a5a')); d.ellipse((230, 230, 282, 282), fill=H('2f3550')); star(d, 256, 256, 24, 'e6cf9a', .4, 8)
    for q in range(21): z = 38; [d.ellipse((x - 5, y - 5, x + 5, y + 5), fill=H('d9b98a')) for x, y in ((z + q * 21.8, z), (z + q * 21.8, 512 - z), (z, z + q * 21.8), (512 - z, z + q * 21.8))]
    save(im, 'rm_rug')
def rem():
    # 蓝白手绘瓷砖
    im, d = new(640, 480, 'f4f3ec'); B = ('3f64a8', '6a8cc6')
    for r_ in range(6):
        for c in range(8):
            x, y = c * 80, r_ * 80; d.rectangle((x, y, x + 79, y + 79), fill=mixc('f6f4ec', 'e6ebf0', R.random()), outline=H('d6d2c4')); cx, cy = x + 40, y + 40; k = (r_ * 3 + c * 5) % 4
            for gx in (0, 1):
                for gy in (0, 1): px, py = x + gx * 79, y + gy * 79; d.ellipse((px - 11, py - 11, px + 11, py + 11), fill=H(B[1])); d.ellipse((px - 5, py - 5, px + 5, py + 5), fill=H('f4f3ec'))
            if k == 0: [d.ellipse((cx + 13 * math.cos(a) - 7, cy + 13 * math.sin(a) - 7, cx + 13 * math.cos(a) + 7, cy + 13 * math.sin(a) + 7), fill=H(B[i % 2])) for i, a in enumerate(q * math.pi / 3 for q in range(6))]; d.ellipse((cx - 6, cy - 6, cx + 6, cy + 6), fill=H('e9c56a'))
            elif k == 1: d.polygon([(cx - 22, cy + 14), (cx + 22, cy + 14), (cx + 14, cy + 24), (cx - 14, cy + 24)], fill=H(B[0])); d.line((cx, cy + 14, cx, cy - 24), fill=H(B[0]), width=3); d.polygon([(cx + 3, cy - 22), (cx + 3, cy + 8), (cx + 22, cy + 8)], fill=H(B[1])); d.polygon([(cx - 3, cy - 16), (cx - 3, cy + 8), (cx - 17, cy + 8)], fill=H(B[1]))
            elif k == 2: d.line((cx, cy + 24, cx, cy - 6), fill=H(B[0]), width=3); [d.ellipse((cx + g * 12 - 9, cy + 6 - 5, cx + g * 12 + 9, cy + 6 + 5), fill=H(B[1])) for g in (-1, 1)]; d.pieslice((cx - 13, cy - 26, cx + 13, cy + 2), 0, 360, fill=H(B[0])); d.polygon([(cx - 13, cy - 14), (cx - 13, cy - 27), (cx - 5, cy - 18), (cx, cy - 28), (cx + 5, cy - 18), (cx + 13, cy - 27), (cx + 13, cy - 14)], fill=H(B[0]))
            else: star(d, cx, cy, 22, B[0], .42, 8); d.ellipse((cx - 8, cy - 8, cx + 8, cy + 8), fill=H(B[1]))
    save(im, 'rk_tile')
    im, d = new(420, 540, 'f6ecd6'); text(d, (210, 52), '本日菜单', 44, '3f5a94', True); lines(d, 60, 360, 92, 1, 1, 'b9a47a', 4)
    for i, (a, b) in enumerate((('早餐', '蛋奶吐司　热牛奶'), ('午餐', '蒸土豆（姐姐指定）'), ('下午茶', '司康　草莓果酱'), ('晚餐', '奶油炖菜　黑面包'), ('夜宵', '给他留一份'))): text(d, (50, 136 + i * 72), a, 28, 'b0605a', True, 'lm'); text(d, (150, 136 + i * 72), b, 25, '4a4038', a='lm')
    heart(d, 338, 424, 13, 'd9738a'); text(d, (210, 506), '——  蕾姆', 26, '3f5a94', hand=True); save(im, 'rk_menu')
    im = grad(420, 320, [(0, 'a8c8e6'), (.6, 'f3e6d0'), (.62, '9cbf7c'), (1, '7fa862')]); d = ImageDraw.Draw(im)
    for x, hair in ((165, 'f28fb0'), (255, '86bdf0')): d.polygon([(x - 34, 290), (x - 16, 196), (x + 16, 196), (x + 34, 290)], fill=H('2b2830')); d.polygon([(x - 18, 290), (x - 11, 206), (x + 11, 206), (x + 18, 290)], fill=H('fbf8f4')); face(d, x, 165, 25, hair, False); [d.ellipse((x + q * 9 - 5, 134 + abs(q) * 3 - 5, x + q * 9 + 5, 134 + abs(q) * 3 + 5), fill=(255, 255, 255)) for q in range(-2, 3)]
    save(oil(im, 5, 3), 'rk_twins')
if __name__ == '__main__':
    for r in sys.argv[1:] or ('xiaoman', 'xianing', 'zhiyi', 'wennian', 'ram', 'rem'): globals()[r]()
