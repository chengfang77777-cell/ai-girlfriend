"""画苏晚房间里要贴的图：旅行海报、照片、剪报、论文、便利贴。全部现画，不用外部素材。"""
import math, random, sys, os
from PIL import Image, ImageDraw, ImageFont, ImageFilter
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'art'); R = random.Random(3)
F = lambda s, b=False: ImageFont.truetype('C:/Windows/Fonts/' + ('msyhbd.ttc' if b else 'msyh.ttc'), s)
S = lambda s: ImageFont.truetype('C:/Windows/Fonts/simsun.ttc', s)
def grad(w, h, stops):
    im = Image.new('RGB', (1, h))
    for y in range(h):
        t = y / (h - 1)
        for (a, ca), (b, cb) in zip(stops, stops[1:]):
            if a <= t <= b: k = (t - a) / (b - a); im.putpixel((0, y), tuple(int(p + (q - p) * k) for p, q in zip(ca, cb))); break
    return im.resize((w, h))
H = lambda h: tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))
def ridge(d, w, h, base, amp, color, seed, f=1.):
    r = random.Random(seed); ph = [r.uniform(0, 6.28) for _ in range(5)]
    d.polygon([(0, h)] + [(x, base + amp * sum(math.sin(x / w * f * (2.2 ** i) * 4 + ph[i]) / (1.7 ** i) for i in range(5)) / 2) for x in range(0, w + 4, 4)] + [(w, h)], fill=H(color))
def poster(name, w, h, sky, layers, title, sub, sun=None, ink='fff6e6'):
    im = grad(w, h, [(a, H(c)) for a, c in sky]); d = ImageDraw.Draw(im)
    if sun: x, y, r, c = sun; d.ellipse((x - r, y - r, x + r, y + r), fill=H(c))
    for i, (b, a, c, f) in enumerate(layers): ridge(d, w, h, b * h, a * h, c, i * 7 + len(name), f)
    d.rectangle((14, 14, w - 15, h - 15), outline=H(ink), width=3)
    d.text((w / 2, h * .11), title, font=F(int(w * .115), True), fill=H(ink), anchor='mm'); d.text((w / 2, h * .185), sub, font=F(int(w * .04)), fill=H(ink), anchor='mm')
    im.save(f'{OUT}/{name}.png')
poster('poster_a', 512, 720, [(0, '2f5d7c'), (.55, 'f0b58a'), (1, 'f7dcb5')], [(.60, .06, '7d8fa0', .8), (.70, .07, '4f6f7a', 1.2), (.82, .04, '2f4d55', 2)], '一路向海', 'SLOW TRAIN TO THE SEA', (360, 330, 52, 'fff0cf'))
poster('poster_b', 512, 720, [(0, 'f4d9b8'), (.6, 'e79a77'), (1, 'b5563f')], [(.62, .09, 'c26e55', .9), (.74, .06, '94493c', 1.3), (.86, .04, '5e3230', 2)], '山那边', 'WEEKEND WALKS', (150, 300, 60, 'fff3dc'), '5a2f2b')
def photo(name, kind):
    w, h = 300, 340; im = Image.new('RGB', (w, h), (250, 247, 240)); p = (264, 250)
    if kind == 'cat':
        a = grad(*p, [(0, H('b9d3a0')), (1, H('7fa36b'))]); d = ImageDraw.Draw(a)
        d.ellipse((60, 110, 215, 245), fill=H('e09a4e')); d.ellipse((92, 62, 180, 145), fill=H('e8a65b')); d.polygon([(97, 88), (104, 42), (134, 70)], fill=H('d98e42')); d.polygon([(176, 88), (168, 42), (140, 70)], fill=H('d98e42'))
        for x in (118, 154): d.arc((x - 9, 92, x + 9, 108), 0, 180, fill=(60, 40, 30), width=3)
        d.ellipse((112, 108, 160, 140), fill=H('fbeedb')); d.polygon([(131, 112), (141, 112), (136, 119)], fill=H('d9776f'))
    elif kind == 'sea': a = grad(*p, [(0, H('9fc9e6')), (.5, H('e9f1ee')), (.52, H('4f93a8')), (1, H('8fc4c0'))]); d = ImageDraw.Draw(a); d.polygon([(0, 250), (0, 205), (130, 222), (264, 200), (264, 250)], fill=H('ecd9b0'))
    elif kind == 'night': a = grad(*p, [(0, H('1f2a4d')), (1, H('6a4f6d'))]); d = ImageDraw.Draw(a); [d.rectangle((x, 250 - q, x + 26, 250), fill=H('27253f')) for x, q in zip(range(0, 264, 28), (90, 130, 70, 150, 110, 85, 140, 100, 120, 80))]; [d.rectangle((x, y, x + 4, y + 5), fill=H('ffd98a')) for x, y in ((R.randrange(6, 255), R.randrange(130, 245)) for _ in range(70))]
    elif kind == 'food': a = Image.new('RGB', p, H('c79a6c')); d = ImageDraw.Draw(a); d.ellipse((30, 22, 234, 226), fill=H('f4efe6')); d.ellipse((58, 50, 206, 198), fill=H('b8452f')); [d.ellipse((x, y, x + 26, y + 20), fill=H(c)) for x, y, c in ((90, 80, 'e0a050'), (130, 110, 'e4b060'), (100, 140, 'd89048'), (150, 80, 'dca050'), (145, 150, '6f9a4d'), (80, 112, '7fab58'))]
    else:
        a = grad(*p, [(0, H('cfe3ee')), (.6, H('f3e4d6')), (1, H('a9c08a'))]); d = ImageDraw.Draw(a)
        for x, c, s in ((70, 'd9d4d0', '3b3a42'), (128, '6b4b3e', 'c9695c'), (188, '2f2b33', '6d8fa8')): d.rounded_rectangle((x - 30, 150, x + 30, 260), 18, fill=H(s)); d.ellipse((x - 26, 88, x + 26, 150), fill=H(c)); d.ellipse((x - 19, 100, x + 19, 148), fill=H('f5d9c4')); d.pieslice((x - 24, 86, x + 24, 134), 180, 360, fill=H(c))
    im.paste(a.filter(ImageFilter.GaussianBlur(.8)), (18, 18)); im.save(f'{OUT}/photo_{name}.png')
