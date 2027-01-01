"""给苏晚换身体和衣服：脸、银发马尾、骨架还是原来的模型，身体、长大衣、内搭、长裤、短靴是自己在 VRoid Studio 里新做的（suwan_coat.vroid）。

    python tool/prepare_suwan.py <苏晚_原件.vrm> <suwan_coat.vrm> assets/models/senpai.vrm

VRoid Studio 打不开 VRM，所以不能把她放进去换衣服；两个模型的骨架只差几毫米，就按骨头对位接过来。
原件都在 D:/AIClaude/备份与素材/模型原件/。原来的模型许可写明可以修改，要署名，见 CREDITS.md。
"""
from __future__ import annotations

import copy
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy.interpolate import griddata
from scipy.ndimage import distance_transform_edt

sys.path.insert(0, str(Path(__file__).parent))
from vroid_dress import (Model, chart, compact, cuff, dye, enrich, fabric, feet, folds, grain, outline, parts, read_image, repaint, sheen, shrink, weave)  # noqa: E402

HEEL = .0425  # 鞋跟把人垫高多少，和 VRoid 导出的一致
GOLD, INK = (214, 176, 112), (38, 35, 40)
LOOKS = {  # 大衣、里子、内搭、长裤
    "camel": ((205, 170, 130), (122, 94, 72), INK, (52, 49, 56)),
    "cream": ((205, 170, 130), (122, 94, 72), INK, (232, 224, 210)),
    "char": ((84, 84, 94), (50, 48, 56), (118, 34, 48), (40, 38, 44)),
}
STYLE = "cream"
NECK, SLOPE = 1.268, 1.60  # V 领尖的高度，往上敞开的斜度
BELT = 1.055  # 腰带上沿，内搭塞在里面


def places(gltf: dict) -> dict:
    """每根骨头站直时在哪，按名字查"""
    nodes = gltf["nodes"]
    parent = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}
    out = {}
    for i, n in enumerate(nodes):
        p, j = np.zeros(3), i
        while j is not None:
            p, j = p + np.array(nodes[j].get("translation", (0, 0, 0)), float), parent.get(j)
        out[n["name"]] = p
    return out


def store(model: Model, data: np.ndarray, kind: str, bounds: bool = False) -> int:
    code = {"f": 5126, "u2": 5123, "u4": 5125}[data.dtype.str[1:].replace("f4", "f")]
    item = {"bufferView": model.append(data.tobytes()), "componentType": code, "count": len(data), "type": kind}
    if bounds:
        item |= {"min": data.min(0).tolist(), "max": data.max(0).tolist()}
    model.gltf["accessors"].append(item)
    return len(model.gltf["accessors"]) - 1


def pack(model: Model, part: dict, tri: np.ndarray, data: dict) -> None:
    """只留用到的顶点，写成这一块自己的数据"""
    used, index = np.unique(tri, return_inverse=True)
    part["indices"] = store(model, index.reshape(-1, 1).astype("<u4"), "SCALAR")
    kinds = {"POSITION": ("<f4", "VEC3"), "NORMAL": ("<f4", "VEC3"), "TEXCOORD_0": ("<f4", "VEC2"), "JOINTS_0": ("<u2", "VEC4"), "WEIGHTS_0": ("<f4", "VEC4")}
    part["attributes"] = {k: store(model, np.ascontiguousarray(data[k][used]).astype(t), kind, k == "POSITION") for k, (t, kind) in kinds.items()}


def link(model: Model, donor: Model) -> tuple[np.ndarray, np.ndarray]:
    """donor 的每根骨头：点要挪多少、对应 model 的第几根"""
    g, d = model.gltf, donor.gltf
    here, there = places(g), places(d)
    names = {n["name"]: i for i, n in enumerate(g["nodes"])}
    parent = {c: i for i, n in enumerate(d["nodes"]) for c in n.get("children", [])}

    def skin(k: dict) -> dict:
        body = next(i for i, m in enumerate(k["meshes"]) if m["name"].startswith("Body"))
        return k["skins"][next(n["skin"] for n in k["nodes"] if n.get("mesh") == body)]
    mine, shift, table = skin(g)["joints"], [], []
    for j in skin(d)["joints"]:
        while d["nodes"][j]["name"] not in names or names[d["nodes"][j]["name"]] not in mine:
            j = parent[j]  # 裙摆这些她没有的骨头，算到上一级身上
        name = d["nodes"][j]["name"]
        shift.append(here[name] - there[name])
        table.append(mine.index(names[name]))
    return np.array(shift), np.array(table)


