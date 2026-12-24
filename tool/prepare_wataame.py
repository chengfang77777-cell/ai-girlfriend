"""把温念用的模型（VRoid Hub「わたあめ」2nd version，作者 wawari w）处理成应用里用的样子。

    python tool/prepare_wataame.py <作者原件.vrm> assets/models/iyashi.vrm

许可允许修改、须署名、不能再分发，所以原件和处理后的文件都不进仓库。做了这几件事：
- 整体放大一点：原来 1.4 米出头，坐到按成年人身高做的桌椅前像小孩
- 补上明暗和描边：作者把它们关了，应用的光下手会糊成一片白
- 开衫和内搭盖着的皮肤、内搭去掉，腋下的缝补上，抬胳膊时不会从布里戳出来
- 开衫下摆收短，坐下时不从坐垫底下穿出来
- 项链和肩带单独成一个部件：它们画在一整片透明的布上，应用会以为那片皮肤也被布盖着
- 贴图：黑色打底衫改成和内搭一样的白，裙子里改成同色安全裤，兽耳里面的亮白收成浅粉
"""
from __future__ import annotations

import copy
import io
import json
import struct
import sys
from pathlib import Path

import numpy as np
from PIL import Image

HEIGHT = 1.08
WIDTH = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
DTYPE = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}
SKIN, INNER, COAT = "Body_00_SKIN", "N00_002_01_Tops", "N00_005_01_Tops"
TORSO = ("Shoulder", "UpperArm", "C_Chest", "C_UpperChest", "C_Spine", "Bust")


class Model:
    def __init__(self, path: Path) -> None:
        raw = path.read_bytes()
        length = struct.unpack("<I", raw[12:16])[0]
        self.gltf = json.loads(raw[20:20 + length])
        self.binary = bytearray(raw[20 + length + 8:])

    def save(self, path: Path) -> None:
        self.binary += b"\0" * (-len(self.binary) % 4)
        self.gltf["buffers"][0]["byteLength"] = len(self.binary)
        text = json.dumps(self.gltf, ensure_ascii=False,
                          separators=(",", ":")).encode()
        text += b" " * (-len(text) % 4)
        total = 12 + 8 + len(text) + 8 + len(self.binary)
        path.write_bytes(
            struct.pack("<4sII", b"glTF", 2, total)
            + struct.pack("<I4s", len(text), b"JSON") + text
            + struct.pack("<I4s", len(self.binary), b"BIN\0") + self.binary)

    def rows(self, index: int) -> np.ndarray:
        """某个 accessor 的数据，改它就是改文件里的数据"""
        accessor = self.gltf["accessors"][index]
        view = self.gltf["bufferViews"][accessor["bufferView"]]
        dtype, width = DTYPE[accessor["componentType"]], WIDTH[accessor["type"]]
        size = np.dtype(dtype).itemsize
        return np.ndarray(
            (accessor["count"], width), dtype, self.binary,
            view.get("byteOffset", 0) + accessor.get("byteOffset", 0),
            (view.get("byteStride") or width * size, size))

    def append(self, data: bytes) -> int:
        # 每次换一块新内存，不在原地加长：原地加长会搬家，之前 rows() 取出来的就指到废内存上了
        padded = self.binary + b"\0" * (-len(self.binary) % 4)
        self.gltf["bufferViews"].append(
            {"buffer": 0, "byteOffset": len(padded), "byteLength": len(data)})
        self.binary = bytearray(padded + data)
        return len(self.gltf["bufferViews"]) - 1

    def material(self, name: str) -> int:
        return next(i for i, m in enumerate(self.gltf["materials"])
                    if name in m["name"])

    def image_of(self, name: str) -> tuple[int, np.ndarray]:
        material = self.gltf["materials"][self.material(name)]
        texture = material["pbrMetallicRoughness"]["baseColorTexture"]["index"]
        index = self.gltf["textures"][texture]["source"]
        view = self.gltf["bufferViews"][self.gltf["images"][index]["bufferView"]]
        start = view.get("byteOffset", 0)
        data = bytes(self.binary[start:start + view["byteLength"]])
        return index, np.array(Image.open(io.BytesIO(data)).convert("RGBA"), float)

    def replace_image(self, index: int, pixels: np.ndarray) -> None:
        """新图写回原来的位置（放不下才接到文件末尾）"""
        out = io.BytesIO()
        Image.fromarray(pixels.clip(0, 255).round().astype("u1")).save(
            out, "PNG", optimize=True)
        data, image = out.getvalue(), self.gltf["images"][index]
        view = self.gltf["bufferViews"][image["bufferView"]]
        if len(data) <= view["byteLength"]:
            start = view.get("byteOffset", 0)
            self.binary[start:start + len(data)] = data
            view["byteLength"] = len(data)
        else:
            image["bufferView"] = self.append(data)


