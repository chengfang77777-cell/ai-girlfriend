"""给 VRoid 导出的空白款衣服上色时共用的部分（prepare_xiaoman.py、prepare_xianing.py、prepare_zhiyi.py、prepare_wennian.py）。

官方样例模型的条款允许修改和免费再分发，不能把模型文件收费卖，也不能标成 CC0：
https://vroid.pixiv.help/hc/en-us/articles/4402394424089
从「新建」捏起、只用软件自带预设的模型，归做的人，怎么用都行，只是不能拿去做捏人工具：
https://vroid.pixiv.help/hc/en-us/articles/4405813333657
"""
from __future__ import annotations

import io
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, str(Path(__file__).parent))
from prepare_wataame import Model  # noqa: E402

TERMS = "https://vroid.pixiv.help/hc/en-us/articles/4402394424089"
PRESET_TERMS = "https://vroid.pixiv.help/hc/en-us/articles/4405813333657"
# 同样的条件用 VRoid Hub 的标准写法再写一遍，Blender 的 VRM 插件才认得出允许修改
LICENSE = ("https://hub.vroid.com/license?allowed_to_use_user=everyone&characterization_allowed_user=everyone"
           "&corporate_commercial_use=allow&credit=unnecessary&modification=allow&personal_commercial_use=profit"
           "&redistribution=allow&sexual_expression=disallow&version=1&violent_expression=disallow")



def canvas(size, color):
    image = Image.new("RGB", size, color)
    return image, ImageDraw.Draw(image)


def dye(color: Image.Image, blank: Image.Image, depth: float) -> Image.Image:
    """按空白款的明暗上色：白的地方是原色，褶子里按布的颜色加深，不发灰"""
    base = np.asarray(blank.convert("RGB").resize(color.size, Image.LANCZOS), float) / 255
    paint = np.asarray(color, float) / 255
    out = paint * np.clip(base / .985, 0, 1) ** depth
    return Image.fromarray((out * 255).clip(0, 255).astype("uint8"))


def read_image(model: Model, image: int) -> Image.Image:
    gltf = model.gltf
    view = gltf["bufferViews"][gltf["images"][image]["bufferView"]]
    start = view.get("byteOffset", 0)
    return Image.open(io.BytesIO(bytes(model.binary[start:start + view["byteLength"]])))


def write_image(model: Model, image: int, picture: Image.Image, small: bool = False) -> None:
    """small：不透明、有细颗粒的图存成 JPEG，比 PNG 小好几倍"""
    buffer = io.BytesIO()
    picture.save(buffer, "JPEG", quality=88, subsampling=0) if small else picture.save(buffer, "PNG", optimize=True)
    model.gltf["images"][image] |= {"bufferView": model.append(buffer.getvalue()), "mimeType": "image/jpeg" if small else "image/png"}


def repaint(model: Model, paints: dict) -> None:
    """按材质名换贴图：paints 是 {名字里的一段: 原图 -> 新图}"""
    gltf = model.gltf
    for index, material in enumerate(gltf["materials"]):
        for key, paint in paints.items():
            if key in material["name"]:
                texture = gltf["extensions"]["VRM"]["materialProperties"][index]["textureProperties"]["_MainTex"]
                source = gltf["textures"][texture]["source"]
                write_image(model, source, paint(read_image(model, source)))


def parts(model: Model, name: str) -> list[dict]:
    index = model.material(name)
    return [p for m in model.gltf["meshes"] for p in m["primitives"] if p["material"] == index]


def shrink(model: Model, names: tuple[str, ...], depth: float, where) -> None:
    """把里面那层往里收 depth 米，where(位置) 给出每个点收几成"""
    for name in names:
        part = parts(model, name)[0]
        used = np.unique(model.rows(part["indices"]))
        place, normal = model.rows(part["attributes"]["POSITION"]), model.rows(part["attributes"]["NORMAL"])
        place[used] -= normal[used] * (where(place[used]) * depth)[:, None]