def lift(model: Model, up: float) -> None:
    """穿上高跟鞋，整个人连骨架抬高 up 米"""
    g = model.gltf
    next(n for n in g["nodes"] if n["name"] == "J_Bip_C_Hips")["translation"][1] += up
    moved = set()
    for skin in g["skins"]:
        for k, j in enumerate(skin["joints"]):
            if g["nodes"][j]["name"] != "Root" and (skin["inverseBindMatrices"], k) not in moved:
                model.rows(skin["inverseBindMatrices"]).reshape(-1, 16)[k, 13] -= up
                moved.add((skin["inverseBindMatrices"], k))
    done = set()
    for mesh in g["meshes"]:
        for part in mesh["primitives"]:
            index = part["attributes"]["POSITION"]
            if index not in done:
                done.add(index)
                rows = model.rows(index)
                rows[:, 1] += up
                g["accessors"][index] |= {"min": rows.min(0).tolist(), "max": rows.max(0).tolist()}


def graft(model: Model, donor: Model) -> None:
    """把 donor 的身体和衣服接到 model 上，顶掉原来的"""
    g = model.gltf
    mesh = next(m for m in g["meshes"] if m["name"].startswith("Body"))
    first = mesh["primitives"][0]["attributes"]
    neck = {k: model.rows(first[k]).copy() for k in ("POSITION", "NORMAL", "TEXCOORD_0")}
    ring = np.unique(model.rows(parts(model, "Body_00_SKIN")[0]["indices"]))
    ring = ring[neck["POSITION"][ring, 1] > 1.30 + HEEL]
    swap = ("Body_00_SKIN", "Tops_01", "Bottoms_01", "Shoes_01", "Onepiece_00")
    g["materials"].append({"name": "N00_010_01_Onepiece_00_CLOTH"})
    g["extensions"]["VRM"]["materialProperties"].append({})
    kept = [p for p in mesh["primitives"] if not any(k in g["materials"][p["material"]]["name"] for k in swap)]
    for part in kept:
        data = {k: model.rows(v).copy() for k, v in part["attributes"].items()}
        pack(model, part, model.rows(part["indices"]).reshape(-1, 3).astype(int), data)
    fresh = []
    shift, table = link(model, donor)
    for name in swap:
        part = parts(donor, name)[0]
        data = {k: donor.rows(v).copy() for k, v in part["attributes"].items()}
        tri = donor.rows(part["indices"]).reshape(-1, 3).astype(int)
        w = data["WEIGHTS_0"] / np.maximum(data["WEIGHTS_0"].sum(1, keepdims=True), 1e-9)
        data["POSITION"] = data["POSITION"] + (shift[data["JOINTS_0"]] * w[..., None]).sum(1)
        if name == "Body_00_SKIN":  # 脖子和头皮用原来的形状，和脸接得上
            low = 1.325 + HEEL
            for i in np.unique(tri)[data["POSITION"][np.unique(tri), 1] > low]:
                near = np.abs(neck["TEXCOORD_0"][ring] - data["TEXCOORD_0"][i]).sum(1)
                k = near.argmin()
                if near[k] < 2e-3:
                    t = np.clip((data["POSITION"][i, 1] - low) / .03, 0, 1)
                    for key in ("POSITION", "NORMAL"):
                        data[key][i] = data[key][i] * (1 - t) + neck[key][ring[k]] * t
        data["JOINTS_0"] = table[data["JOINTS_0"]]
        index = model.material(name)
        fresh.append((index, tri, data))
        dress(model, donor, index, donor.material(name))
    mesh["primitives"] = kept
    for index, tri, data in fresh:
        part = {"mode": 4, "material": index}
        pack(model, part, tri, data)
        mesh["primitives"].append(part)

    springs = g["extensions"]["VRM"]["secondaryAnimation"]
    springs["boneGroups"] = [b for b in springs["boneGroups"] if not b.get("comment", "").startswith(("Skirt", "Hood"))]


