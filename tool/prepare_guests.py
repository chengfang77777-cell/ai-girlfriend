"""给拉姆、蕾姆的衣服加面料质感。模型是别人做的，许可写明可以修改（要署名，见 CREDITS.md）；脸和发型都不动。

    python tool/prepare_guests.py <没改过的原件.vrm> assets/models/<名字>.vrm

原件在 D:/AIClaude/备份与素材/模型原件/（拉姆_原件.vrm、蕾姆_原件.vrm），每次都从原件重做。
"""
from __future__ import annotations

import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).parent))
from vroid_dress import Model, chart, compact, enrich, fabric, folds, outline, read_image, sheen, stockings, weave  # noqa: E402


def maid(model: Model) -> None:
    """女仆装：白的是棉布，黑的腰封、肩带、裙子是缎子"""
    source = model.gltf["textures"][model.gltf["extensions"]["VRM"]["materialProperties"][model.material("Tops_01")]["textureProperties"]["_MainTex"]]["source"]
    color = np.asarray(read_image(model, source).convert("RGB").resize((1024, 1024)), float)
    black = Image.fromarray(((color.max(-1) < 90) * 255).astype("uint8")).convert("RGB")
    place = chart(model, "Tops_01", 2048)
    enrich(model, "Tops_01", weave(2048, "cotton"), folds(model, place), tint=.016, dark=1.2, fold=.05,
           gloss=sheen((232, 228, 246), (-.36, .25, .22, .7, .20), (.55, .1, .16, .8, .09)), mask=black, soft=.55, shade=(.80, .77, .88))
    fabric(model, "Shoes_01", None, sheen((255, 250, 250), (-.35, .6, .17, .13, .8), (.5, .35, .10, .30, .3)), soft=.6)
    outline(model, "Tops_01", .05, (.22, .18, .24))


def main() -> None:
    source, target = Path(sys.argv[1]), Path(sys.argv[2])
    model = Model(source)
    maid(model)
    stockings(model)
    compact(model)
    model.save(target)


if __name__ == "__main__":
    main()