def tuck(model: Model, names: tuple[str, ...], depth: float, up: float = 0) -> None:
    """裙子盖住的胯和大腿收一点：坐下时大腿外侧会从裙子里顶出来。up 是这个人的胯比 161 厘米的标准身材高多少"""
    shrink(model, names, depth, lambda p: np.clip((p[:, 1] - up - .72) / .08, 0, 1) * np.clip((1.03 + up - p[:, 1]) / .06, 0, 1) * (np.abs(p[:, 0]) < .25))


def cuff(model: Model, name: str, high: float, deep: float, reach: float, band: float) -> None:
    """袖口收拢到手腕：模板的袖口像喇叭筒，抬手时看进去是空的，手腕像根细棍插在里面。
    最外面 band 米收到半高 high、半宽 deep（手腕自己大约 19 × 28 毫米），往上 reach 米慢慢放回原来的宽度，正好是罗纹口束出来的蓬袖"""
    skin = parts(model, "Body_00_SKIN")[0]
    body = model.rows(skin["attributes"]["POSITION"])[np.unique(model.rows(skin["indices"]))]
    part = parts(model, name)[0]
    used = np.unique(model.rows(part["indices"]))
    place = model.rows(part["attributes"]["POSITION"])
    for side in (-1, 1):
        sleeve = used[place[used, 0] * side > .30]
        p = place[sleeve].copy()
        along = p[:, 0] * side
        end = along.max()
        ring = p[along > end - .02]
        old = (ring.min(0) + ring.max(0)) / 2
        wrist = body[np.abs(body[:, 0] * side - end + .015) < .012]
        new = (wrist.min(0) + wrist.max(0)) / 2
        t = np.clip((along - end + band + reach) / reach, 0, 1)
        t = t * t * (3 - 2 * t)
        for k, size in ((1, high), (2, deep)):
            times = size / (np.ptp(ring[:, k]) / 2)
            p[:, k] = old[k] + (p[:, k] - old[k]) * (1 + (times - 1) * t) + (new[k] - old[k]) * t
        place[sleeve] = p


def feet(model: Model, names: tuple[str, ...]) -> None:
    """鞋里的脚收一点，袜子不从鞋面戳出来"""
    shrink(model, names, .005, lambda p: np.clip((.10 - p[:, 1]) / .03, 0, 1))


def stretch(model: Model, name: str, top: float, times: float) -> None:
    """裙子放长：高度 top 以下的部分拉长到 times 倍"""
    part = parts(model, name)[0]
    used = np.unique(model.rows(part["indices"]))
    place = model.rows(part["attributes"]["POSITION"])
    y = place[used, 1]
    place[used, 1] = np.where(y < top, top - (top - y) * times, y)


def chin(model: Model, up: float, round_: float) -> None:
    """尖下巴磨圆：下巴尖抬高 up 米，靠近下巴尖的两边往外补 round_ 成"""
    part = parts(model, "Face_00_SKIN")[0]
    used = np.unique(model.rows(part["indices"]))
    place = model.rows(part["attributes"]["POSITION"])
    p = place[used]
    front = p[p[:, 2] < np.percentile(p[:, 2], 40)]
    tip = front[:, 1].min()
    near = np.clip((tip + .034 - p[:, 1]) / .034, 0, 1)
    near = near * near * (3 - 2 * near)  # 从嘴唇下面开始慢慢变
    x = p[:, 0]
    p[:, 1] += up * near * np.exp(-(x / .014) ** 2)
    p[:, 0] += x * round_ * near * np.exp(-(x / .026) ** 2)
    place[used] = p