def drape(model: Model) -> None:
    """大衣胯以下的部分跟着大腿走：坐下时前襟搭在腿上，后片压在身下。左右两片在中线上慢慢换"""
    g = model.gltf
    mesh = next(i for i, m in enumerate(g["meshes"]) if m["name"].startswith("Body"))
    joints = g["skins"][next(n["skin"] for n in g["nodes"] if n.get("mesh") == mesh)]["joints"]
    leg = {k: joints.index(next(i for i, n in enumerate(g["nodes"]) if n["name"] == f"J_Bip_{k}_UpperLeg")) for k in "LR"}
    part = parts(model, "Tops_01")[0]["attributes"]
    place, bone, weight = model.rows(part["POSITION"]), model.rows(part["JOINTS_0"]), model.rows(part["WEIGHTS_0"])
    for i in np.flatnonzero((place[:, 1] < 1.0) & (np.abs(place[:, 0]) < .35)):
        t = float(smooth(place[i, 1], 1.0, .84))
        t = t * t * (3 - 2 * t)
        right = float(smooth(place[i, 0], -.05, .05))
        mix = {}
        for b, w in zip(bone[i], weight[i] / max(weight[i].sum(), 1e-9)):
            mix[int(b)] = mix.get(int(b), 0) + float(w) * (1 - t)
        for k, w in (("L", 1 - right), ("R", right)):
            mix[leg[k]] = mix.get(leg[k], 0) + w * t
        top = sorted(mix.items(), key=lambda e: -e[1])[:4]
        top += [(0, 0.)] * (4 - len(top))
        total = sum(w for _, w in top)
        bone[i], weight[i] = [b for b, _ in top], [w / total for _, w in top]

    # 前襟原来比裤子鼓出四五厘米，坐下时会立起来戳穿桌面：越往下越往里收；弯折也照着底下的裤子，抬腿时裤子就不会顶出来
    pants = parts(model, "Bottoms_01")[0]
    used = np.unique(model.rows(pants["indices"]))
    under, legs, pull = (model.rows(pants["attributes"][k])[used] for k in ("POSITION", "JOINTS_0", "WEIGHTS_0"))
    ahead = under[:, 2] < 0
    under, legs, pull = under[ahead], legs[ahead], pull[ahead]
    place[:, 2] = np.where((place[:, 2] < 0) & (np.abs(place[:, 0]) < .3), place[:, 2] * np.interp(place[:, 1], [.60, .85, 1.02], [.76, .84, 1]), place[:, 2])
    # 后片、两侧原来是伞形的，坐下时会穿过椅面、在椅子两边撑成一个圆盘：收成直身
    low = (place[:, 1] < .96) & (np.abs(place[:, 0]) < .3)
    back = low & (place[:, 2] > 0)
    place[back, 2] = np.minimum(place[back, 2], place[back, 2] * np.interp(place[back, 1], [.60, .75, .96], [.56, .64, 1]))
    place[low, 0] *= np.interp(place[low, 1], [.60, .75, .96], [.84, .88, 1])
    for i in np.flatnonzero((place[:, 1] < 1.04) & (place[:, 2] < -.02) & (np.abs(place[:, 0]) < .2)):
        t = float(smooth(place[i, 1], 1.04, .98))
        gap = np.hypot(under[:, 0] - place[i, 0], under[:, 1] - place[i, 1])
        mix = {int(b): float(w) * (1 - t) for b, w in zip(bone[i], weight[i]) if w > 0}
        near = np.argsort(gap)[:4]
        share = 1 / (gap[near] + .004)
        for k, r in zip(near, share / share.sum()):
            for b, w in zip(legs[k], pull[k]):
                mix[int(b)] = mix.get(int(b), 0) + float(w) * r * t
        top = sorted(mix.items(), key=lambda e: -e[1])[:4]
        top += [(0, 0.)] * (4 - len(top))
        total = sum(w for _, w in top)
        bone[i], weight[i] = [b for b, _ in top], [w / total for _, w in top]

    # 被前襟盖住的裤子和皮肤，一律比大衣低一截；露在前襟中间的不动
    cloth = np.unique(model.rows(parts(model, "Tops_01")[0]["indices"]))
    cloth = place[cloth][(place[cloth][:, 2] < .02) & (place[cloth][:, 1] < 1.12) & (np.abs(place[cloth][:, 0]) < .3)].astype(float)
    ring = np.unique(model.rows(parts(model, "Tops_01")[0]["indices"]))
    ring = place[ring][(place[ring][:, 1] < 1.12) & (np.abs(place[ring][:, 0]) < .3)].astype(float)
    ring = np.c_[np.arctan2(ring[:, 0], ring[:, 2]), ring[:, 1], np.hypot(ring[:, 0], ring[:, 2])]  # 从背后数起的方位、高度、离身体中线多远
    rows = np.arange(.60, 1.09, .03)
    for name, room in (("Bottoms_01", .014), ("Body_00_SKIN", .020)):
        inner = parts(model, name)[0]
        spot = np.unique(model.rows(inner["indices"]))
        there = model.rows(inner["attributes"]["POSITION"])
        for side in (1, -1):
            half = cloth[cloth[:, 0] * side > .01]
            edge = np.array([(half[np.abs(half[:, 1] - y) < .035][:, 0] * side).min() for y in rows])
            pick = spot[(there[spot, 0] * side > .03) & (there[spot, 2] < 0) & (there[spot, 1] > .62) & (there[spot, 1] < 1.06)]
            top = griddata(half[:, :2], half[:, 2], there[pick, :2].astype(float), method="linear")
            over = np.nan_to_num(top + room - there[pick, 2], nan=0).clip(0, .05)
            hidden = smooth(there[pick, 0] * side - np.interp(there[pick, 1], rows, edge), .002, .018) * smooth(there[pick, 1], 1.06, 1.0)
            there[pick, 2] += (over * hidden).astype(there.dtype)
        # 两侧和后片没有开口，整片都盖着
        pick = spot[(there[spot, 1] > .56) & (there[spot, 1] < 1.06) & (np.abs(there[spot, 0]) < .25)]
        x, y, z = there[pick].astype(float).T
        turn, far = np.arctan2(x, z), np.hypot(x, z)
        top = griddata(ring[:, :2], ring[:, 2], np.c_[turn, y], method="linear")
        over = np.nan_to_num(far - top + room + .004 + .014 * smooth(y, .80, .88), nan=0).clip(0, .08) * smooth(y, 1.06, .98) * smooth(np.abs(turn), 2.3, 1.9)
        keep = 1 - over / np.maximum(far, 1e-6)
        there[pick, 0], there[pick, 2] = x * keep, z * keep


