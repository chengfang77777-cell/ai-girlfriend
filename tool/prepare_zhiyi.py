"""把 VRoid 里导出的沈知意（「新建」女性捏起，只用软件自带预设）上色，做成应用里用的模型。

    python tool/prepare_zhiyi.py <VRoid 导出的 zhiyi.vrm> assets/models/oneesan.vrm [头像.webp]

24 岁的品牌策划：深棕侧分长发、奶白短款小西装敞开穿、黑色高领针织、高腰黑色包臀裙、薄黑丝、黑色红底高跟鞋。
脸型、发型、体型在 VRoid 工程 zhiyi.vroid 里调，颜色和衣服的剪裁在这里改，改完重跑。
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).parent))
from vroid_dress import Model, bump, canvas, chart, chin, cuff, droop, dye, fabric, feet, finish, folds, grain, iris, outline, repaint, sheen, shrink, tuck, weave  # noqa: E402

SUIT, SEAM, KNIT, SKIRT, GOLD = (236, 226, 211), (196, 180, 160), (42, 38, 44), (46, 42, 48), (214, 176, 112)
SHEER, OPAQUE = (112, 88, 82), (34, 29, 33)
HIPS = .09  # 腿长加高跟，胯比标准身材高 9 厘米


def tone(color: np.ndarray, light) -> np.ndarray:
    return color * np.nan_to_num(np.asarray(light, float), nan=1.0)[..., None]


def save(a: np.ndarray, blank: Image.Image, depth: float, alpha=None) -> Image.Image:
    """按空白款的褶子加深；它的影子发蓝，先去掉颜色"""
    size = (a.shape[1], a.shape[0])
    old = blank.convert("RGBA").resize(size, Image.LANCZOS).getchannel("A")
    out = dye(Image.fromarray(np.nan_to_num(a).clip(0, 255).astype("uint8")), blank.convert("L"), depth)
    out = Image.fromarray(np.asarray(out) // 3 * 3 + 1)  # 差一两级的颜色看不出来，合并以后文件小一半
    out.putalpha(old if alpha is None else Image.fromarray(alpha))
    return out


def opening(y: np.ndarray) -> np.ndarray:
    """外套敞开的那一条，在这个高度上半边有多宽"""
    return np.maximum(.027 + np.clip(1.272 - y, 0, .25) * .17, .027 + np.clip(y - 1.285, 0, .12) * .28)


def ribs(place: np.ndarray) -> np.ndarray:
    """针织的坑条，绕着身子走，0 是沟底 1 是条面"""
    turn = np.nan_to_num(np.arctan2(place[..., 0], -place[..., 2] + .02))
    return np.clip(.5 + .75 * np.cos(turn * 84), 0, 1)


def knit(place: np.ndarray):
    """贴身的一层只留黑色细坑条高领衫，别处透明"""
    x, y, z = np.abs(place[..., 0]), place[..., 1], place[..., 2]

    def paint(blank: Image.Image) -> Image.Image:
        n = len(x)
        a = np.zeros((n, n, 3))
        a[:] = KNIT
        stitch = .5 + .5 * np.cos(np.nan_to_num(y) * 2 * np.pi / .0032)
        a = tone(a, .74 + .36 * ribs(place) + .05 * stitch + .02 * grain(n, 1.2, 3))
        a = tone(a, 1 - .5 * np.clip(1 - (opening(y) - x) / .017, 0, 1) * (z < 0))  # 外套门襟投下的影子
        fold = np.exp(-((y - 1.412) / .004) ** 2)  # 翻领压出来的一道
        a = tone(a, (1 - .55 * fold) * (1 + .20 * np.exp(-((y - 1.424) / .006) ** 2)))
        wear = (y > 1.10) & (y < 1.446 + .25 * np.clip(z, -.02, .06)) & (x < .098) & ((z < .0) | (y > 1.30))
        return save(a, blank, 1.2, wear.astype("uint8") * 255)
    return paint


def jacket(place: np.ndarray, crease: np.ndarray):
    """短款羊毛呢小西装，敞开穿：下摆裁到腰线，门襟从领口往下慢慢分开"""
    x, y, z = np.abs(place[..., 0]), place[..., 1], place[..., 2]

    def paint(blank: Image.Image) -> Image.Image:
        n = len(x)
        a = np.zeros((n, n, 3))
        a[:] = SUIT
        a = tone(a, 1 + .022 * weave(n, "wool"))
        a += grain(n, 9, 9)[..., None] * (1.6, 1.0, .2)  # 混纺，颜色有一点点深浅
        a = tone(a, 1 + .055 * crease)
        a = tone(a, 1 - .16 * np.clip(1 - np.hypot(x - .135, y - 1.30) / .05, 0, 1))  # 腋下
        hem = 1.052 + .012 * np.clip(x / .12, 0, 1) - .010 * (z > 0)
        gap = .027 + np.clip(1.272 - y, 0, .25) * .17 - x  # 大于 0 就是敞开的那一条
        front = (z < 0) & (y < 1.36) & (x < .15)
        torso = x < .2
        edge = np.minimum(np.where(front, -gap, 9), np.where(torso, y - hem, 9))  # 离门襟、下摆多远
        a = tone(a, 1 - .30 * np.clip(1 - edge / .0022, 0, 1) + .05 * np.exp(-((edge - .0045) / .0018) ** 2))
        dash = np.sin((y + place[..., 0]) * 2 * np.pi / .0055) > -.25
        a[(np.abs(edge - .0075) < .0006) & dash] = SEAM  # 明线
        cuff = np.abs(x - .495)
        a[(cuff < .0007) & (x > .4)] = SEAM
        flap = y - 1.105 - .06 * (x - .09)  # 两侧的双嵌线口袋，下面一道影子
        pocket = (np.abs(x - .094) < .026) & (z < 0)
        a[pocket & (np.abs(flap) < .0045)] *= 1.03
        a[pocket & (np.abs(np.abs(flap) - .0045) < .0009)] = SEAM
        a[pocket & (np.abs(flap) < .0008)] = np.array(SEAM) * .72
        alpha = np.asarray(blank.convert("RGBA").resize((n, n), Image.LANCZOS).getchannel("A")).copy()
        alpha[(front & (gap > 0)) | ((y < hem) & torso)] = 0
        return save(a, blank, 2.6, alpha)
    return paint


def drape(place: np.ndarray) -> np.ndarray:
    """包臀裙的褶子：胯上几道横的，往两侧散开"""
    x, y = place[..., 0], place[..., 1]
    h = np.exp(-((y - .985) / .045) ** 2) * np.sin((y + .9 * x * x / .15) * 2 * np.pi / .030) * np.clip(np.abs(x) / .06, .25, 1)
    return np.nan_to_num(h + .5 * np.exp(-((y - .70) / .06) ** 2) * np.sin((x + .2 * y) * 2 * np.pi / .055))


def skirt(place: np.ndarray):
    """高腰黑裙，有一点缎面光；皮腰带配一枚小金扣"""
    x, y, z = place[..., 0], place[..., 1], place[..., 2]

    def paint(blank: Image.Image) -> Image.Image:
        n = len(x)
        v, u = np.mgrid[0:n, 0:n]
        a = np.zeros((n, n, 3))
        a[:] = SKIRT
        a = tone(a, 1 + .05 * np.sin((u + 2 * v) * 2 * np.pi / 6) + .02 * grain(n, 1.0, 5) + .08 * drape(place))
        a = tone(a, 1 - .45 * np.exp(-((y - 1.040) / .016) ** 2))  # 外套下摆投下的影子
        a[(np.abs(np.abs(x) - .118) < .0008) & (y < 1.03)] *= .75  # 侧缝
        a[(np.abs(y - .640) < .0008)] *= .6  # 底边
        belt = np.abs(y - 1.112) / .009
        leather = np.array((30, 25, 27)) * (1 + 1.1 * np.exp(-((y - 1.1155) / .0022) ** 2))[..., None]
        a = np.where((belt < 1)[..., None], leather, a)
        a[(belt > 1) & (belt < 1.25)] *= .5
        shine = .72 + .5 * np.clip((y - 1.100) / .024, 0, 1) + .25 * np.exp(-((x + .006) / .004) ** 2)
        ring = (np.abs(x) < .013) & (np.abs(y - 1.112) < .011) & (z < 0) & ~((np.abs(x) < .0095) & (np.abs(y - 1.112) < .0075))
        a = np.where(ring[..., None], np.array(GOLD) * shine[..., None], a)
        return save(a, blank, 1.8)
    return paint


def shoes(blank: Image.Image) -> Image.Image:
    """黑色漆皮，红底"""
    n = 1024
    image, d = canvas((n, n), (30, 27, 31))
    d.rectangle([0, .36 * n, .27 * n, .89 * n], fill=(176, 26, 38))  # 鞋底
    d.rectangle([.132 * n, .57 * n, .27 * n, .89 * n], fill=(30, 27, 31))  # 鞋垫
    return save(np.asarray(image, float), blank, 1.2)


def materials(model: Model, body: np.ndarray) -> None:
    """每种料子的起伏和光泽"""
    cloth, inner, lower = (chart(model, k, n) for k, n in (("Tops_01", 2048), ("Onepiece_00", 2048), ("Bottoms_01", 1024)))
    fabric(model, "Tops_01", bump(weave(2048, "wool") * .5 + folds(model, cloth) * 9, .34), sheen((255, 246, 232), (-.3, .55, .55, .4, .06)),
           soft=.55, shade=(.80, .755, .75))
    fabric(model, "Onepiece_00", bump(ribs(inner) * 3, .14), sheen((226, 220, 236), (-.3, .45, .45, .5, .09)),
           soft=.6, shade=(.72, .68, .74))
    fabric(model, "Bottoms_01", bump(drape(lower) * 3, .4), sheen((214, 206, 224), (-.42, .15, .16, .9, .13), (.55, .1, .22, .9, .06)),
           soft=.55, shade=(.70, .66, .72))
    fabric(model, "Shoes_01", None, sheen((255, 250, 250), (-.35, .62, .16, .13, .95), (.5, .35, .10, .30, .35), (0, -.6, .7, .12, .10)), soft=.6)
    legs = np.nan_to_num((body[..., 1] < .95) & (body[..., 1] > .03)).astype("uint8") * 255
    fabric(model, "Body_00_SKIN", None, sheen((232, 206, 200), (-.30, .1, .13, 1.6, .20), (.62, .1, .12, 1.6, .08)),
           Image.fromarray(legs).resize((1024, 1024)).convert("RGB"))


def skin(place: np.ndarray, normal: np.ndarray):
    """皮肤带一点血色；身上那张画薄黑丝（脚跟着高跟鞋弯的是身体这一层，所以画在这里），脸上那张涂红棕唇釉和一点眼影"""
    x, y = place[..., 0], place[..., 1]

    def paint(image: Image.Image) -> Image.Image:
        a = np.asarray(image.convert("RGBA"), float).copy()
        a[..., :3] *= (1, .982, .965)
        if a.shape[:2] == x.shape:
            # 薄黑丝：正对着看透出一点皮肤，越往侧面越黑，大腿根和脚尖是加厚的
            face = np.abs(normal[..., 2]) / np.maximum(np.linalg.norm(np.nan_to_num(normal), axis=-1), 1e-6)
            thin = np.clip(face, 0, 1) ** 2.2 * np.clip((.74 - y) / .05, 0, 1) * np.clip((y - .03) / .04, 0, 1)
            legs = np.array(OPAQUE) + (np.array(SHEER) - OPAQUE) * np.nan_to_num(thin)[..., None] * .8
            a[..., :3] = np.where((y < 1.115)[..., None], legs, a[..., :3])
            hidden = (y > 1.115) & (y < 1.335) & (np.abs(x) > .09) & (np.abs(x) < .2)  # 腋下：抬手时从西装缝里看到的是衣服
            a[..., :3] = np.where(hidden[..., None], SUIT, a[..., :3])
            a[..., 3] = np.where((y < .034) | (y < .05) & (place[..., 2] < -.066), 0, a[..., 3])  # 尖头鞋比脚趾窄，鞋里看不见的脚趾不画
        else:
            n = len(a)
            v, u = np.mgrid[0:n, 0:n] / n
            red = (a[..., 0] - a[..., 1]) / 255  # 嘴唇比皮肤红，按红的程度上色，唇形不变
            lips = np.clip((red - .075) / .06, 0, 1) * (np.abs(u - .5) < .068) * (np.abs(v - .757) < .017)
            tint = a[..., :3] * (.80, .52, .50)
            a[..., :3] += (tint - a[..., :3]) * lips[..., None]
            for eye in (.341, .659):  # 眼尾一点红棕眼影
                away = np.abs(u - .5) - abs(eye - .5)
                shade = np.exp(-((away - .03) / .05) ** 2 - ((v - .515) / .022) ** 2) * .5
                a[..., :3] *= 1 - shade[..., None] * np.array((.14, .36, .38))
        return Image.fromarray(a.clip(0, 255).astype("uint8"))
    return paint


def lash(image: Image.Image) -> Image.Image:
    """睫毛、眼线统一成深棕：软件自带的那张边上发灰，眼角像有一撮灰点"""
    a = np.asarray(image.convert("RGBA")).copy()
    a[..., :3] = (44, 26, 28)
    return Image.fromarray(a)


def hair(image: Image.Image) -> Image.Image:
    a = np.asarray(image.convert("RGBA"), float).copy()
    a[..., :3] *= (.93, .90, .95)
    return Image.fromarray(a.clip(0, 255).astype("uint8"))


def main() -> None:
    model = Model(Path(sys.argv[1]))
    cuff(model, "Tops_01", .031, .041, .16, .02)  # 西装袖口只收窄一点
    inner = ("Body_00_SKIN", "Onepiece_00")
    tuck(model, inner, .010, HIPS)
    feet(model, ("Body_00_SKIN",))
    # 针织衫和身体在西装里面收一点，不顶出来；领口那一条不动
    under = lambda p: (np.clip((p[:, 1] - 1.10) / .05, 0, 1) * np.clip((1.41 - p[:, 1]) / .06, 0, 1)  # noqa: E731
                       * np.clip((np.abs(p[:, 0]) - .03) / .04, 0, 1) * (np.abs(p[:, 0]) < .22))
    shrink(model, ("Onepiece_00",), .007, under)
    shrink(model, ("Body_00_SKIN",), .011, under)
    chin(model, .0028, .24)
    droop(model, .16, np.radians(2), np.radians(3))
    body, facing = chart(model, "Body_00_SKIN", 2048), chart(model, "Body_00_SKIN", 2048, "NORMAL")
    cloth = chart(model, "Tops_01", 2048)
    repaint(model, {
        "Onepiece_00": knit(chart(model, "Onepiece_00", 2048)),
        "Tops_01": jacket(cloth, folds(model, cloth)), "Bottoms_01": skirt(chart(model, "Bottoms_01", 1024)), "Shoes_01": shoes,
        "HAIR": hair, "_SKIN": skin(body, facing),
        "FaceEyelash": lash, "FaceEyeline": lash,
        "EyeIris": lambda old: iris(old.size, (34, 18, 18), (98, 56, 44), (166, 104, 74), (224, 168, 128), .9),
        "EyeHighlight": lambda old: Image.new("RGBA", old.size, (255, 255, 255, 0))})
    for item in model.gltf["extensions"]["VRM"]["materialProperties"]:  # 深色衣服、头发的轮廓光太白，像描了一道白线
        item["vectorProperties"]["_RimColor"] = [.05, .05, .05, 1]
    materials(model, body)
    outline(model, "Body_00_SKIN", .05, (.2, .1, .1))
    for name in ("Onepiece_00", "Bottoms_01", "Shoes_01"):
        outline(model, name, .05, (.09, .07, .08))
    outline(model, "Tops_01", .05, (.42, .34, .31))
    outline(model, "HAIR", .05, (.14, .07, .07))
    finish(model, "沈知意", Path(sys.argv[2]), Path(sys.argv[3]) if len(sys.argv) > 3 else None, sample=False)


if __name__ == "__main__":
    main()