def chart(model: Model, name: str, n: int, what: str = "POSITION") -> np.ndarray:
    """贴图上每个点穿在身上时的位置（米，人朝 -Z）：n×n×3，没有布的地方是 nan。画领口、袜口就不用猜贴图坐标了。
    what 换成 NORMAL 得到的是那一点朝哪边"""
    out = np.full((n, n, 3), np.nan)
    for part in parts(model, name):
        place, uv = model.rows(part["attributes"][what]), model.rows(part["attributes"]["TEXCOORD_0"]) % 1.0001 * n
        for tri in model.rows(part["indices"]).reshape(-1, 3):
            (ax, ay), (bx, by), (cx, cy) = uv[tri]
            x0, x1 = int(max(min(ax, bx, cx) - 1, 0)), int(min(max(ax, bx, cx) + 2, n))
            y0, y1 = int(max(min(ay, by, cy) - 1, 0)), int(min(max(ay, by, cy) + 2, n))
            area = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
            if abs(area) < 1e-9 or x1 <= x0 or y1 <= y0:
                continue
            y, x = np.mgrid[y0:y1, x0:x1] + .5
            u = ((by - cy) * (x - cx) + (cx - bx) * (y - cy)) / area
            v = ((cy - ay) * (x - cx) + (ax - cx) * (y - cy)) / area
            inside = (u > -.02) & (v > -.02) & (u + v < 1.02)
            out[y0:y1, x0:x1][inside] = np.stack([u, v, 1 - u - v], -1)[inside] @ place[tri].astype(float)
    for _ in range(6):  # 往布边外多画几个点，缝上不露白
        for axis, step in ((0, 1), (0, -1), (1, 1), (1, -1)):
            near = np.roll(out, step, axis)
            out = np.where(np.isnan(out), near, out)
    return out


def outline(model: Model, name: str, width: float, color: tuple[float, ...] | None = None) -> None:
    """描边粗细（厘米）和颜色"""
    for item in model.gltf["extensions"]["VRM"]["materialProperties"]:
        if name in item["name"]:
            item["floatProperties"] |= {"_OutlineWidth": width, "_OutlineWidthMode": 1}
            item["keywordMap"] = {k: v for k, v in item.get("keywordMap", {}).items() if not k.startswith("MTOON_OUTLINE")}
            item["keywordMap"] |= {"MTOON_OUTLINE_WIDTH_WORLD": True, "MTOON_OUTLINE_COLOR_MIXED": True}
            item["floatProperties"]["_OutlineColorMode"] = 1
            if color:
                item["vectorProperties"]["_OutlineColor"] = [*color, 1]


def iris(size: tuple[int, int], dark, middle, bright, glow, sparkle: float) -> Image.Image:
    """两只眼珠：上深下亮，中间瞳孔，左上一大一小两点高光（sparkle 是高光大小）"""
    w, h = size[0] * 2, size[1] * 2
    out = np.zeros((h, w, 4))
    y, x = np.mgrid[0:h, 0:w]
    for center in (.2515, .7465):
        u, v = (x / w - center) / .108, (y / h - .51) / .247
        r = np.hypot(u, v)
        ball = np.clip((1 - r) * 40, 0, 1)
        t = np.clip(v * .5 + .5, 0, 1)[..., None]
        color = np.where(t < .5, np.array(dark) + (np.array(middle) - dark) * np.clip((t - .16) / .34, 0, 1),
                         np.array(middle) + (np.array(bright) - middle) * np.clip((t - .5) / .4, 0, 1))
        ray = 1 + .05 * np.cos(np.arctan2(v, u) * 34) * np.clip((r - .4) * 4, 0, 1)
        color = color * ray[..., None]
        moon = np.clip(1 - np.hypot(u / .62, (v - .62) / .30), 0, 1)[..., None]
        color = color + (np.array(glow) - color) * np.clip(moon * 1.5, 0, .85)
        pupil = np.clip((1 - np.hypot(u / .30, (v + .02) / .36)) * 9, 0, 1)[..., None]
        color = color + (np.array(dark) * .55 - color) * pupil * .92
        rim = np.clip((r - .86) * 11, 0, 1)[..., None]
        color = color + (np.array(dark) * .75 - color) * rim * .9
        for cx, cy, rx, ry, k in ((-.36, -.40, .23, .25, 1), (.34, .46, .10, .11, .9), (-.02, .70, .055, .06, .7)):
            spot = np.clip((1 - np.hypot((u - cx) / (rx * sparkle), (v - cy) / (ry * sparkle))) * 8, 0, 1)[..., None] * k
            color = color + (255 - color) * spot
        out[..., :3] = np.where(ball[..., None] > 0, color, out[..., :3])
        out[..., 3] = np.maximum(out[..., 3], ball * 255)
    return Image.fromarray(out.clip(0, 255).astype("uint8")).resize(size, Image.LANCZOS)


