"""给苏晚换身体和衣服：脸、银发马尾、骨架还是原来的模型，身体、内搭、短裤、开衫、袜子、乐福鞋是自己在 VRoid Studio 里新做的。

    python tool/prepare_suwan.py <苏晚_原件.vrm> <suwan_clothes.vrm> <suwan_shorts.vrm> <xianing.vrm> assets/models/senpai.vrm

VRoid Studio 打不开 VRM，所以不能把她放进去换衣服；两个模型的骨架只差几毫米，就按骨头对位接过来。
原件都在 D:/AIClaude/备份与素材/模型原件/。原来的模型许可写明可以修改，要署名，见 CREDITS.md。
"""
from __future__ import annotations

import copy
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).parent))
from vroid_dress import (Model, cable, chart, compact, dye, enrich, fabric, folds, outline, parts, read_image, repaint, sheen, shrink, weave)  # noqa: E402

IVORY, MIST, DEEP, SHELL = (250, 246, 238), (160, 180, 206), (134, 154, 184), (252, 250, 246)
SHOE, SOCK = (124, 82, 62), (246, 240, 230)
SLEEVE, KNEE = .531, .392  # 袖口到哪（离身体中线），袜子到哪（离地）
WAIST, OPEN = 1.045, .034  # 开衫下摆的高度，前襟敞开的半宽
HEM, RISE = .758, .078  # 裤脚的高度，裤腰往上提多少
PANTS = {"denim": ((74, 92, 124), (150, 160, 182)), "suit": ((74, 76, 88), (48, 50, 60)), "cream": ((243, 238, 228), (196, 186, 172))}  # 布的颜色、线的颜色
STYLE = "denim"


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


def graft(model: Model, donor: Model, pants: Model, shoes: Model) -> None:
    """把 donor 的身体、衣服、pants 的短裤、shoes 的鞋接到 model 上，顶掉原来的"""
    g = model.gltf
    mesh = next(m for m in g["meshes"] if m["name"].startswith("Body"))
    first = mesh["primitives"][0]["attributes"]
    neck = {k: model.rows(first[k]).copy() for k in ("POSITION", "NORMAL", "TEXCOORD_0")}
    ring = np.unique(model.rows(parts(model, "Body_00_SKIN")[0]["indices"]))
    ring = ring[neck["POSITION"][ring, 1] > 1.30]
    swap = {"Body_00_SKIN": (donor, "Body_00_SKIN"), "Tops_01": (donor, "Tops_01"), "Bottoms_01": (pants, "Bottoms_01"),
            "Shoes_01": (shoes, "Shoes_01"), "Onepiece_00": (donor, "Onepiece_00"), "Socks_01": (donor, "Body_00_SKIN")}  # 袜子就是小腿和脚的形状再大一点点
    for name in ("N00_010_01_Onepiece_00_CLOTH", "N00_010_02_Socks_01_CLOTH"):
        g["materials"].append({"name": name})
        g["extensions"]["VRM"]["materialProperties"].append({})
    kept = [p for p in mesh["primitives"] if not any(k in g["materials"][p["material"]]["name"] for k in swap)]
    for part in kept:
        data = {k: model.rows(v).copy() for k, v in part["attributes"].items()}
        pack(model, part, model.rows(part["indices"]).reshape(-1, 3).astype(int), data)
    fresh = []
    for mine, (giver, theirs) in swap.items():
        shift, table = link(model, giver)
        part = parts(giver, theirs)[0]
        data = {k: giver.rows(v).copy() for k, v in part["attributes"].items()}
        tri = giver.rows(part["indices"]).reshape(-1, 3).astype(int)
        w = data["WEIGHTS_0"] / np.maximum(data["WEIGHTS_0"].sum(1, keepdims=True), 1e-9)
        data["POSITION"] = data["POSITION"] + (shift[data["JOINTS_0"]] * w[..., None]).sum(1)
        if mine == "Body_00_SKIN":  # 脖子和头皮用原来的形状，和脸接得上
            for i in np.unique(tri)[data["POSITION"][np.unique(tri), 1] > 1.325]:
                near = np.abs(neck["TEXCOORD_0"][ring] - data["TEXCOORD_0"][i]).sum(1)
                k = near.argmin()
                if near[k] < 2e-3:
                    t = np.clip((data["POSITION"][i, 1] - 1.325) / .03, 0, 1)
                    for key in ("POSITION", "NORMAL"):
                        data[key][i] = data[key][i] * (1 - t) + neck[key][ring[k]] * t
        data["JOINTS_0"] = table[data["JOINTS_0"]]
        index = model.material(mine)
        fresh.append((index, tri, data))
        dress(model, giver, index, giver.material(theirs))
    mesh["primitives"] = kept
    for index, tri, data in fresh:
        part = {"mode": 4, "material": index}
        pack(model, part, tri, data)
        mesh["primitives"].append(part)

    springs = g["extensions"]["VRM"]["secondaryAnimation"]
    springs["boneGroups"] = [b for b in springs["boneGroups"] if not b.get("comment", "").startswith(("Skirt", "Hood"))]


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