def scale(model: Model, factor: float) -> None:
    gltf, binary = model.gltf, model.binary
    views = gltf["bufferViews"]
    done: set[tuple[int, int]] = set()

    def edit(view_index: int, offset: int, count: int, width: int, change) -> None:
        view = views[view_index]
        start = view.get("byteOffset", 0) + offset
        if (view_index, offset) in done:
            return
        done.add((view_index, offset))
        stride = view.get("byteStride") or width * 4
        rows = np.ndarray((count, width), "<f4", binary, start, (stride, 4))
        change(rows)

    def times(rows: np.ndarray) -> None:
        rows *= factor

    def bind(rows: np.ndarray) -> None:
        rows[:, 12:15] *= factor

    def positions(index: int) -> None:
        accessor = gltf["accessors"][index]
        assert DTYPE[accessor["componentType"]] == "<f4"
        if "bufferView" in accessor:
            edit(accessor["bufferView"], accessor.get("byteOffset", 0),
                 accessor["count"], 3, times)
        if "sparse" in accessor:
            sparse = accessor["sparse"]
            edit(sparse["values"]["bufferView"],
                 sparse["values"].get("byteOffset", 0), sparse["count"], 3, times)
        if not accessor.get("scaled"):
            for bound in ("min", "max"):
                if bound in accessor:
                    accessor[bound] = [value * factor for value in accessor[bound]]
            accessor["scaled"] = True

    for mesh in gltf["meshes"]:
        for primitive in mesh["primitives"]:
            positions(primitive["attributes"]["POSITION"])
            for morph in primitive.get("targets", []):
                if "POSITION" in morph:
                    positions(morph["POSITION"])
    for accessor in gltf["accessors"]:
        accessor.pop("scaled", None)
    for skin in gltf["skins"]:
        accessor = gltf["accessors"][skin["inverseBindMatrices"]]
        edit(accessor["bufferView"], accessor.get("byteOffset", 0),
             accessor["count"], WIDTH["MAT4"], bind)
        for bound in ("min", "max"):
            accessor.pop(bound, None)
    for node in gltf["nodes"]:
        assert "matrix" not in node
        if "translation" in node:
            node["translation"] = [value * factor for value in node["translation"]]

    vrm = gltf["extensions"]["VRM"]
    offset = vrm.get("firstPerson", {}).get("firstPersonBoneOffset")
    if offset:
        for axis in offset:
            offset[axis] *= factor
    springs = vrm.get("secondaryAnimation", {})
    for group in springs.get("boneGroups", []):
        group["hitRadius"] *= factor
    for group in springs.get("colliderGroups", []):
        for collider in group["colliders"]:
            collider["radius"] *= factor
            for axis in collider["offset"]:
                collider["offset"][axis] *= factor



def smooth(x: np.ndarray, low: float, high: float) -> np.ndarray:
    x = ((x - low) / (high - low)).clip(0, 1)
    return x * x * (3 - 2 * x)