def dress(model: Model, donor: Model, index: int, other: int) -> None:
    """材质和贴图从 donor 搬过来，放在 index 这个位置"""
    g, d = model.gltf, donor.gltf
    moved = {}

    def texture(t: int) -> int:
        if t not in moved:
            image = d["textures"][t]["source"]
            view = d["bufferViews"][d["images"][image]["bufferView"]]
            start = view.get("byteOffset", 0)
            g["images"].append(d["images"][image] | {"bufferView": model.append(bytes(donor.binary[start:start + view["byteLength"]]))})
            g["textures"].append({"sampler": 0, "source": len(g["images"]) - 1})
            moved[t] = len(g["textures"]) - 1
        return moved[t]

    material = copy.deepcopy(d["materials"][other])
    for holder, key in ((material.get("pbrMetallicRoughness", {}), "baseColorTexture"), (material, "normalTexture"), (material, "emissiveTexture")):
        if key in holder:
            holder[key]["index"] = texture(holder[key]["index"])
    look = copy.deepcopy(d["extensions"]["VRM"]["materialProperties"][other])
    look["textureProperties"] = {k: texture(v) for k, v in look["textureProperties"].items()}
    material["name"] = look["name"] = g["materials"][index]["name"]
    g["materials"][index], g["extensions"]["VRM"]["materialProperties"][index] = material, look


def trim(model: Model, name: str) -> None:
    """整块都透明的布去掉，不白画"""
    part = parts(model, name)[0]
    source = model.gltf["textures"][model.gltf["materials"][part["material"]]["pbrMetallicRoughness"]["baseColorTexture"]["index"]]["source"]
    alpha = np.asarray(read_image(model, source).convert("RGBA").getchannel("A"))
    n = len(alpha)
    data = {k: model.rows(v).copy() for k, v in part["attributes"].items()}
    tri = model.rows(part["indices"]).reshape(-1, 3).astype(int)
    uv = data["TEXCOORD_0"][tri] % 1.0001 * (n - 1)
    seen = np.zeros(len(tri), bool)
    for a in np.linspace(0, 1, 7):
        for b in np.linspace(0, 1 - a, 7):
            p = (uv[:, 0] * a + uv[:, 1] * b + uv[:, 2] * (1 - a - b)).round().astype(int)
            seen |= alpha[p[:, 1], p[:, 0]] > 8
    pack(model, part, tri[seen], data)


def prune(model: Model) -> None:
    """没有材质在用的贴图、没有网格在用的数据，从清单里去掉"""
    g = model.gltf
    used = {}
    for m in g["materials"]:
        for holder, key in ((m.get("pbrMetallicRoughness", {}), "baseColorTexture"), (m, "normalTexture"), (m, "emissiveTexture")):
            if key in holder:
                holder[key]["index"] = used.setdefault(holder[key]["index"], len(used))
    for p in g["extensions"]["VRM"]["materialProperties"]:
        p["textureProperties"] = {k: used.setdefault(v, len(used)) for k, v in p["textureProperties"].items()}
    meta = g["extensions"]["VRM"]["meta"]
    if meta.get("texture") is not None:
        meta["texture"] = used.setdefault(meta["texture"], len(used))
    g["textures"] = [g["textures"][i] for i in used]
    images = {}
    for t in g["textures"]:
        t["source"] = images.setdefault(t["source"], len(images))
    g["images"] = [g["images"][i] for i in images]
    rows = {}
    keep = lambda i: rows.setdefault(i, len(rows))  # noqa: E731
    for mesh in g["meshes"]:
        for i, p in enumerate(mesh["primitives"]):
            p["indices"] = keep(p["indices"])
            p["attributes"] = {k: keep(v) for k, v in p["attributes"].items()}
            if "targets" in p:
                p["targets"] = [{k: keep(v) for k, v in t.items()} for t in p["targets"]]
    for s in g["skins"]:
        s["inverseBindMatrices"] = keep(s["inverseBindMatrices"])
    g["accessors"] = [g["accessors"][i] for i in rows]


