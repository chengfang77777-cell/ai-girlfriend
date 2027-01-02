"""把 VRoid 里导出的林小满（官方样例 AvatarSample_A 换成自带空白款卫衣、百褶裙、运动鞋、短袜，加一副自带的眼镜）上色，做成应用里用的模型。

    python tool/prepare_xiaoman.py <VRoid 导出的 xiaoman_glasses.vrm> assets/models/genki.vrm [头像.png]

样例 A 的条款允许修改和免费再分发，不能把模型文件收费卖，也不能标成 CC0：
https://vroid.pixiv.help/hc/en-us/articles/4402394424089
图案都是这里画的；衣褶的明暗来自 VRoid 自带的空白款。要改衣服就改这里重跑，不要直接改成品。
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, str(Path(__file__).parent))
from vroid_dress import Model, canvas, chart, cuff, dye, enrich, fabric, finish, folds, outline, parts, repaint, sheen, weave  # noqa: E402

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


GLASSES, FRAME = ("Accessory_GlassesHiFrame", "Accessory_GlassesHiLens"), (228, 74, 62)
PUSH, SIZE, REST = 40, 1.10, -.084  # 往上推多少度，放大多少，镜片下沿停在头顶前后哪个位置


def nails(skin: Image.Image) -> Image.Image:
    """粉色甲油。手指甲在皮肤贴图上自成一列（右手是镜像的），原来是灰蓝底加小花；脚趾甲是旁边橙色那列，不动"""
    image = np.asarray(skin.convert("RGBA")).astype(float)
    k = image.shape[0] / 2048
    y, x = (np.mgrid[0:image.shape[0], 0:image.shape[1]] + .5) / k
    u = np.minimum(x, 2048 - x)                       # 左右手合到一边算
    on = (u > 639) & (u < 704) & (y > 1612) & (y < 2045) & (image[..., 3] > 0)
    paint = np.ones(image.shape[:2] + (3,)) * (244, 132, 172)
    for middle in (1683, 1767, 1849, 1932, 2017):     # 五片指甲的正面：中间亮一点，靠一侧一道柔和的反光
        face = np.exp(-(((u - 671) / 24) ** 4 + ((y - middle) / 17) ** 4))[..., None]
        gloss = np.exp(-(((u - 672) / 15) ** 4 + ((y - middle + 6) / 3.2) ** 2))[..., None]
        paint += face * np.array((8., 16., 12.))
        paint += gloss * .75 * ((255, 232, 240) - paint)
    image[..., :3] = np.where(on[..., None], paint.clip(0, 255), image[..., :3])
    return Image.fromarray(image.astype(np.uint8), "RGBA")


def sunglasses(model: Model) -> None:
    """太阳镜：把戴在眼睛上的眼镜推到头顶，镜片下沿搁在头发上，镜腿往后插进头发"""
    gltf = model.gltf
    lens = chart(model, GLASSES[1], 512)  # 镜片上每个点戴在眼睛前时的位置，渐变和反光照着画
    x, y = np.abs(np.nan_to_num(lens[..., 0])), np.nan_to_num(lens[..., 1], nan=1.41)
    t = np.clip((y - 1.379) / .058, 0, 1)[..., None]
    glass = np.array((214, 122, 92)) * (1 - t) + np.array((52, 38, 62)) * t
    side = np.nan_to_num(lens[..., 0]) - np.sign(np.nan_to_num(lens[..., 0])) * .041
    for at, wide, k in ((-.006, .0042, .42), (.004, .0016, .30)):  # 两道斜着的反光
        glass += (255 - glass) * (k * np.clip((wide - np.abs(side - at - (y - 1.41) * .55)) / .0008, 0, 1))[..., None]
    items = gltf["extensions"]["VRM"]["materialProperties"]
    frame, clear = (model.material(k) for k in GLASSES)
    # 镜片下面是头发，透明没有意义，画成不透明的
    keep = {k: items[clear][k] for k in ("name", "textureProperties")}
    items[clear] = json.loads(json.dumps(items[frame])) | keep
    gltf["materials"][clear] |= {"alphaMode": "OPAQUE"}
    repaint(model, {GLASSES[0]: lambda old: Image.new("RGBA", (64, 64), FRAME + (255,)),
                    GLASSES[1]: lambda old: Image.fromarray(glass.clip(0, 255).astype("uint8"))})

    fabric(model, GLASSES[1], None, sheen((255, 236, 226), (-.35, .5, .5, .35, .16)))  # 自带的反光转到某个角度会亮成一片青色

    hair = np.concatenate([model.rows(p["attributes"]["POSITION"])[np.unique(model.rows(p["indices"]))]
                           for m in gltf["meshes"] if m["name"].startswith("Hair") for p in m["primitives"]])
    hair = hair[hair[:, 1] > 1.42]
    a = np.radians(PUSH)
    turn = np.array([[1, 0, 0], [0, np.cos(a), np.sin(a)], [0, -np.sin(a), np.cos(a)]])  # 人朝 -Z，前面抬高
    data = []
    for name in GLASSES:
        part = parts(model, name)[0]
        used = np.unique(model.rows(part["indices"]))
        data.append((part, used, model.rows(part["attributes"]["POSITION"]), model.rows(part["attributes"]["NORMAL"])))
    center = np.array((0, 1.41, -.08))
    moved = [((place[used] - center) * SIZE) @ turn for _, used, place, _ in data]
    front = np.concatenate([m[np.abs(place[used, 2] + .08) < .014] for m, (_, used, place, _) in zip(moved, data)])
    back = REST - front[:, 2].min()
    rise = -9.
    for q in front:
        near = hair[(np.abs(hair[:, 0] - q[0]) < .006) & (np.abs(hair[:, 2] - q[2] - back) < .006)]
        if len(near):
            rise = max(rise, near[:, 1].max() - q[1])
    for m, (part, used, place, normal) in zip(moved, data):
        place[used] = m + (0, rise - .002, back)
        normal[used] = normal[used] @ turn
        gltf["accessors"][part["attributes"]["POSITION"]] |= {"min": place.min(0).tolist(), "max": place.max(0).tolist()}


def main() -> None:
    model = Model(Path(sys.argv[1]))
    cuff(model, "N00_005_01_Tops", .026, .034, .075, .040)
    repaint(model, {"N00_005_01_Tops": hoodie, "N00_001_03_Bottoms": skirt, "N00_004_01_Shoes": shoes, "Onepiece_00_CLOTH": socks,
                    "Body_00_SKIN": nails})
    # 加绒卫衣：厚，褶子宽；裙子是斜纹料；鞋是皮面的
    enrich(model, "N00_005_01_Tops", weave(2048, "fleece"), folds(model, chart(model, "N00_005_01_Tops", 2048), 1.35),
           tint=.02, fold=.06, soft=.55, shade=(.83, .77, .80))
    enrich(model, "N00_001_03_Bottoms", weave(1024, "twill"), tint=.05, soft=.6, shade=(.74, .70, .80))
    fabric(model, "N00_004_01_Shoes", None, sheen((255, 252, 246), (-.35, .6, .2, .16, .35), (.5, .35, .12, .3, .12)), soft=.6)
    sunglasses(model)
    outline(model, GLASSES[0], .04, (.36, .10, .10))
    finish(model, "林小满（AvatarSample_A 改）", Path(sys.argv[2]), Path(sys.argv[3]) if len(sys.argv) > 3 else None)


if __name__ == "__main__":
    main()