def paint(model: Model) -> None:
    # 打底衫：横向正中一大块深灰。换成内搭的白，罗纹留一点
    index, body = model.image_of(SKIN)
    high, wide = body.shape[:2]
    part = body[int(high * .185):int(high * .472), int(wide * .236):int(wide * .764)]
    light = part[..., :3].mean(-1)
    dark = 1 - smooth(light, 70, 215)
    cloth = np.array([238, 234, 240]) + (light[..., None] - 58) * .35
    part[..., :3] += (cloth.clip(0, 246) - part[..., :3]) * dark[..., None]
    # 裙子里面改成和裙子同色的安全裤（贴图坐标：胯一圈、裆、两条大腿根）
    for top, bottom, left, right in ((975, 1183, 484, 1564), (1183, 1304, 978, 1070),
                                     (1022, 1112, 0, 487), (1022, 1112, 1561, 2048)):
        body[top:bottom, left:right, :3] = [226, 172, 168]
    model.replace_image(index, body)

    # 开衫腋下前面有两道没画到的透明口子，抬胳膊时会裂开一条缝：用两边的布色补上
    index, coat = model.image_of(COAT)
    for left, right in ((694, 742), (1306, 1354)):
        rows = slice(1008, 1290)
        a, b = (coat[rows, x - 6:x + 6, :3].mean(1)[:, None] for x in (left, right))
        mix = np.linspace(0, 1, right - left)[None, :, None]
        coat[rows, left:right, :3] = a + (b - a) * mix
        coat[rows, left:right, 3] = 255
    # 袖子靠腋下的两处也有口子，用最近的布色填
    for top, bottom, left, right in ((980, 1130, 140, 412), (980, 1130, 1636, 1908),
                                     (320, 430, 540, 625), (320, 430, 1423, 1508)):
        area = coat[top:bottom, left:right]
        ys, xs = np.nonzero(area[..., 3] > 127)
        for y, x in zip(*np.nonzero(area[..., 3] <= 127)):
            k = ((ys - y) ** 2 + (xs - x) ** 2).argmin()
            area[y, x] = area[ys[k], xs[k]]
    model.replace_image(index, coat)

    index, ear = model.image_of("CatEar")
    light = smooth(ear[..., :3].mean(-1), 90, 225)[..., None]
    ear[..., :3] += (np.array([206, 168, 160]) - ear[..., :3]) * light
    model.replace_image(index, ear)


def shade(model: Model) -> None:
    for material in model.gltf["extensions"]["VRM"]["materialProperties"]:
        name, number = material["name"], material["floatProperties"]
        colors = material["vectorProperties"]
        if "SKIN" not in name and "CLOTH" not in name:
            continue
        face = "Face" in name
        number.update(_ShadeToony=.9, _ShadeShift=-.8 if face else 0,
                      _OutlineWidth=.03 if face else .08, _OutlineWidthMode=1)
        if INNER in name:       # 内搭的布边是贴图抠出来的，描边会变成一块块黑三角
            number.update(_OutlineWidth=0, _OutlineWidthMode=0)
        material["keywordMap"].update(MTOON_OUTLINE_WIDTH_WORLD=True,
                                      MTOON_OUTLINE_COLOR_FIXED=True)
        if "SKIN" in name:          # 贴图白得发亮，在应用的光下没有血色，收一点
            colors["_ShadeColor"] = [.97, .81, .86, 1]
            for key in ("_Color", "_ShadeColor"):
                colors[key] = [c * k for c, k in zip(colors[key], (.985, .945, .935, 1))]
        elif "CLOTH" in name and INNER not in name and "Shoes" not in name:
            colors["_ShadeColor"] = [.93, .88, .88, 1]