def picture(a: np.ndarray, alpha=None) -> Image.Image:
    out = Image.fromarray(np.nan_to_num(a).clip(0, 255).astype("uint8"))
    if alpha is not None:
        out = out.convert("RGBA")
        out.putalpha(alpha if isinstance(alpha, Image.Image) else Image.fromarray((np.nan_to_num(alpha).clip(0, 1) * 255).astype("uint8")))
    return out


def smooth(x, a, b):
    return np.clip((x - a) / (b - a), 0, 1)


def skin_tone(old: Image.Image, target, soft: float) -> Image.Image:
    """小麦色换成白皙：以脸颊中间的颜色为准整体换掉，阴影和腮红留着但浅一些"""
    a = np.asarray(old.convert("RGBA"), float).copy()
    middle = np.median(a[int(len(a) * .3):int(len(a) * .7), int(len(a) * .35):int(len(a) * .65), :3].reshape(-1, 3), 0)
    a[..., :3] = np.array(target) * (a[..., :3] / middle).clip(.02, 1.15) ** soft
    return Image.fromarray(a.clip(0, 255).astype("uint8"))


def tone(a: np.ndarray, light) -> np.ndarray:
    return a * np.nan_to_num(np.asarray(light, float), nan=1.0)[..., None]


def paint(a: np.ndarray, blank: Image.Image, depth: float, alpha=None) -> Image.Image:
    """按模板画好的褶子、缝线加深；它的影子发蓝，先去掉颜色。透明的地方照旧透明"""
    old = blank.convert("RGBA").resize((a.shape[1], a.shape[0]), Image.LANCZOS)
    out = dye(picture(a), old.convert("L"), depth).convert("RGBA")
    keep = np.asarray(old.getchannel("A"), float) / 255
    out.putalpha(Image.fromarray((np.nan_to_num(keep if alpha is None else keep * alpha).clip(0, 1) * 255).astype("uint8")))
    return out


def plain(n: int, color) -> np.ndarray:
    a = np.zeros((n, n, 3))
    a[:] = color
    return a


def neckline(place: np.ndarray) -> np.ndarray:
    """离 V 领的边有多远（米），正的在衣服上"""
    x, y, z = np.abs(place[..., 0]), place[..., 1], place[..., 2]
    x = np.sqrt(x * x + .004 ** 2)
    return np.minimum(np.where(z < .035, (NECK + x * SLOPE - y) / np.hypot(1, SLOPE), .2), 1.350 - y)  # 后领不高过大衣领子


def seam(blank: Image.Image, place: np.ndarray) -> Image.Image:
    """模板在袖子和袖窿的缝边上留了一圈亮边，抬手时腋下会拉出一道白印子：缝边一圈换成布里面的明暗"""
    n = len(place)
    a = np.asarray(blank.convert("RGBA").resize((n, n), Image.LANCZOS)).copy()
    on = ~np.isnan(place[..., 0])
    on[422:426] = False  # 袖子和衣身在贴图上挨着，中间断开
    near = distance_transform_edt(~(distance_transform_edt(on) > 26), return_distances=False, return_indices=True)
    where = np.zeros((n, n), bool)
    for x0, x1, y0, y1 in ((0, 830, 280, 424), (640, 790, 424, 800)):  # 袖底和袖山下半截、袖窿；左右对称
        where[y0:y1, x0:x1] = where[y0:y1, n - x1:n - x0] = True
    a[..., :3] = np.where(where[..., None], a[near[0], near[1], :3], a[..., :3])
    return Image.fromarray(a)


