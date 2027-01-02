"""把 VRoid 里导出的温念（「新建」女性捏起，只用软件自带预设）上色，做成应用里用的模型。

    python tool/prepare_wennian.py <VRoid 导出的 wennian.vrm> assets/models/iyashi.vrm [头像.webp]

奶茶色齐肩发配猫耳，浅粉针织开衫、奶白底可可色条纹的圆领针织衫、燕麦色格裙、中筒袜。
脸型、发型、体型在 VRoid 工程 wennian.vroid 里调，颜色和图案在这里改，改完重跑。
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).parent))
from vroid_dress import Model, cable, canvas, chart, cuff, dye, enrich, fabric, feet, finish, folds, iris, outline, parts, repaint, sheen, shrink, tuck, weave  # noqa: E402

PINK, ROSE, CREAM, COCOA = (247, 201, 204), (232, 160, 168), (255, 247, 236), (150, 104, 82)


def paw(n: int) -> Image.Image:
    """开衫胸口的小猫爪"""
    big = Image.new("RGBA", (n * 4, n * 4))
    d = ImageDraw.Draw(big)
    for x, y, rx, ry in ((.5, .66, .25, .21), (.20, .42, .10, .13), (.39, .23, .10, .14), (.61, .23, .10, .14), (.80, .42, .10, .13)):
        d.ellipse([(x - rx) * n * 4, (y - ry) * n * 4, (x + rx) * n * 4, (y + ry) * n * 4], fill=CREAM + (255,))
    return big.resize((n, n), Image.LANCZOS)


def stamp(a: np.ndarray, place: np.ndarray, icon: Image.Image, x: float, y: float, size: float) -> None:
    """把图案正着印在身前 (x, y) 处，size 是边长（米）"""
    px = np.asarray(icon, float)
    n = len(px)
    u, v = (x - place[..., 0]) / size + .5, (y - place[..., 1]) / size + .5  # 人朝 -Z，她的左边是 -X，正面看在右边
    hit = (u > 0) & (u < 1) & (v > 0) & (v < 1) & (place[..., 2] < 0)
    dot = px[(v[hit] * n).astype(int), (u[hit] * n).astype(int)]
    k = dot[:, 3:] / 255
    a[hit] = a[hit] * (1 - k) + dot[:, :3] * k


def coat(place: np.ndarray):
    x = np.abs(place[..., 0])

    def paint(blank: Image.Image) -> Image.Image:
        n = len(x)
        a = np.zeros((n, n, 3))
        a[:] = PINK
        v, u = np.mgrid[0:n, 0:n]
        a *= (1 + .035 * np.cos(2 * np.pi * u / 12) + .025 * np.cos(2 * np.pi * (v / 10 + np.abs((u / 12) % 1 - .5) * 1.4)))[..., None]
        stamp(a, place, paw(256), -.098, 1.165, .058)
        u1, v1 = u / n, v / n
        rib = (v1 > .912) & (x < .30) | (v1 > .389) & (v1 < .50) & (x > .40)  # 下摆和袖口的罗纹，沿着布料自带的缝线
        a[rib] = ROSE
        a[rib] *= (1 + .06 * np.cos(2 * np.pi * u / 16))[rib][:, None]
        out = dye(Image.fromarray(a.clip(0, 255).astype("uint8")), blank, 1.5)
        out.putalpha(blank.convert("RGBA").resize((n, n), Image.LANCZOS).getchannel("A"))
        return out
    return paint


def suit(place: np.ndarray):
    """贴身的一层：条纹圆领针织衫、安全裤、中筒袜，其余地方透明露出皮肤。
    针织衫不能是一片奶白：夜里灯光一暖就和皮肤一个颜色，看着像没穿"""
    x, y, z = np.abs(place[..., 0]), place[..., 1], place[..., 2]

    def paint(blank: Image.Image) -> Image.Image:
        a = np.zeros((*x.shape, 3))
        a[:] = CREAM
        ring = np.hypot(x, (z - .022) * 1.05) - .066  # 离脖子中轴多远：绕着脖子剪一圈就是圆领
        shirt = (y > .80) & ((ring > 0) | (y < 1.24)) & (x < .21)
        top = shirt & (y > .86)
        a[top] = (250, 248, 246)
        a[top & ((1.262 - y) % .0245 < .0095) & (y < 1.262)] = COCOA
        turn = np.nan_to_num(np.arctan2(place[..., 0], -z + .02))
        a[top] *= (.965 + .035 * np.cos(turn * 150))[top][:, None]
        band = shirt & (ring < .0095) & (y > 1.20)  # 领口一圈罗纹
        a[band] = COCOA
        a[band] *= (.95 + .10 * np.cos(turn * 60))[band][:, None]
        socks = y < .425
        for low, high, color in ((.392, .400, COCOA), (.376, .384, COCOA)):
            a[(y > low) & (y < high)] = color
        ribs = socks & (y > .368)
        a[ribs] *= (1 + .03 * np.cos(place[..., 0] / .004 * 2 * np.pi))[ribs][:, None]
        out = dye(Image.fromarray(a.clip(0, 255).astype("uint8")), blank, 1.4)
        out.putalpha(Image.fromarray((shirt | socks).astype("uint8") * 255))
        return out
    return paint


def skirt(blank: Image.Image) -> Image.Image:
    """燕麦色底，可可色和奶白的格子"""
    w = h = 1024
    x, y = np.meshgrid(np.arange(w) / w, np.arange(h) / h)
    a = np.zeros((h, w, 3))
    a[:] = (222, 196, 168)
    for t in ((x * 11.5) % 1, (y * 6.5) % 1):
        for center, half, color, k in ((.25, .14, (176, 134, 106), .55), (.62, .035, (255, 246, 234), .75), (.78, .012, (224, 150, 156), .7)):
            m = (np.abs((t - center + .5) % 1 - .5) < half)[..., None] * k
            a = a * (1 - m) + np.array(color) * m
    return dye(Image.fromarray(a.astype("uint8")), blank, 1.5)


def shoes(blank: Image.Image) -> Image.Image:
    n = 1024
    image, d = canvas((n, n), (142, 96, 74))
    d.rectangle([0, 0, n, .255 * n], fill=(96, 66, 54))  # 鞋底
    d.ellipse([.26 * n, .25 * n, .74 * n, .48 * n], fill=(214, 184, 158))  # 鞋垫
    return dye(image, blank, 1.4)


def hair(image: Image.Image) -> Image.Image:
    """预设染浅色时暗处发灰，调暖一点"""
    a = np.asarray(image.convert("RGBA"), float).copy()
    a[..., :3] = 255 * (a[..., :3] / 255) ** (1.02, 1.16, 1.20) * (1.02, .985, .965)
    return Image.fromarray(a.clip(0, 255).astype("uint8"))


def ear(image: Image.Image) -> Image.Image:
    """和头发一个颜色，耳窝和绒毛透粉"""
    a = np.asarray(hair(image), float).copy()
    k = np.clip((a[..., 2:3] - 150) / 50, 0, 1)
    a[..., :3] *= (.95, .93, .95)
    a[..., :3] = a[..., :3] * (1 - k) + (a[..., :3] * .35 + np.array((255, 208, 204)) * .65) * k
    return Image.fromarray(a.clip(0, 255).astype("uint8"))


def main() -> None:
    model = Model(Path(sys.argv[1]))
    cuff(model, "Tops_01", .027, .035, .075, .045)
    tuck(model, ("Body_00_SKIN", "Onepiece_00"), .010)
    feet(model, ("Body_00_SKIN", "Onepiece_00"))
    # 内搭的胸口和后背收一点，不从开衫里顶出来；里面的皮肤多收一点，不从内搭里透出来
    chest = lambda p: (np.clip((p[:, 1] - 1.04) / .05, 0, 1) * np.clip((1.31 - p[:, 1]) / .07, 0, 1)  # noqa: E731
                       * np.clip((np.abs(p[:, 0]) - .02) / .04, 0, 1) * (np.abs(p[:, 0]) < .20))
    shrink(model, ("Onepiece_00",), .012, chest)
    shrink(model, ("Body_00_SKIN",), .018, chest)
    # 胳膊往前抬（托腮、想事情）时，肩前和腋下的内搭会从开衫里顶出来：收一圈，开衫盖着、看不见的那几片去掉
    shoulder = lambda p: (np.clip((np.abs(p[:, 0]) - .075) / .03, 0, 1) * np.clip((.25 - np.abs(p[:, 0])) / .04, 0, 1)  # noqa: E731
                          * np.clip((p[:, 1] - 1.05) / .05, 0, 1))
    shrink(model, ("Onepiece_00", "Body_00_SKIN"), .014, shoulder)
    for name in ("Onepiece_00", "Body_00_SKIN"):
        part = parts(model, name)[0]
        place, faces = model.rows(part["attributes"]["POSITION"]), model.rows(part["indices"]).reshape(-1, 3)
        x = np.abs(place[:, 0])
        under = ((x > .105) & (x < .30) & (place[:, 1] > 1.05))[faces].all(1)
        faces[under] = faces[under][:, :1]
    repaint(model, {
        "Onepiece_00": suit(chart(model, "Onepiece_00", 2048)), "Tops_01": coat(chart(model, "Tops_01", 2048)),
        "Bottoms_01": skirt, "Shoes_01": shoes, "HAIR": hair, "CatEar": ear,
        "EyeIris": lambda old: iris(old.size, (74, 36, 22), (168, 98, 52), (232, 168, 96), (255, 226, 170), 1.1),
        "EyeHighlight": lambda old: Image.new("RGBA", old.size, (255, 255, 255, 0))})
    # 毛绒针织开衫：厚，褶子宽；内搭是棉的；格裙是斜纹呢；乐福鞋是皮的
    enrich(model, "Tops_01", cable(2048, 12, 10), folds(model, chart(model, "Tops_01", 2048), 1.4), tint=.03, fold=.06, relief=.42,
           soft=.5, shade=(.86, .76, .80))
    enrich(model, "Onepiece_00", np.zeros((2048, 2048)), folds(model, chart(model, "Onepiece_00", 2048)) * .15, soft=.55, shade=(.82, .78, .82))
    enrich(model, "Bottoms_01", weave(1024, "twill"), tint=.04, soft=.6, shade=(.80, .72, .72))
    fabric(model, "Shoes_01", None, sheen((255, 246, 234), (-.35, .6, .2, .15, .5), (.5, .35, .10, .30, .2)), soft=.6)
    outline(model, "HAIR", .06, (.36, .18, .15))
    finish(model, "温念", Path(sys.argv[2]), Path(sys.argv[3]) if len(sys.argv) > 3 else None, sample=False)


if __name__ == "__main__":
    main()