def cut(model: Model, name: str, depth, lip) -> None:
    """把布沿 depth(位置)=0 齐齐裁断（负的一边不要），断口往里收一圈边。只在贴图上挖掉的话，断口是锯齿，还能看见空心的袖筒"""
    part = parts(model, name)[0]
    data = {k: model.rows(v).copy() for k, v in part["attributes"].items()}
    data["WEIGHTS_0"] = data["WEIGHTS_0"].astype(float)
    tri = model.rows(part["indices"]).reshape(-1, 3).astype(int)
    d = depth(data["POSITION"])
    extra, made, out, rim = {k: [] for k in data}, {}, [], []
    count = len(d)

    def middle(i: int, j: int) -> int:
        i, j = min(i, j), max(i, j)
        if (i, j) not in made:
            t = d[i] / (d[i] - d[j])
            for k in ("POSITION", "NORMAL", "TEXCOORD_0"):
                extra[k].append(data[k][i] * (1 - t) + data[k][j] * t)
            mix = {}
            for a, f in ((i, 1 - t), (j, t)):
                for b, w in zip(data["JOINTS_0"][a], data["WEIGHTS_0"][a]):
                    mix[int(b)] = mix.get(int(b), 0) + float(w) * f
            top = sorted(mix.items(), key=lambda e: -e[1])[:4]
            top += [(0, 0.)] * (4 - len(top))
            total = sum(w for _, w in top)
            extra["JOINTS_0"].append([b for b, _ in top])
            extra["WEIGHTS_0"].append([w / total for _, w in top])
            made[i, j] = count + len(made)
        return made[i, j]
    for t in tri:
        keep = [d[i] >= 0 for i in t]
        if all(keep):
            out.append(tuple(t))
        elif any(keep):
            ring, edge = [], []
            for a in range(3):
                i, j = t[a], t[(a + 1) % 3]
                if d[i] >= 0:
                    ring.append(i)
                if (d[i] >= 0) != (d[j] >= 0):
                    m = middle(i, j)
                    ring.append(m)
                    edge.append(m)
            out += [(ring[0], ring[k], ring[k + 1]) for k in range(1, len(ring) - 1)]
            a = ring.index(edge[0])
            rim.append((edge[0], edge[1]) if ring[(a + 1) % len(ring)] == edge[1] else (edge[1], edge[0]))
    # 收边：断口的每个点往里挪一点，和原来的断口连成一圈
    inner = {}
    for i in sorted({i for e in rim for i in e}):
        row = {k: extra[k][i - count] for k in extra}
        inner[i] = count + len(extra["POSITION"])
        place, normal = lip(np.array(row["POSITION"]))
        for k in extra:
            extra[k].append({"POSITION": place, "NORMAL": normal}.get(k, row[k]))
    for i, j in rim:
        out += [(j, i, inner[i]), (j, inner[i], inner[j])]
    data = {k: np.concatenate([data[k], np.array(extra[k], data[k].dtype).reshape(-1, data[k].shape[1])]) if extra[k] else data[k] for k in data}
    pack(model, part, np.array(out), data)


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


def swell(model: Model, name: str, depth) -> None:
    part = parts(model, name)[0]
    place, normal = model.rows(part["attributes"]["POSITION"]), model.rows(part["attributes"]["NORMAL"])
    place += normal * depth(place.copy())[:, None]