def droop(model: Model, lid: float, tilt: float, brow: float) -> None:
    """平时的眼皮就合下来一点（lid 是占闭眼的几成），眼梢往下转 tilt 弧度，眉梢往下转 brow 弧度。闭眼、笑眼这些表情合到底时的样子不变"""
    gltf = model.gltf
    mesh = next(m for m in gltf["meshes"] if m["primitives"][0].get("targets"))
    names = mesh["primitives"][0]["extras"]["targetNames"]
    part = mesh["primitives"][0]
    place = model.rows(part["attributes"]["POSITION"])
    close = model.rows(part["targets"][names.index("Fcl_EYE_Close")]["POSITION"]).copy() * lid
    place += close
    for index, name in enumerate(names):
        if not name.startswith(("Fcl_EYE_Close", "Fcl_EYE_Joy", "Fcl_ALL_Joy")):
            continue
        move = model.rows(part["targets"][index]["POSITION"])
        # 单眼的只扣自己那一侧
        move -= close * (np.abs(move).sum(1, keepdims=True) > 0) if name.endswith(("_R", "_L")) else close
    lash = place[np.unique(model.rows(parts(model, "FaceEyeline")[0]["indices"]))]
    x, y = np.abs(place[:, 0]) - np.abs(lash[:, 0]).mean(), place[:, 1] - lash[:, 1].mean()
    place[:, 1] -= x * np.tan(tilt) * np.exp(-(x / .035) ** 4 - (y / .028) ** 4) * (place[:, 2] < 0)
    used = np.unique(model.rows(parts(model, "FaceBrow")[0]["indices"]))
    x = np.abs(place[used, 0])
    place[used, 1] -= (x - x.mean()) * np.tan(brow)


def grain(n: int, size: float, seed: int) -> np.ndarray:
    """布面的颗粒：平均 0、起伏 1 左右的噪点，size 是颗粒有几个像素大"""
    noise = np.random.default_rng(seed).integers(0, 256, (n, n), "uint8")
    soft = np.asarray(Image.fromarray(noise).filter(ImageFilter.GaussianBlur(size)), float)
    return (soft - soft.mean()) / max(soft.std(), 1e-6)


def bump(height: np.ndarray, strength: float) -> Image.Image:
    """高低图（像素为单位的高度）变成法线图：布纹和褶子会跟着光走"""
    h = np.nan_to_num(height)
    dy, dx = np.gradient(h)
    normal = np.dstack([-dx * strength, dy * strength, np.ones_like(h)])
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    return Image.fromarray(((normal * .5 + .5) * 255).round().astype("uint8"))


def sheen(color, *spots) -> Image.Image:
    """反光球：每个亮斑是 (横, 竖, 宽, 高, 亮度)，-1～1，上面和右面为正。叠加在原色上"""
    n = 256
    x, y = np.meshgrid(np.linspace(-1, 1, n), np.linspace(1, -1, n))
    light = sum(k * np.exp(-((x - u) / w) ** 2 - ((y - v) / h) ** 2) for u, v, w, h, k in spots)
    return Image.fromarray((np.clip(light, 0, 1)[..., None] * color).clip(0, 255).astype("uint8"))


def fabric(model: Model, name: str, normal: Image.Image | None = None, gloss: Image.Image | None = None,
           mask: Image.Image | None = None, soft: float | None = None, shade=None) -> None:
    """给一种料子单独配：normal 布纹起伏，gloss 光泽（mask 白的地方才有），soft 明暗交界有多硬（0～1），shade 暗部的颜色"""
    gltf = model.gltf

    def add(picture: Image.Image) -> int:
        gltf["images"].append({"name": f"{name}_{len(gltf['images'])}"})
        write_image(model, len(gltf["images"]) - 1, picture, small=True)
        gltf["textures"].append({"sampler": 0, "source": len(gltf["images"]) - 1})
        return len(gltf["textures"]) - 1

    item = gltf["extensions"]["VRM"]["materialProperties"][model.material(name)]
    if normal:
        item["textureProperties"]["_BumpMap"] = add(normal)
    if gloss:
        item["textureProperties"]["_SphereAdd"] = add(gloss)
        item["floatProperties"]["_RimLightingMix"] = 1  # 光泽跟着房间的光变暗，夜里不会自己发亮
    if mask:
        item["textureProperties"]["_RimTexture"] = add(mask)
    if soft is not None:
        item["floatProperties"]["_ShadeToony"] = soft
    if shade:
        item["vectorProperties"]["_ShadeColor"] = [*shade, 1]