def coat(place: np.ndarray, crease: np.ndarray):
    """羊绒长大衣：翻领、门襟、口袋的线是模板的，这里加呢子的颗粒、牛角扣、袖扣"""
    x, y, z = place[..., 0], place[..., 1], place[..., 2]

    def go(blank: Image.Image) -> Image.Image:
        n = len(x)
        a = plain(n, LOOKS[STYLE][0])
        a = tone(a, 1 + .010 * weave(n, "wool"))
        a += grain(n, 14, 9)[..., None] * (1.0, .8, .5)
        a = tone(a, 1 + .06 * crease)
        front = (z < 0) & (np.abs(x) < .15)
        spots = [(front, x, y, (sx, by)) for sx in (-.078, .078) for by in (1.105, 1.010)]  # 双排四粒
        spots += [((np.abs(x) > .4) & (z > .02), np.abs(x), y, (ax, 1.327)) for ax in (.520, .537, .554)]
        for where, u, v, (cu, cv) in spots:
            r = np.where(where, np.hypot(u - cu, v - cv), 9)
            size = .0085 if where is front else .0050
            a = tone(a, 1 - .30 * np.exp(-((r - size) / .0022) ** 2))
            disc = np.array((72, 48, 36)) * (1.15 - .35 * r / size + .35 * np.exp(-((v - cv - size * .45) / (size * .3)) ** 2))[..., None]
            a = np.where((r < size)[..., None], disc, a)
            a[(r < size) & (np.hypot(np.abs(u - cu) - size * .22, np.abs(v - cv) - size * .22) < size * .13)] = (28, 18, 14)
        return paint(a, seam(blank, place), 3.0)
    return go


def knit(place: np.ndarray):
    """细坑条 V 领针织衫，下摆塞进腰带"""
    x, y, z = place[..., 0], place[..., 1], place[..., 2]
    away = neckline(place)

    def go(blank: Image.Image) -> Image.Image:
        n = len(x)
        a = tone(plain(n, LOOKS[STYLE][2]), .80 + .30 * ribs(place))
        band = away < .0085  # 领口的罗纹边
        a = np.where(band[..., None], np.array(LOOKS[STYLE][2]) * 1.12, a)
        a = tone(a, 1 - .45 * np.exp(-((away - .0095) / .0012) ** 2))
        alpha = np.clip(away / .0009 + .5, 0, 1) * (y > BELT - .012) * (np.abs(x) < .105)  # 袖子、肩头在大衣里看不见，抬手时反而会顶出来
        return paint(a, blank, 1.4, alpha)
    return go


def ribs(place: np.ndarray) -> np.ndarray:
    turn = np.nan_to_num(np.arctan2(place[..., 0], -place[..., 2] + .02))
    return np.clip(.5 + .75 * np.cos(turn * 84), 0, 1)


def trousers(place: np.ndarray):
    """高腰锥形西裤：裤线、插袋是模板的；细皮带，金色方扣"""
    y = place[..., 1]

    def go(blank: Image.Image) -> Image.Image:
        n = len(y)
        a = plain(n, LOOKS[STYLE][3])
        v, u = np.mgrid[0:n, 0:n] / n
        a = tone(a, 1 + .008 * grain(n, 1.0, 5))
        old = np.asarray(blank.convert("L").resize((n, n), Image.LANCZOS), float) / 255
        a[v < .050] = INK  # 裤腰里子
        strap = (v > .044) & (v < .090)  # 贴图从裤腰往下排，腰带就在这一条
        a[strap] = (34, 28, 30)
        a = np.where((strap & (np.abs(v - .060) < .004))[..., None], a * 1.9, a)
        buckle = (u > .455) & (u < .545) & (v > .038) & (v < .104)
        a = np.where(buckle[..., None], np.array(GOLD) * (.80 + .5 * old)[..., None], a)
        return paint(a, blank, 2.2)
    return go


def jewel(a: np.ndarray, place: np.ndarray) -> None:
    """锁骨上一条细金链，中间坠一颗小珠"""
    x, y, z = place[..., 0], place[..., 1], place[..., 2]
    front = z < .03
    line = y - (NECK + .048 + 5.2 * x * x + 60 * x ** 4)
    slope = np.hypot(1, 10.4 * x + 240 * x ** 3)
    d = np.where(front & (y < 1.42), np.abs(line) / slope, 9)
    a *= (1 - .22 * np.nan_to_num(np.exp(-((np.where(front, line, 9) / slope + .0016) / .0014) ** 2)))[..., None]
    beads = .82 + .30 * np.nan_to_num(np.sin(x * 2 * np.pi / .0026))
    hit = np.nan_to_num(np.clip((.0010 - d) / .0005 + .5, 0, 1))[..., None]
    a += (np.array(GOLD) * beads[..., None] - a) * hit
    r = np.where(front, np.hypot(x, y - NECK - .0445), 9)
    drop = np.nan_to_num(np.clip((.0036 - r) / .0006 + .5, 0, 1))[..., None]
    shine = 1.0 + .35 * np.nan_to_num(np.exp(-(np.hypot(x + .001, y - NECK - .0457) / .0011) ** 2))
    a += (np.array(GOLD) * shine[..., None] - a) * drop