def alpha_at(image: np.ndarray, uv: np.ndarray) -> np.ndarray:
    high, wide = image.shape[:2]
    x = np.floor(uv[..., 0] % 1 * wide).astype(int).clip(0, wide - 1)
    y = np.floor(uv[..., 1] % 1 * high).astype(int).clip(0, high - 1)
    return image[y, x, 3] > 127


def covered(points: np.ndarray, normals: np.ndarray, corner: np.ndarray,
            corner_uv: np.ndarray, image: np.ndarray, reach: float) -> np.ndarray:
    """从每个点往外看，reach 米以内有没有不透明的布"""
    a, u, v = corner[:, 0], corner[:, 1] - corner[:, 0], corner[:, 2] - corner[:, 0]
    out = np.zeros(len(points), bool)
    for i, (p, n) in enumerate(zip(points, normals)):
        h = np.cross(n, v)
        det = (u * h).sum(1)
        with np.errstate(divide="ignore", invalid="ignore"):
            s = p - a
            q = np.cross(s, u)
            x, y, d = (s * h).sum(1) / det, q @ n / det, (v * q).sum(1) / det
            k = np.flatnonzero((np.abs(det) > 1e-12) & (x >= -.02) & (y >= -.02)
                               & (x + y <= 1.02) & (d > -.004) & (d < reach))
        if len(k):
            uv = (corner_uv[k, 0] * (1 - x[k] - y[k])[:, None]
                  + corner_uv[k, 1] * x[k, None] + corner_uv[k, 2] * y[k, None])
            out[i] = alpha_at(image, uv).any()
    return out