def joints(model: Model) -> dict:
    """骨头在站直时的位置（米）"""
    nodes = model.gltf["nodes"]
    parent = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}

    def at(i):
        p = np.zeros(3)
        while i is not None:
            p, i = p + np.array(nodes[i].get("translation", (0, 0, 0))), parent.get(i)
        return p
    return {b["bone"]: at(b["node"]) for b in model.gltf["extensions"]["VRM"]["humanoid"]["humanBones"]}


def folds(model: Model, place: np.ndarray, coarse: float = 1.0) -> np.ndarray:
    """衣服的褶子（高低，-1～1）：腋下、手肘内侧、袖口上方，还有腰两侧斜着收的几道。coarse 越大褶子越宽，厚料子用大的"""
    bone = joints(model)
    x, y, z = np.abs(place[..., 0]), place[..., 1], place[..., 2]
    root, elbow, wrist = (abs(bone[k][0]) for k in ("leftUpperArm", "leftLowerArm", "leftHand"))
    up = y - bone["leftUpperArm"][1]
    wave = lambda t, w: np.sin(t * 2 * np.pi / (w * coarse))  # noqa: E731
    arm = np.clip((x - root - .04) / .03, 0, 1)
    inner = np.clip((bone["leftLowerArm"][2] + .02 - z) / .05, 0, 1)  # 手臂往前弯，褶子在前面
    h = arm * inner * np.exp(-((x - elbow) / .05) ** 2) * wave(x + .55 * up, .026)
    h += .55 * arm * np.exp(-((x - wrist + .075) / .04) ** 2) * wave(x - .35 * up + .2 * z, .031)
    h += .5 * arm * np.exp(-((x - root - .09) / .035) ** 2) * wave(x + .9 * up, .034)
    chest, waist = bone["leftUpperArm"][1], bone["spine"][1]
    body = (1 - arm) * np.exp(-((y - waist - (chest - waist) * .42) / .07) ** 2) * np.clip((x - .055) / .05, 0, 1)
    return np.nan_to_num(h + .6 * body * wave(y + .75 * x, .040))


def weave(n: int, kind: str) -> np.ndarray:
    """几种料子的表面，起伏 1 左右：wool 呢子，fleece 卫衣，cotton 平纹棉布，twill 斜纹裙料，satin 几乎没有纹"""
    v, u = np.mgrid[0:n, 0:n]
    line = lambda t, w: np.sin(t * 2 * np.pi / w)  # noqa: E731
    if kind == "wool":
        return .45 * line(u + v, 5) + .8 * grain(n, 1.1, 7) + .5 * grain(n, 3.0, 8)
    if kind == "fleece":
        return .55 * line(u, 5) * line(v, 6) + .7 * grain(n, 1.2, 11) + .12 * grain(n, 5.0, 12)
    if kind == "cotton":
        return .6 * line(u, 4) * line(v, 4) + .5 * grain(n, 1.0, 13)
    if kind == "twill":
        return .8 * line(u + v, 6) + .35 * grain(n, 1.0, 15)
    return .3 * line(u + 2 * v, 6) + .2 * grain(n, 1.0, 16)


def cable(n: int, w: float, h: float) -> np.ndarray:
    """针织：一列一列的小 V，-1～1"""
    v, u = np.mgrid[0:n, 0:n]
    return .6 * np.cos(2 * np.pi * u / w) + .4 * np.cos(2 * np.pi * (v / h + np.abs((u / w) % 1 - .5) * 1.4))