def taper(model: Model) -> None:
    """VRoid 的西裤裤筒有腿的三倍宽，坐下时两条裤腿会叠在一起：照着腿的中心线收成合身的锥形，裤脚停在脚踝，露出短靴"""
    g = model.gltf
    mesh = next(i for i, m in enumerate(g["meshes"]) if m["name"].startswith("Body"))
    bones = [g["nodes"][j]["name"] for j in g["skins"][next(n["skin"] for n in g["nodes"] if n.get("mesh") == mesh)]["joints"]]
    turn = np.array([1 if "_R_" in b else -1 if "_L_" in b else 0 for b in bones])  # 右腿在 +x
    part = parts(model, "Bottoms_01")[0]
    used = np.unique(model.rows(part["indices"]))
    place = model.rows(part["attributes"]["POSITION"])
    p = place[used].astype(float)
    side = (turn[model.rows(part["attributes"]["JOINTS_0"])[used]] * model.rows(part["attributes"]["WEIGHTS_0"])[used]).sum(1)
    skin = parts(model, "Body_00_SKIN")[0]
    leg = model.rows(skin["attributes"]["POSITION"])[np.unique(model.rows(skin["indices"]))].astype(float)
    hem = p[:, 1].min()
    level = np.arange(hem, .84, .03)
    # 从裤脚到大腿根：左右半宽、前后半宽
    wide = np.interp(level, [.12, .34, .56, .72, .82], [.047, .050, .053, .064, .074])
    deep = np.interp(level, [.12, .34, .56, .72, .82], [.062, .057, .060, .074, .088])
    for s in (1, -1):
        mine = (side * s > .02) & (p[:, 1] < .84)
        q = p[mine]
        mid, half, core = [], [], []
        for y in level:
            ring = q[np.abs(q[:, 1] - y) < .045]
            low, high = ring[:, [0, 2]].min(0), ring[:, [0, 2]].max(0)
            mid.append((low + high) / 2), half.append((high - low) / 2)
            bare = leg[(np.abs(leg[:, 1] - max(y, .20)) < .03) & (leg[:, 0] * s > .02) & (np.abs(leg[:, 0]) < .2)]
            core.append((bare[:, [0, 2]].min(0) + bare[:, [0, 2]].max(0)) / 2)
        mid, half, core = (np.array(v) for v in (mid, half, core))
        at = lambda table: np.interp(q[:, 1], level, table)
        t = smooth(q[:, 1], .82, .66)
        t = t * t * (3 - 2 * t)
        new = q.copy()
        for axis, k, size in ((0, 0, wide), (2, 1, deep)):
            new[:, axis] = at(core[:, k]) + (q[:, axis] - at(mid[:, k])) / at(half[:, k]) * at(size)
        q = q + (new - q) * t[:, None]
        q[:, 1] = np.where(q[:, 1] < .40, .40 - (.40 - q[:, 1]) * (.40 - .115) / (.40 - hem), q[:, 1])
        p[mine] = q
    place[used] = p.astype(place.dtype)


