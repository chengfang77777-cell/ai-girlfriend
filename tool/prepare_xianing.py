"""把 VRoid 里导出的夏柠（官方样例 AvatarSample_O 改成成年体型，换上自带的半垂眼脸型和空白款针织衫、百褶裙、乐福鞋）上色，做成应用里用的模型。

    python tool/prepare_xianing.py <VRoid 导出的 xianing.vrm> assets/models/tsundere.vrm [头像.png]

样例 O 的条款和样例 A 一样，见 vroid_dress.py。体型、脸型在 VRoid 工程 xianing.vroid 里调，衣服颜色、发色、发带在这里改，改完重跑。
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, str(Path(__file__).parent))
from vroid_dress import Model, cable, canvas, chart, dye, enrich, fabric, finish, folds, iris, repaint, sheen, stockings, tuck, weave  # noqa: E402

RED, WINE, INK = (178, 30, 44), (92, 18, 34), (44, 40, 50)
WHITE, CREAM = (255, 255, 255), (252, 240, 226)


def cat(n: int) -> Image.Image:
    """胸前绣的小白猫头"""
    big = Image.new("RGBA", (n * 4, n * 4))
    d = ImageDraw.Draw(big)
    f = lambda pts: [(x * n * 4, y * n * 4) for x, y in pts]  # noqa: E731
    for g in (-1, 1):
        d.polygon(f([(.5 + g * .40, .08), (.5 + g * .42, .52), (.5 + g * .06, .28)]), fill=CREAM + (255,))
    d.ellipse([n * .28, n * .88, n * 3.72, n * 3.72], fill=CREAM + (255,))
    for g in (-1, 1):
        x, y = (.5 + g * .20) * n * 4, .56 * n * 4
        d.ellipse([x - n * .17, y - n * .23, x + n * .17, y + n * .23], fill=WINE + (255,))
    d.polygon(f([(.455, .66), (.545, .66), (.5, .72)]), fill=RED + (255,))
    return big.resize((n, n), Image.LANCZOS)


def sweater(blank: Image.Image) -> Image.Image:
    n = 2048
    image, d = canvas((n, n), RED)
    f = lambda pts: [(x * n, y * n) for x, y in pts]  # noqa: E731
    for x0, x1 in ((0, .24), (.76, 1)):  # 毛衣袖口收口，里面露出衬衫袖口
        d.rectangle([x0 * n, .340 * n, x1 * n, .372 * n], fill=WINE)
        d.rectangle([x0 * n, .372 * n, x1 * n, .60 * n], fill=WHITE)
    for g in (-1, 1):  # V 领滚边：酒红，夹一道奶白
        v = [(.5 + g * x, y) for x, y in ((.0575, -.01), (.0515, .045), (0, .123))]
        w = [(.5 + g * x, y) for x, y in ((.0365, -.01), (.0445, .036), (0, .103))]
        d.polygon(f(v + w[::-1]), fill=WINE)
        d.line(f([(.5 + g * x, y) for x, y in ((.0555, -.01), (.0500, .043), (0, .1195))]), fill=CREAM, width=5)
    for g in (0, 1):  # 后领
        pts = [(1 - x if g else x, y) for x, y in ((.242, .041), (.262, .038), (.285, .027), (.306, .0))]
        d.line(f(pts), fill=WINE, width=26)
    d.rectangle([.24 * n, .3235 * n, .76 * n, .40 * n], fill=WINE)  # 下摆罗纹
    # 针织的细纹：一列一列的小 V
    a = np.asarray(image, float)
    y, x = np.mgrid[0:n, 0:n]
    knit = 1 + .045 * np.cos(2 * np.pi * (x / 11)) + .03 * np.cos(2 * np.pi * (y / 9 + np.abs((x / 11) % 1 - .5) * 1.4))
    wool = (np.abs(a - WHITE).sum(-1) > 1)[..., None]
    image = Image.fromarray(np.where(wool, a * knit[..., None], a).clip(0, 255).astype("uint8"))
    # 布上竖着比横着密三成，图案拉高一点穿上才圆
    badge = cat(112).resize((80, 102), Image.LANCZOS)
    image.paste(badge, (int(n * .558 - 40), int(n * .112)), badge)
    ImageDraw.Draw(image).rectangle([.39 * n, .70 * n, .61 * n, n], fill=WHITE)  # 衬衫领和门襟
    return dye(image, blank, 1.8)


def skirt(blank: Image.Image) -> Image.Image:
    """近黑底，暗红和灰的细格"""
    w = h = 1024
    x, y = np.meshgrid(np.arange(w) / w, np.arange(h) / h)
    a = np.zeros((h, w, 3))
    a[:] = INK
    for t in ((x * 11.5) % 1, (y * 7.5) % 1):
        for center, half, color, k in ((.25, .11, (92, 30, 42), .6), (.25, .022, (196, 44, 56), .85), (.72, .018, (150, 144, 156), .7)):
            m = (np.abs((t - center + .5) % 1 - .5) < half)[..., None] * k
            a = a * (1 - m) + np.array(color) * m
    return dye(Image.fromarray(a.astype("uint8")), blank, 1.6)


def shoes(blank: Image.Image) -> Image.Image:
    n = 1024
    image, d = canvas((n, n), (62, 34, 38))
    d.rectangle([0, 0, n, .255 * n], fill=(120, 84, 66))  # 鞋底
    d.ellipse([.26 * n, .25 * n, .74 * n, .48 * n], fill=(150, 112, 88))  # 鞋垫
    return dye(image, blank, 1.4)


def hair(strand: Image.Image) -> Image.Image:
    """黑发，一点点偏冷；太黑了一缕一缕就看不出来"""
    a = np.asarray(strand.convert("RGBA"), float).copy()
    a[..., :3] = a[..., :3] * (1.0, 1.0, 1.03) + (5, 5, 8)
    return Image.fromarray(a.clip(0, 255).astype("uint8"))


def skin(blank: Image.Image) -> Image.Image:
    """样例的皮肤近乎纯白，在房间的光下手像戴了手套：加一点血色，丝袜和嘴唇这些深色的地方不动"""
    a = np.asarray(blank.convert("RGBA"), float).copy()
    pale = np.clip((a[..., :3].min(-1, keepdims=True) - 150) / 60, 0, 1)
    a[..., :3] *= 1 + pale * (np.array((.995, .945, .915)) - 1)
    return Image.fromarray(a.clip(0, 255).astype("uint8"))


def bow(blank: Image.Image) -> Image.Image:
    """左半张是领口的黑蝴蝶结，右半张是染红的，给发带用"""
    a = np.asarray(blank.convert("RGBA").resize((512, 512), Image.LANCZOS), float)
    light = a[..., :3].mean(-1, keepdims=True) / 255
    red = np.dstack([np.clip(np.array((168, 22, 36)) * (.62 + 1.5 * light), 0, 255), a[..., 3:]])
    return Image.fromarray(np.hstack([a, red]).clip(0, 255).astype("uint8"))


def ribbons(model: Model) -> None:
    """把领口的蝴蝶结复制两个，系在马尾根部，跟着头动"""
    gltf = model.gltf
    index = model.material("Accessory_Tie")
    mesh, part = next((m, p) for m in gltf["meshes"] for p in m["primitives"] if p["material"] == index)
    body = next(n for n in gltf["nodes"] if n.get("mesh") == gltf["meshes"].index(mesh))
    head = next(b["node"] for b in gltf["extensions"]["VRM"]["humanoid"]["humanBones"] if b["bone"] == "head")
    joint = gltf["skins"][body["skin"]]["joints"].index(head)
    faces = model.rows(part["indices"]).ravel()
    used, faces = np.unique(faces, return_inverse=True)
    data = {k: model.rows(v)[used].copy() for k, v in part["attributes"].items()}
    data["TEXCOORD_0"][:, 0] = data["TEXCOORD_0"][:, 0] % 1.0001 / 2
    center = (data["POSITION"].min(0) + data["POSITION"].max(0)) / 2
    whole, order = {k: [v] for k, v in data.items()}, [faces]
    for g in (-1, 1):
        # 领结朝正前（-Z），转到朝外侧前方，再往外倒一点贴着马尾
        a, b = np.radians(-38 * g), np.radians(-20 * g)
        turn = np.array([[np.cos(a), 0, np.sin(a)], [0, 1, 0], [-np.sin(a), 0, np.cos(a)]])
        lean = np.array([[np.cos(b), -np.sin(b), 0], [np.sin(b), np.cos(b), 0], [0, 0, 1]])
        spin = (lean @ turn).T
        more = {k: v.copy() for k, v in data.items()}
        more["POSITION"] = ((data["POSITION"] - center) * RIBBON_SIZE @ spin + (g * RIBBON_AT[0], *RIBBON_AT[1:])).astype("f4")
        more["NORMAL"] = (data["NORMAL"] @ spin).astype("f4")
        more["TEXCOORD_0"][:, 0] += .5
        more["JOINTS_0"][:], more["WEIGHTS_0"][:] = (joint, 0, 0, 0), (1, 0, 0, 0)
        order.append(faces + len(used) * len(order))
        for k, v in more.items():
            whole[k].append(v)
    for k, parts in whole.items():
        rows = np.concatenate(parts)
        old = gltf["accessors"][part["attributes"][k]]
        new = {"bufferView": model.append(np.ascontiguousarray(rows).tobytes()), "componentType": old["componentType"],
               "count": len(rows), "type": old["type"]}
        if k == "POSITION":
            new |= {"min": rows.min(0).tolist(), "max": rows.max(0).tolist()}
        gltf["accessors"].append(new)
        part["attributes"][k] = len(gltf["accessors"]) - 1
    rows = np.concatenate(order).astype("<u4")
    gltf["accessors"].append({"bufferView": model.append(rows.tobytes()), "componentType": 5125, "count": len(rows), "type": "SCALAR"})
    part["indices"] = len(gltf["accessors"]) - 1


RIBBON_AT, RIBBON_SIZE = (.112, 1.572, .062), .95


def main() -> None:
    model = Model(Path(sys.argv[1]))
    repaint(model, {"Tops_01": sweater, "Bottoms_01": skirt, "Shoes_01": shoes, "HAIR": hair, "_SKIN": skin, "Accessory_Tie": bow,
                    "EyeIris": lambda old: iris(old.size, (20, 30, 38), (58, 84, 98), (112, 146, 158), (188, 212, 216), .7),
                    "EyeHighlight": lambda old: Image.new("RGBA", old.size, (255, 255, 255, 0))})
    tuck(model, ("Body_00_SKIN",), .012)
    ribbons(model)
    # 针织衫的小 V 有凹凸（衬衫的白边不算）；裙子是斜纹呢；领结是缎子；连裤袜、乐福鞋有光
    enrich(model, "Tops_01", cable(2048, 11, 9), folds(model, chart(model, "Tops_01", 2048), 1.2), tint=.045, fold=.07, relief=.42,
           keep=lambda c: c.min(-1) > 205, soft=.55, shade=(.76, .66, .72))
    enrich(model, "Bottoms_01", weave(1024, "twill"), tint=.05, dark=2, soft=.6, shade=(.72, .68, .76))
    fabric(model, "Accessory_Tie", None, sheen((255, 240, 240), (-.35, .45, .3, .16, .30), (.45, -.1, .2, .12, .14)), soft=.6)
    fabric(model, "Shoes_01", None, sheen((255, 244, 238), (-.35, .6, .18, .14, .55), (.5, .35, .10, .30, .2)), soft=.6)
    stockings(model)
    finish(model, "夏柠（AvatarSample_O 改）", Path(sys.argv[2]), Path(sys.argv[3]) if len(sys.argv) > 3 else None)


if __name__ == "__main__":
    main()