def enrich(model: Model, name: str, surface: np.ndarray, crease: np.ndarray | float = 0, *, tint: float = .022, dark: float = 1.0,
           fold: float = .055, relief: float = .3, keep=None, **look) -> None:
    """在已经上好色的衣服上加料子：surface 是布面，crease 是褶子。tint、fold 是深浅差几成，dark 给黑料子补一点看得见的纹。
    keep(颜色) 为真的地方不动（皮肤）；其余参数同 fabric"""
    gltf = model.gltf
    texture = gltf["extensions"]["VRM"]["materialProperties"][model.material(name)]["textureProperties"]["_MainTex"]
    source, n = gltf["textures"][texture]["source"], len(surface)
    a = np.asarray(read_image(model, source).convert("RGBA").resize((n, n), Image.LANCZOS), float).copy()
    part = np.ones((n, n)) if keep is None else 1 - keep(a[..., :3]).astype(float)
    crease = np.broadcast_to(np.asarray(crease, float), (n, n))
    a[..., :3] *= (1 + part * (tint * surface + fold * crease))[..., None]
    a[..., :3] += (part * (surface + 2 * crease) * dark)[..., None]
    a[..., :3] = a[..., :3] // 3 * 3 + 1  # 差一两级的颜色看不出来，合并以后文件小一半
    write_image(model, source, Image.fromarray(a.clip(0, 255).astype("uint8")))
    fabric(model, name, bump(part * (surface * .5 + crease * 9), relief), **look)


def stockings(model: Model, name: str = "Body_00_SKIN", power: float = .2) -> None:
    """腿上深色的袜子加一道顺着腿的光"""
    source = model.gltf["textures"][model.gltf["extensions"]["VRM"]["materialProperties"][model.material(name)]["textureProperties"]["_MainTex"]]["source"]
    color = np.asarray(read_image(model, source).convert("RGB").resize((1024, 1024)), float)
    legs = (color.max(-1) < 120) & (np.nan_to_num(chart(model, name, 1024)[..., 1], nan=9) < .95)
    fabric(model, name, None, sheen((226, 214, 222), (-.30, .1, .13, 1.6, power), (.62, .1, .12, 1.6, power * .4)),
           Image.fromarray(legs.astype("uint8") * 255).convert("RGB"))


def finish(model: Model, title: str, target: Path, cover: Path | None, sample: bool = True) -> None:
    """写许可和封面，去掉换下来的旧数据，存盘"""
    gltf = model.gltf
    meta = gltf["extensions"]["VRM"]["meta"]
    meta |= {"title": title, "author": "pixiv VRoid Project", "version": "1.0", "allowedUserName": "Everyone",
             "commercialUssageName": "Allow", "violentUssageName": "Disallow", "sexualUssageName": "Disallow",
             "licenseName": "Other", "otherLicenseUrl": LICENSE, "otherPermissionUrl": LICENSE, "reference": TERMS}
    if not sample:
        meta |= {"author": "ai_girlfriend_vrm", "reference": PRESET_TERMS}
    if cover and "texture" in meta:
        face = Image.open(cover).convert("RGBA")
        page = Image.alpha_composite(Image.new("RGBA", face.size, (255, 236, 214, 255)), face)  # 头像是透明底的
        write_image(model, gltf["textures"][meta["texture"]]["source"], page.convert("RGB").resize((512, 512), Image.LANCZOS))
    compact(model)
    model.save(target)


def compact(model: Model) -> None:
    """换下来的旧贴图从文件里去掉，剩下的按原顺序排紧"""
    gltf = model.gltf
    used = {a["bufferView"] for a in gltf["accessors"] if "bufferView" in a} | {i["bufferView"] for i in gltf["images"]}
    for accessor in gltf["accessors"]:
        for part in ("indices", "values"):
            if "sparse" in accessor:
                used.add(accessor["sparse"][part]["bufferView"])
    views, data, where = [], bytearray(), {}
    for index in sorted(used):
        view = dict(gltf["bufferViews"][index])
        start = view.get("byteOffset", 0)
        data += b"\0" * (-len(data) % 4)
        where[index] = len(views)
        views.append(view | {"byteOffset": len(data)})
        data += model.binary[start:start + view["byteLength"]]
    for accessor in gltf["accessors"]:
        if "bufferView" in accessor:
            accessor["bufferView"] = where[accessor["bufferView"]]
        for part in ("indices", "values"):
            if "sparse" in accessor:
                accessor["sparse"][part]["bufferView"] = where[accessor["sparse"][part]["bufferView"]]
    for image in gltf["images"]:
        image["bufferView"] = where[image["bufferView"]]
    gltf["bufferViews"], model.binary = views, data