def main() -> None:
    global STYLE
    STYLE = sys.argv[4] if len(sys.argv) > 4 else STYLE
    source, donor, target = (Path(p) for p in sys.argv[1:4])
    model, other = Model(source), Model(donor)
    look = {k: other.gltf["extensions"]["VRM"]["materialProperties"][other.material(k)] for k in ("Face_00_SKIN", "Body_00_SKIN")}
    skin = np.median(np.asarray(read_image(other, other.gltf["textures"][look["Face_00_SKIN"]["textureProperties"]["_MainTex"]]["source"])
                                .convert("RGB").resize((512, 512)), float)[150:350, 180:330].reshape(-1, 3), 0)
    lift(model, HEEL)
    graft(model, other)
    cuff(model, "Tops_01", .031, .041, .16, .02)  # 袖口收窄一点，不像喇叭筒

    # 裤子里的腿、大衣里的身子往里收，坐下、抬手时不顶出来
    shrink(model, ("Body_00_SKIN",), .012, lambda p: smooth(p[:, 1], .10, .16) * smooth(p[:, 1], 1.10, 1.05) * (np.abs(p[:, 0]) < .25))
    feet(model, ("Body_00_SKIN",))

    def under(p: np.ndarray) -> np.ndarray:
        return (np.clip((p[:, 1] - 1.05) / .05, 0, 1) * np.clip((1.385 - p[:, 1]) / .05, 0, 1)
                * np.where(p[:, 2] > .02, 1, np.clip((np.abs(p[:, 0]) - .03) / .04, 0, 1)) * (np.abs(p[:, 0]) < .22))
    shrink(model, ("Onepiece_00",), .010, under)
    shrink(model, ("Body_00_SKIN",), .015, under)
    shrink(model, ("Bottoms_01",), .012, lambda p: smooth(p[:, 1], .84, .92) * smooth(p[:, 2], .0, .04))  # 裤子后腰不从大衣背后顶出来
    taper(model)
    shrink(model, ("Shoes_01",), .014, lambda p: smooth(p[:, 1], .118, .15))  # 藏在裤脚里的靴筒收细，不从裤脚前面顶出来
    drape(model)

    body = chart(model, "Body_00_SKIN", 2048)

    def bare(old: Image.Image) -> Image.Image:
        """皮肤只留脸、脖子、领口和手，别处涂成盖着它的衣服的颜色"""
        a = np.asarray(old.convert("RGB").resize((2048, 2048), Image.LANCZOS), float).copy()
        x, y = np.abs(body[..., 0]), body[..., 1]
        jewel(a, body)
        coat_, lining, inner, legs = LOOKS[STYLE]
        a[(neckline(body) > .004) & (x < .16)] = inner
        a[(x > .075) & (x < .16) & (y > 1.12) & (y < 1.40)] = coat_
        a[(x >= .16) & (x < .52)] = lining
        a[(y < 1.03) & (x < .3)] = legs
        a[(y < .16) & (x < .3)] = INK
        return picture(a)

    def calm(old: Image.Image) -> Image.Image:  # 眼睛还是绿的，只是不那么像荧光
        a = np.asarray(old.convert("RGBA"), float).copy()
        a[..., :3] = a[..., :3] @ np.array([[.80, .10, .06], [.10, .74, .26], [.0, .0, .80]]).T * np.array([.86, .90, 1.0])
        return Image.fromarray(a.clip(0, 255).astype("uint8"))

    repaint(model, {"EyeIris": calm, "Body_00_SKIN": bare, "Face_00_SKIN": lambda old: skin_tone(old, skin, .62)})
    face = model.gltf["extensions"]["VRM"]["materialProperties"][model.material("Face_00_SKIN")]
    face["vectorProperties"] |= {k: look["Face_00_SKIN"]["vectorProperties"][k] for k in ("_ShadeColor", "_OutlineColor", "_Color")}
    face["floatProperties"] |= {k: look["Face_00_SKIN"]["floatProperties"][k] for k in ("_ShadeToony", "_ShadeShift")}

    cloth, inner, legs = (chart(model, k, 2048) for k in ("Tops_01", "Onepiece_00", "Bottoms_01"))
    crease = folds(model, cloth, 1.35)
    repaint(model, {"Tops_01": coat(cloth, crease), "Onepiece_00": knit(inner), "Bottoms_01": trousers(legs),
                    "Shoes_01": lambda old: paint(plain(1024, INK), old, 1.3)})
    for name in ("Tops_01", "Bottoms_01", "Onepiece_00"):
        trim(model, name)

    dark = sum(LOOKS[STYLE][3]) < 300
    enrich(model, "Tops_01", weave(2048, "wool"), crease, tint=.006, fold=.02, dark=.3, relief=.16, soft=.5, shade=(.80, .72, .72))
    enrich(model, "Onepiece_00", ribs(inner) * 2 - 1, 0, tint=.02, relief=.30, soft=.6, shade=(.72, .68, .74))
    enrich(model, "Bottoms_01", weave(2048, "twill"), 0, tint=.02 if dark else .008, dark=1.2 if dark else .2, relief=.22 if dark else .12, soft=.5, shade=(.70, .67, .74) if dark else (.80, .77, .82))
    fabric(model, "Shoes_01", None, sheen((255, 250, 250), (-.35, .62, .16, .13, .55), (.5, .35, .10, .30, .22)), soft=.6)
    for item in model.gltf["extensions"]["VRM"]["materialProperties"]:  # 衣服的轮廓光太白，像描了一道白线
        if "_CLOTH" in item["name"]:
            item["vectorProperties"]["_RimColor"] = [0, 0, 0, 1]  # 有轮廓光的话，抬手时腋下会亮出一圈印子
    outline(model, "Tops_01", .06, tuple(c / 255 * .42 for c in LOOKS[STYLE][0]))
    for name in ("Onepiece_00", "Shoes_01"):
        outline(model, name, .05, (.09, .07, .08))
    outline(model, "Bottoms_01", .06, (.09, .08, .10) if dark else (.42, .38, .36))
    for name in ("Body_00_SKIN", "Face_00_SKIN"):
        outline(model, name, .06, (.74, .50, .46))
    prune(model)
    compact(model)
    model.save(target)


if __name__ == "__main__":
    main()