def layers(model: Model) -> None:
    gltf = model.gltf
    mesh = next(m for m in gltf["meshes"] if m["name"].startswith("Body"))
    part = {name: next(p for p in mesh["primitives"]
                       if p["material"] == model.material(name))
            for name in (SKIN, INNER, COAT)}
    attributes = part[SKIN]["attributes"]
    position, normal = (model.rows(attributes[k]) for k in ("POSITION", "NORMAL"))
    uv = model.rows(attributes["TEXCOORD_0"])
    joints, weights = (model.rows(attributes[k]) for k in ("JOINTS_0", "WEIGHTS_0"))
    node = next(n for n in gltf["nodes"] if n.get("name") == "Body")
    names = [gltf["nodes"][j]["name"] for j in gltf["skins"][node["skin"]]["joints"]]
    torso = np.array([any(key in name for key in TORSO) for name in names])
    on_torso = (weights * torso[joints]).sum(1) > .5
    image = {name: model.image_of(name)[1] for name in (INNER, COAT)}
    tri = {name: model.rows(p["indices"])[:, 0].reshape(-1, 3).astype(int)
           for name, p in part.items()}

    # 每个面上取 15 个点，看有几成不透明
    steps = np.array([(i, j, 4 - i - j) for i in range(5) for j in range(5 - i)]) / 4
    steps = steps * .94 + .02
    solid = {name: alpha_at(image[name], np.einsum("sk,tkc->tsc", steps,
                                                   uv[tri[name]])).mean(1)
             for name in (INNER, COAT)}
    cover = {name: tri[name][solid[name] > 0] for name in (INNER, COAT)}

    keep = {}
    for name, over in ((SKIN, (INNER, COAT)), (INNER, (COAT,))):
        used = np.unique(tri[name])
        hidden = np.zeros(len(used), bool)
        for cloth in over:
            faces = cover[cloth]
            hidden |= covered(position[used].astype(float), normal[used].astype(float),
                              position[faces].astype(float), uv[faces].astype(float),
                              image[cloth], .10)
        spot = position[used]
        side = np.abs(spot[:, 0])
        if name == INNER:            # 开衫只在正中敞着，两侧和后背的内搭怎么都看不见
            hidden |= (side > .100) | (spot[:, 2] > .02)
        else:                        # 袖子里的上臂也一样
            hidden |= (side > .13) & (side < .29)
        # 胸口以下敞得最开，正面的一个面都不能少
        hidden &= ~((spot[:, 1] < 1.13) & (spot[:, 2] < 0) & (side < .125))
        bare = position[used[~hidden]]
        near = np.array([np.sqrt(((bare - position[i]) ** 2).sum(1).min())
                         for i in used])
        # 皮肤多留一圈，抬肩膀时领口里不会空出来；内搭少留，免得布角从领口翘出来
        margin = .055 if name == SKIN else .018
        inside = np.zeros(len(position), bool)
        inside[used[hidden & (near > margin) & on_torso[used]]] = True
        keep[name] = ~inside[tri[name]].all(1)
        if name == INNER:            # 留下的边往里收一点，肩膀动的时候不从开衫领口里戳出来
            soft = used[hidden & on_torso[used]]
            amount = .006 * smooth(near[hidden & on_torso[used]], .002, .022)
            position[soft] -= normal[soft] * amount[:, None].astype("f4")
        print(name, "去掉", int((~keep[name]).sum()), "/", len(keep[name]), "个面")

    # 帽绳作者画成了透明的，补腋下的贴图时会把它补实
    string = np.array(["HoodString" in name for name in names])
    tied = (weights * string[joints]).sum(1) > .3

    def assign(primitive: dict, faces: np.ndarray) -> None:
        view = model.append(faces.astype("<u4").tobytes())
        gltf["accessors"].append({"bufferView": view, "byteOffset": 0,
                                  "type": "SCALAR", "componentType": 5125,
                                  "count": int(faces.size)})
        primitive["indices"] = len(gltf["accessors"]) - 1

    # 项链只有两三个像素宽，取样点会漏掉：看这个面在贴图上的那一块里有没有不透明的
    def any_solid(face: np.ndarray) -> bool:
        spot = uv[face] * np.array(image[INNER].shape[1::-1])
        low, high = np.floor(spot.min(0)).astype(int), np.ceil(spot.max(0)).astype(int)
        return bool((image[INNER][low[1]:high[1] + 1, low[0]:high[0] + 1, 3] > 127).any())

    thin = (keep[INNER] & (solid[INNER] < .5)
            & np.array([any_solid(face) for face in tri[INNER]])
            # 再往外是内搭肩头的花边，抬胳膊时会从领口翘出来
            & (np.abs(position[tri[INNER]][..., 0]).mean(1) < .085))
    # 开衫下摆收短一半：原来垂到大腿，坐下时会从坐垫底下穿出来
    hem = np.unique(tri[COAT])
    hem = hem[position[hem, 1] < .87]
    position[hem, 1] = .87 - (.87 - position[hem, 1]) * .5
    lift = np.unique(tri[INNER][thin])
    position[lift] += normal[lift] * .0015      # 项链原来有几段陷在皮肤里，断断续续
    necklace = copy.deepcopy(part[INNER])
    for materials in (gltf["materials"],
                      gltf["extensions"]["VRM"]["materialProperties"]):
        extra = copy.deepcopy(materials[part[INNER]["material"]])
        extra["name"] = "Accessory_Necklace_00_CLOTH (Instance)"
        materials.append(extra)
    extra["floatProperties"].update(_OutlineWidth=0, _OutlineWidthMode=0)
    necklace["material"] = len(gltf["materials"]) - 1
    assign(necklace, tri[INNER][thin])
    assign(part[SKIN], tri[SKIN][keep[SKIN]])
    assign(part[INNER], tri[INNER][keep[INNER] & (solid[INNER] >= .5)])
    assign(part[COAT], tri[COAT][(solid[COAT] > 0) & ~tied[tri[COAT]].any(1)])
    mesh["primitives"].append(necklace)


if __name__ == "__main__":
    wataame = Model(Path(sys.argv[1]))
    scale(wataame, HEIGHT)
    paint(wataame)
    shade(wataame)
    layers(wataame)
    wataame.save(Path(sys.argv[2]))