def picture(a: np.ndarray, alpha=None) -> Image.Image:
    out = Image.fromarray(np.nan_to_num(a).clip(0, 255).astype("uint8"))
    if alpha is not None:
        out = out.convert("RGBA")
        out.putalpha(alpha if isinstance(alpha, Image.Image) else Image.fromarray((np.nan_to_num(alpha).clip(0, 1) * 255).astype("uint8")))
    return out


def smooth(x, a, b):
    return np.clip((x - a) / (b - a), 0, 1)


def cardigan(place: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """雾蓝短开衫：长袖，圆领敞开，领口、门襟、下摆、袖口是深一点的罗纹边，左边一排贝壳扣"""
    x, y, z = place[..., 0], place[..., 1], place[..., 2]
    ax = np.abs(x)
    front = (z < .01) & (ax < .12)
    # 前襟的边线：胸口往上慢慢敞开到脖子两侧，下面几乎是直的
    edge = OPEN + .030 * smooth(y, 1.17, 1.30) ** 1.6 + .006 * smooth(y, 1.15, WAIST)
    round_ = .022 * (1 - smooth(y, WAIST, WAIST + .03)) ** 2  # 下摆的角磨圆
    gap = np.where(front, ax - edge - round_, .2)
    collar = np.where(y > 1.24, np.hypot(ax / 1.12, (z - .036) / 1.0) - .056, .2)  # 领口绕着脖子一圈
    body = np.minimum(np.minimum(gap, collar), np.minimum(y - WAIST, 1.36 - y))
    arm = SLEEVE - ax
    inside = np.where(ax > .14, y - 1.12, body)
    alpha = np.clip(inside / .0012 + .5, 0, 1)
    band = np.where(ax > .14, arm < .034, (gap < .013) | (collar < .012) | (y - WAIST < .026))
    a = np.zeros((*x.shape, 3))
    a[:] = MIST
    a[band] = DEEP
    line = np.where(ax > .14, np.abs(arm - .034), np.minimum(np.abs(gap - .013), np.where(gap > .013, np.abs(y - WAIST - .026), 1)))
    a *= (1 - .16 * np.exp(-(line / .0013) ** 2))[..., None]
    for k in range(5):
        by = WAIST + .014 + k * .036
        near = np.hypot(x + (OPEN + .0065 + .006 * smooth(by, 1.15, WAIST) + .030 * smooth(by, 1.17, 1.30) ** 1.6), y - by)
        hit = front & (near < .0052)
        a = np.where((front & (near < .0066))[..., None], a * .78, a)
        a[hit] = SHELL
        a[front & (np.abs(near - .0040) < .0006)] = (214, 208, 204)
        for s in (-1, 1):
            a[front & (np.hypot(x + (OPEN + .0065 + .006 * smooth(by, 1.15, WAIST) + .030 * smooth(by, 1.17, 1.30) ** 1.6) + s * .0013, y - by) < .0007)] = (150, 146, 150)
    return a, alpha, band


def high_waist(model: Model) -> None:
    """模板的裤腰在胯上，提到真正的腰上、收到贴身；腰这一圈跟着身体弯，不跟着胯"""
    body, part = parts(model, "Body_00_SKIN")[0]["attributes"], parts(model, "Bottoms_01")[0]["attributes"]
    skin, place = model.rows(body["POSITION"]), model.rows(part["POSITION"])
    up = smooth(place[:, 1], .945, 1.0)
    place[:, 1] += RISE * up
    place[:, 0] *= 1 - .16 * up
    place[:, 2] += up * (np.interp(place[:, 2], [-.114, .047], [-.120, .038]) - place[:, 2])
    for i in np.flatnonzero(up > .3):
        k = np.linalg.norm(skin - place[i], axis=1).argmin()
        for key in ("JOINTS_0", "WEIGHTS_0"):
            model.rows(part[key])[i] = model.rows(body[key])[k]
    # 裤脚松一点，不箍着腿；两腿之间不加，免得互相穿
    normal = model.rows(part["NORMAL"]).copy()
    _, same = np.unique(place.round(4), axis=0, return_inverse=True)  # 裤线两边的点叠在一起、朝向不同，得一起动，不然裂开
    total = np.zeros((same.max() + 1, 3))
    np.add.at(total, same.reshape(-1), normal)
    normal = total[same.reshape(-1)]
    normal /= np.maximum(np.linalg.norm(normal, axis=1, keepdims=True), 1e-9)
    inner = np.clip(-normal[:, 0] * np.sign(place[:, 0]), 0, 1)
    place += normal * (.010 * smooth(place[:, 1], .87, HEM) * (1 - .8 * inner))[:, None]


def shorts(place: np.ndarray, normal: np.ndarray, old: Image.Image) -> Image.Image:
    """VRoid 自带的短裤模板：布的明暗、褶子用它画好的，染上颜色，加腰头、门襟、插袋、裤脚的缝线"""
    n = len(place)
    x, y = place[..., 0], place[..., 1]
    ax, front = np.abs(x), normal[..., 2] < 0
    cloth, thread = (np.array(c, float) for c in PANTS[STYLE])
    base = old.convert("RGBA").resize((n, n), Image.LANCZOS)
    a = np.asarray(dye(Image.new("RGB", (n, n), tuple(int(c) for c in cloth)), base, 2.2), float).copy()
    v = np.arange(n)[:, None] / n * np.ones((1, n))  # 贴图从裤腰往下排，腰头按它量，前后一样宽
    belt = np.nanmedian(np.where(front & (np.abs(v - .064) < .001), y, np.nan))

    def line(d, w, k, where=True):
        a[:] += (thread - a) * np.nan_to_num(k * np.exp(-(np.where(where, d, 9) / w) ** 2))[..., None]
    line((v - .064) * 2.6, .0014, .7)
    line(x, .0008, .5, front & (y > belt - .110) & (v > .064))
    pocket = front & (v > .064) & (ax > .05)
    line(np.hypot(ax - .128, y - belt) - .058, .0009, .7, pocket)
    hem = HEM + .008 * smooth(ax, .07, .15)
    cuff = y - hem < .024
    if STYLE == "denim":  # 翻边露出浅一点的里子
        a[cuff] = a[cuff] * .55 + np.array((150, 164, 188)) * .45
    line(y - hem - .024, .0011, .8 if STYLE != "denim" else 0)
    a *= (1 - .30 * np.nan_to_num(np.exp(-(np.clip(y - hem - .024, 0, 1) / .003) ** 2)) * (y - hem >= .024))[..., None]
    if STYLE == "denim":
        line(np.hypot(ax - .128, y - belt) - .062, .0006, .5, pocket)
        line((v - .0615) * 2.6, .0010, .4)
        line(x - .019 - .5 * np.clip(belt - .085 - y, 0, .03), .0007, .45, front & (y > belt - .105) & (v > .064))
    spot = front & (np.hypot(x, y - belt - .013) < .0062)
    a[spot] = (190, 160, 112) if STYLE == "denim" else cloth * .62
    flap = (v < .13) & (np.asarray(base.getchannel("A")) < 128)  # 模板里透明的门襟垫片，照旧不显示
    return picture(a, np.clip((y - hem) / .0012 + .5, 0, 1) * ~flap)


def ribbing(place: np.ndarray) -> np.ndarray:
    """内搭胸前的坑条"""
    x, y = place[..., 0], place[..., 1]
    return np.exp(-((np.abs(x) % .011 - .0055) / .0009) ** 2) * (np.abs(x) < .05) * smooth(y, 1.02, 1.03) * smooth(y, 1.325, 1.31)


def shirt(place: np.ndarray, blank: Image.Image) -> Image.Image:
    """米白坑条内搭：用连衣裙的上身，裙摆和腰带不要"""
    n = len(place)
    x, y = place[..., 0], place[..., 1]
    a = np.zeros((n, n, 3))
    a[:] = IVORY
    pleat = ribbing(place)
    a *= (1 - .07 * np.nan_to_num(pleat))[..., None]
    alpha = np.asarray(blank.convert("RGBA").getchannel("A")).copy()
    v, u = np.mgrid[0:n, 0:n] / n
    alpha[(v > .505) | (v < .250) & (np.abs(u - .5) < .18)] = 0
    return picture(np.asarray(dye(picture(a), blank, 1.5)), Image.fromarray(alpha))


def skin_tone(old: Image.Image, target, soft: float) -> Image.Image:
    """小麦色换成白皙：以脸颊中间的颜色为准整体换掉，阴影和腮红留着但浅一些"""
    a = np.asarray(old.convert("RGBA"), float).copy()
    middle = np.median(a[int(len(a) * .3):int(len(a) * .7), int(len(a) * .35):int(len(a) * .65), :3].reshape(-1, 3), 0)
    a[..., :3] = np.array(target) * (a[..., :3] / middle).clip(.02, 1.15) ** soft
    return Image.fromarray(a.clip(0, 255).astype("uint8"))


def main() -> None:
    global STYLE
    STYLE = sys.argv[6] if len(sys.argv) > 6 else STYLE
    source, donor, pants, shoes, target = (Path(p) for p in sys.argv[1:6])
    model, other = Model(source), Model(donor)
    look = {k: other.gltf["extensions"]["VRM"]["materialProperties"][other.material(k)] for k in ("Face_00_SKIN", "Body_00_SKIN")}
    tone = np.median(np.asarray(read_image(other, other.gltf["textures"][look["Face_00_SKIN"]["textureProperties"]["_MainTex"]]["source"])
                                .convert("RGB").resize((512, 512)), float)[150:350, 180:330].reshape(-1, 3), 0)
    graft(model, other, Model(pants), Model(shoes))

    # 短裤里的腿和腰往里收，坐下时不顶出来
    shrink(model, ("Body_00_SKIN",), .012, lambda p: smooth(p[:, 1], HEM + .01, HEM + .06) * smooth(p[:, 1], 1.06, 1.02) * (np.abs(p[:, 0]) < .25))

    # 袜子：比腿大一点点；里面的腿收一点，不顶出来
    shrink(model, ("Body_00_SKIN",), .005, lambda p: smooth(p[:, 1], KNEE - .012, KNEE - .035) * (np.abs(p[:, 0]) < .3))
    swell(model, "Socks_01", lambda p: np.full(len(p), .0016))
    legs = model.rows(parts(model, "Body_00_SKIN")[0]["attributes"]["POSITION"])

    def limb(p: np.ndarray, axis: int) -> np.ndarray:  # 这一截胳膊、腿的中心
        near = legs[(np.abs(legs[:, axis] - p[axis]) < .015) & (np.sign(legs[:, 0]) == np.sign(p[0])) & ((np.abs(legs[:, 0]) > .3) == (abs(p[0]) > .3))]
        return (near.min(0) + near.max(0)) / 2

    def tuck_in(axis: int, reach: float, back: float):
        def lip(p: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
            c = limb(p, axis)
            c[axis] = p[axis]
            out = (p - c) / np.linalg.norm(p - c)
            q = p - out * reach
            q[axis] += -np.sign(p[axis]) * back
            n = out * .5
            n[axis] = np.sign(p[axis]) if axis == 0 else 1
            return q, n / np.linalg.norm(n)
        return lip
    cut(model, "Socks_01", lambda p: np.where(np.abs(p[:, 0]) > .3, -1, KNEE - p[:, 1]), tuck_in(1, .004, .002))

    # 身体只留会露出来的皮肤，里面涂成裙子的颜色
    body = chart(model, "Body_00_SKIN", 2048)

    def bare(old: Image.Image) -> Image.Image:
        a = np.asarray(old.convert("RGB").resize((2048, 2048), Image.LANCZOS), float).copy()
        hidden = (body[..., 1] > HEM + .06) & (body[..., 1] < 1.30) & (np.abs(body[..., 0]) < .16)
        a[(body[..., 1] < KNEE - .03) & (np.abs(body[..., 0]) < .3)] = SOCK
        a[hidden] = (np.array(IVORY) * (1 - .07 * np.nan_to_num(ribbing(body)))[..., None])[hidden]
        return picture(a)

    def calm(old: Image.Image) -> Image.Image:  # 眼睛还是绿的，只是不那么像荧光
        a = np.asarray(old.convert("RGBA"), float).copy()
        a[..., :3] = a[..., :3] @ np.array([[.80, .10, .06], [.10, .74, .26], [.0, .0, .80]]).T * np.array([.86, .90, 1.0])
        return Image.fromarray(a.clip(0, 255).astype("uint8"))

    repaint(model, {"EyeIris": calm, "Body_00_SKIN": bare, "Face_00_SKIN": lambda old: skin_tone(old, tone, .62)})
    face = model.gltf["extensions"]["VRM"]["materialProperties"][model.material("Face_00_SKIN")]
    face["vectorProperties"] |= {k: look["Face_00_SKIN"]["vectorProperties"][k] for k in ("_ShadeColor", "_OutlineColor", "_Color")}
    face["floatProperties"] |= {k: look["Face_00_SKIN"]["floatProperties"][k] for k in ("_ShadeToony", "_ShadeShift")}

    # 开衫比身体大一圈：身上 5 毫米，袖子 8 毫米，袖口收回来
    swell(model, "Onepiece_00", lambda p: np.where(np.abs(p[:, 0]) > .14, .008 - .0095 * smooth(np.abs(p[:, 0]), .47, .53), .005))
    cut(model, "Onepiece_00", lambda p: SLEEVE - np.abs(p[:, 0]), tuck_in(0, .009, .003))
    # 裙子上身被开衫盖住的地方往里收，抬手、拍手时不从腋下顶出来
    shrink(model, ("Tops_01", "Body_00_SKIN"), .010, lambda p: smooth(np.abs(p[:, 0]), .045, .075) * (np.abs(p[:, 0]) < .16) * smooth(p[:, 1], 1.06, 1.10) * smooth(p[:, 1], 1.345, 1.325))
    knit = chart(model, "Onepiece_00", 2048)
    high_waist(model)
    color, alpha, band = cardigan(knit)
    leg = chart(model, "Socks_01", 2048)
    turn = np.nan_to_num(np.cos(np.arctan2(leg[..., 2] - .012, np.abs(leg[..., 0]) - .085) * 30))  # 竖坑条
    welt = leg[..., 1] > KNEE - .030  # 袜口的罗纹边
    sock = np.ones((*leg.shape[:2], 3)) * SOCK * (1 - .022 * (1 - turn))[..., None]
    sock *= (1 - .12 * np.nan_to_num(np.exp(-((leg[..., 1] - KNEE + .030) / .0014) ** 2)))[..., None]
    repaint(model, {"Onepiece_00": lambda old: picture(color, alpha),
                    "Bottoms_01": lambda old: shorts(chart(model, "Bottoms_01", 2048), chart(model, "Bottoms_01", 2048, "NORMAL"), old),
                    "Tops_01": lambda old: shirt(chart(model, "Tops_01", 2048), old),
                    "Socks_01": lambda old: picture(sock),
                    "Shoes_01": lambda old: dye(Image.new("RGB", old.size, SHOE), old, 1.4).convert("RGBA")})
    trim(model, "Onepiece_00")
    trim(model, "Bottoms_01")
    trim(model, "Tops_01")

    rib = np.nan_to_num(np.cos(np.where(np.abs(knit[..., 0]) > .14, np.arctan2(knit[..., 1] - 1.281, knit[..., 2] - .025) * 26, knit[..., 0] * 1500)))
    enrich(model, "Onepiece_00", np.where(band, rib, cable(2048, 12, 10)), folds(model, knit, 1.25), tint=.04, fold=.075, relief=.40,
           soft=.5, shade=(.80, .79, .88))
    enrich(model, "Tops_01", np.zeros((2048, 2048)), folds(model, chart(model, "Tops_01", 2048)) * .4, soft=.55, shade=(.86, .82, .85))
    enrich(model, "Bottoms_01", weave(2048, "twill"), np.zeros((2048, 2048)), tint=.05 if STYLE == "denim" else .02, relief=.30, soft=.5, shade=(.78, .76, .84))
    enrich(model, "Socks_01", turn * np.where(welt, 1.5, 1), np.zeros((2048, 2048)), tint=.02, relief=.35, soft=.5, shade=(.86, .80, .80))
    fabric(model, "Shoes_01", None, sheen((255, 248, 240), (-.35, .62, .16, .13, .5), (.5, .35, .10, .30, .2)), soft=.6)
    outline(model, "Onepiece_00", .06, (.32, .36, .46))
    outline(model, "Tops_01", .06, (.52, .46, .44))
    outline(model, "Bottoms_01", .06, (.24, .24, .30))
    outline(model, "Socks_01", .06, (.52, .46, .44))
    outline(model, "Shoes_01", .06, (.36, .26, .22))
    for name in ("Body_00_SKIN", "Face_00_SKIN"):
        outline(model, name, .06, (.74, .50, .46))
    prune(model)
    compact(model)
    model.save(target)


if __name__ == "__main__":
    main()
