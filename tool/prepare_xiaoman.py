"""把 VRoid 里导出的林小满（官方样例 AvatarSample_A 换成自带空白款卫衣、百褶裙、运动鞋、短袜）上色，做成应用里用的模型。

    python tool/prepare_xiaoman.py <VRoid 导出的 xiaoman.vrm> assets/models/genki.vrm [头像.png]

样例 A 的条款允许修改和免费再分发，不能把模型文件收费卖，也不能标成 CC0：
https://vroid.pixiv.help/hc/en-us/articles/4402394424089
图案都是这里画的；衣褶的明暗来自 VRoid 自带的空白款。要改衣服就改这里重跑，不要直接改成品。
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).parent))
from vroid_dress import Model, canvas, chart, cuff, dye, enrich, fabric, finish, folds, repaint, sheen, weave  # noqa: E402

CREAM, CORAL, NAVY = (255, 248, 238), (242, 112, 94), (54, 68, 114)
WHITE, YELLOW = (255, 255, 255), (255, 200, 92)
FONT = "C:/Windows/Fonts/ariblk.ttf"

# 袖山在展开图里的曲线（左袖，右袖镜像）
CAP = ((.008, .176), (.024, .176), (.036, .169), (.05, .155), (.063, .141), (.078, .126), (.093, .113), (.105, .103),
       (.119, .094), (.136, .092), (.153, .093), (.173, .098), (.187, .106), (.204, .118), (.219, .132), (.236, .148),
       (.251, .161), (.262, .171), (.275, .176), (.295, .176))


def shuttle(n: int) -> Image.Image:
    """羽毛球，球头朝左下"""
    image = Image.new("RGBA", (n, n))
    d, w, ink = ImageDraw.Draw(image), int(n * .022), NAVY + (255,)
    at = lambda x, y: (n / 2 + x * n, n / 2 + y * n)  # noqa: E731
    skirt = [(-.13, .10), (-.30, -.36), (-.17, -.42), (-.09, -.35), (0, -.44),
             (.09, -.35), (.17, -.42), (.30, -.36), (.13, .10)]
    d.polygon([at(*p) for p in skirt], fill=WHITE + (255,), outline=ink, width=w)
    for x in (-.17, -.06, .06, .17):
        d.line([at(x * .55, .09), at(x * 1.25, -.35)], fill=ink, width=int(w * .7))
    for x, y in ((.215, -.13), (.17, -.02)):
        d.line([at(-x, y), at(x, y)], fill=CORAL + (255,), width=int(w * 1.5))
    d.pieslice([*at(-.15, -.04), *at(.15, .30)], 0, 180, fill=YELLOW + (255,), outline=ink, width=w)
    d.rounded_rectangle([*at(-.155, .07), *at(.155, .15)], int(n * .02), fill=CORAL + (255,), outline=ink, width=w)
    return image.rotate(-38, Image.BICUBIC)


def hoodie(blank: Image.Image) -> Image.Image:
    n = 2048
    image, d = canvas((n, n), CREAM)
    f = lambda *a: [v * n for v in a]  # noqa: E731
    # 袖子。红白不能正好在肩缝上换色：抬手时缝会扯成锯齿，所以沿袖山往袖子里收一圈
    inset = .026
    for g in (0, 1):
        at = lambda x, y: ((1 - x if g else x) * n, y * n)  # noqa: E731,B023
        d.polygon([at(x, y) for x, y in ((0, .176), *CAP, (.305, .176), (.305, .50), (0, .50))], fill=CORAL)
        d.line([at(x, y) for x, y in ((-.05, .176), *CAP, (.35, .176))], fill=CREAM, width=int(inset * 2 * n), joint="curve")
        for y0, y1, color in ((.322, .345, CREAM), (.355, .365, CREAM), (.405, .50, CREAM), (.425, .437, NAVY)):
            d.polygon([at(0, y0), at(.305, y0), at(.305, y1), at(0, y1)], fill=color)
        d.polygon([at(x, y) for x, y in ((.232, 0), (.232, .134), (.255, .152), (.275, .165), (.295, .171),
                                         (.32, .18), (.32, .425), (.5, .425), (.5, 0))], fill=CORAL)  # 帽子
        d.polygon([at(.3425, .4265), at(.3575, .4265), at(.3575, .636), at(.3425, .636)], fill=NAVY)  # 帽绳
    d.rectangle(f(.10, .905, .90, 1), fill=CORAL)  # 下摆
    d.rectangle(f(.10, .905, .90, .914), fill=NAVY)

    # 胸前。布上一格竖着比横着长三成，图案先压扁，穿上才不变形
    print_ = Image.new("RGBA", (int(n * .26), int(n * .26)))
    ball, e = shuttle(int(n * .138)), ImageDraw.Draw(print_)
    print_.paste(ball, (int(n * .068), int(n * .022)), ball)
    for color, (x, y, length) in zip((CORAL, YELLOW, NAVY), ((.052, .066, .026), (.040, .086, .034), (.056, .106, .022))):
        e.line([(x * n, y * n), ((x + length) * n, y * n)], fill=color + (255,), width=int(n * .0075))
    font = ImageFont.truetype(FONT, int(n * .034))
    e.text((n * .13 - e.textlength("SMASH!", font=font) / 2, n * .172), "SMASH!", font=font, fill=NAVY + (255,))
    print_ = print_.resize((print_.width, int(print_.height * .76)), Image.LANCZOS)
    image.paste(print_, (int(n * .496 - print_.width / 2), int(n * .575)), print_)

    # 背后的号码：后背在展开图里分在左右两头
    font = ImageFont.truetype(FONT, int(n * .085))
    back = Image.new("RGBA", (int(n * .2), int(n * .15)))
    e = ImageDraw.Draw(back)
    e.text((back.width / 2 - e.textlength("21", font=font) / 2, 0), "21", font=font,
           fill=NAVY + (255,), stroke_width=5, stroke_fill=CORAL + (255,))
    left, right = back.crop((0, 0, back.width // 2, back.height)), back.crop((back.width // 2, 0, *back.size))
    image.paste(left, (int(n * .8935 - left.width), int(n * .62)), left)
    image.paste(right, (int(n * .1065), int(n * .62)), right)
    return dye(image, blank, 1.7)


def skirt(blank: Image.Image) -> Image.Image:
    """藏青底、奶白和珊瑚细格"""
    w, h = 1024, 1024
    x, y = np.meshgrid(np.arange(w) / w, np.arange(h) / h)
    a = np.zeros((h, w, 3))
    a[:] = NAVY
    for t in ((x * 11.5) % 1, (y * 7.5) % 1):
        for center, half, color, k in ((.25, .115, (90, 112, 168), .55), (.25, .026, CREAM, .85), (.72, .022, CORAL, .9)):
            m = (np.abs((t - center + .5) % 1 - .5) < half)[..., None] * k
            a = a * (1 - m) + np.array(color) * m
    image = Image.fromarray(a.astype("uint8"))
    ImageDraw.Draw(image).line([(0, .972 * h), (w, .972 * h)], fill=CREAM, width=7)
    return dye(image, blank, 1.9)


def shoes(blank: Image.Image) -> Image.Image:
    n = 1024
    image, d = canvas((n, n), WHITE)
    side = lambda g, pts: [((.5 + g * x) * n, y * n) for x, y in pts]  # noqa: E731
    d.ellipse([.31 * n, .365 * n, .69 * n, .505 * n], fill=CORAL)  # 鞋垫
    for g in (-1, 1):
        d.polygon(side(g, ((.44, .42), (.21, .30), (.20, .43), (.36, .60))), fill=CORAL)
        d.polygon(side(g, ((.335, .55), (.30, .52), (.13, .66), (.15, .71))), fill=NAVY)
    d.rectangle([0, 0, n, .09 * n], fill=CORAL)  # 鞋带
    return dye(image, blank, 1.5)


def socks(blank: Image.Image) -> Image.Image:
    """短袜的翻边加两道细线，别的地方还是白的"""
    alpha = blank.convert("RGBA")
    a = np.asarray(alpha).copy()
    ys = np.nonzero((a[..., 3] > 128) & (np.arange(a.shape[0])[:, None] > a.shape[0] * .9))[0]
    if len(ys):
        top, tall = ys.min(), ys.max() - ys.min()
        for at_, color in ((.30, CORAL), (.55, NAVY)):
            y0 = int(top + tall * at_)
            a[y0:y0 + max(2, int(tall * .13)), :, :3] = color
    return Image.fromarray(a)


def main() -> None:
    model = Model(Path(sys.argv[1]))
    cuff(model, "N00_005_01_Tops", .026, .034, .075, .040)
    repaint(model, {"N00_005_01_Tops": hoodie, "N00_001_03_Bottoms": skirt, "N00_004_01_Shoes": shoes, "Onepiece_00_CLOTH": socks})
    # 加绒卫衣：厚，褶子宽；裙子是斜纹料；鞋是皮面的
    enrich(model, "N00_005_01_Tops", weave(2048, "fleece"), folds(model, chart(model, "N00_005_01_Tops", 2048), 1.35),
           tint=.02, fold=.06, soft=.55, shade=(.83, .77, .80))
    enrich(model, "N00_001_03_Bottoms", weave(1024, "twill"), tint=.05, soft=.6, shade=(.74, .70, .80))
    fabric(model, "N00_004_01_Shoes", None, sheen((255, 252, 246), (-.35, .6, .2, .16, .35), (.5, .35, .12, .3, .12)), soft=.6)
    finish(model, "林小满（AvatarSample_A 改）", Path(sys.argv[2]), Path(sys.argv[3]) if len(sys.argv) > 3 else None)


if __name__ == "__main__":
    main()