for n, k in (('cat', 'cat'), ('sea', 'sea'), ('night', 'night'), ('food', 'food'), ('friends', 'friends')): photo(n, k)
def clip(name, w, h, head):
    im = Image.new('RGB', (w, h), H('ece4d2')); d = ImageDraw.Draw(im); d.text((14, 10), head, font=F(26, True), fill=(50, 45, 42)); d.line((14, 48, w - 14, 48), fill=(90, 80, 70), width=2)
    cw = (w - 42) // 2
    for c in range(2):
        for y in range(60, h - 14, 9):
            if c == 1 and y < 150: continue
            d.line((14 + c * (cw + 14), y, 14 + c * (cw + 14) + cw * R.uniform(.82, 1), y), fill=(120, 112, 104), width=3)
    a = grad(cw, 84, [(0, (170, 165, 160)), (1, (95, 92, 90))]); im.paste(a, (28 + cw, 60)); im.save(f'{OUT}/{name}.png')
clip('clip_a', 380, 300, '校园里的第十三只猫'); clip('clip_b', 340, 380, '夜归人和一碗面')
def paper(name, title, n=34, red=True):
    im = Image.new('RGB', (840, 1188), (252, 251, 247)); d = ImageDraw.Draw(im); d.text((420, 110), title, font=F(40, True), fill=(40, 40, 46), anchor='mm'); d.text((420, 170), '新闻传播学院　苏晚', font=S(26), fill=(90, 90, 96), anchor='mm')
    for i in range(n):
        y = 235 + i * 27; e = 740 if (i + 1) % 7 else R.randrange(300, 640); x = 96 + (44 if i % 7 == 0 else 0)
        while x < e - 10: k = R.randrange(20, 70); d.line((x, y, min(x + k, e), y), fill=(95, 95, 102), width=9); x += k + 7
    if red: d.line((200, 372, 470, 376), fill=(208, 70, 60), width=5); d.arc((560, 560, 720, 610), 10, 380, fill=(208, 70, 60), width=5); d.text((760, 480), '再想想', font=F(30), fill=(208, 70, 60), anchor='mm')
    im.save(f'{OUT}/{name}.png')
paper('paper_a', '短视频时代地方新闻的叙事转向')
for n, c, t in (('note_a', 'ffe27a', '周四\n交初稿!'), ('note_b', 'f6b7a8', '买猫粮\n给橘橘'), ('note_c', 'b9dcc0', '14:00\n采访')):
    im = Image.new('RGB', (200, 200), H(c)); ImageDraw.Draw(im).multiline_text((100, 100), t, font=F(40, True), fill=(70, 56, 48), anchor='mm', align='center', spacing=8); im.save(f'{OUT}/{n}.png')
# 日历
im = Image.new('RGB', (420, 520), (250, 246, 238)); d = ImageDraw.Draw(im); im.paste(Image.open(f'{OUT}/photo_sea.png').crop((18, 18, 282, 268)).resize((420, 240)), (0, 0)); 
for i in range(31): d.text((44 + (i + 2) % 7 * 56, 300 + (i + 2) // 7 * 42), str(i + 1), font=F(22), fill=(200, 80, 66) if (i + 2) % 7 in (0, 6) else (80, 72, 66), anchor='mm')
im.save(f'{OUT}/calendar.png'); print(sorted(os.listdir(OUT)))
