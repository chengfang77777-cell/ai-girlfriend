"""给每个 VRM 模型拍一张半身头像（透明底），放进 assets/images/portraits/。

    python tool/render_portraits.py [模型名 ...]

用的就是应用里那个页面（assets/web/vrm_viewer.html），所以光照和材质和应用里一致。
换了模型文件之后重跑一次即可。
"""
from __future__ import annotations

import base64
import io
import sys
import threading
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote, urlparse

from PIL import Image
from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "images" / "portraits"
MODELS = ["senpai", "genki", "tsundere", "oneesan", "iyashi", "ram", "rem"]
SIZE = 640
# 笑到几成（relaxed 表情）。夏柠的满格会咧成一条线，收着点
SMILE = {"tsundere": 0.45, "ram": 0.4, "rem": 0.4}
# 有的模型皮肤贴图本来就白得发亮，在头像的光下五官会糊掉，收一点（和她房间里的 skin 一个道理）
SKIN = {"senpai": [0.975, 0.93, 0.91], "genki": [0.965, 0.9, 0.88], "oneesan": [0.965, 0.905, 0.885], "iyashi": [0.985, 0.98, 0.97]}
PICK = """async ([size, smile, skin]) => {
  if (skin) window.currentVrm.scene.traverse(o => {
    for (const m of [].concat(o.material || [])) {
      if (!m.isMToonMaterial || !/SKIN/i.test(m.name) || m.userData.toned) continue;
      m.userData.toned = true;
      for (const c of [m.color, m.shadeColorFactor]) { c.r *= skin[0]; c.g *= skin[1]; c.b *= skin[2]; }
    }
  });
  const vrm = window.currentVrm, head = vrm.humanoid.getNormalizedBoneNode('head'), face = vrm.expressionManager;
  let best = null;
  for (const end = performance.now() + 14000; performance.now() < end;) {
    await new Promise(requestAnimationFrame);
    const e = head.matrixWorld.elements;      // 第 2 列 = 头顶方向，第 3 列 = 脸朝的方向
    const front = Math.sign(e[10]) || 1;
    const off = Math.hypot(e[4], e[6]) + Math.hypot(e[8] * front - 0.08, e[9] * front);
    if (best && off > best.off - 0.004) continue;
    for (const k of ['happy', 'sad', 'angry', 'surprised', 'blink', 'aa', 'ih', 'ou', 'ee', 'oh']) {
      if (face.getValue(k) != null) face.setValue(k, 0);
    }
    face.setValue('relaxed', smile); face.update();
    best = {off, url: window.capturePortrait(size)};
  }
  return best.url;
}"""


class Handler(SimpleHTTPRequestHandler):
    def translate_path(self, path: str) -> str:
        name = unquote(urlparse(path).path).lstrip("/")
        if name == "viewer.html":
            return str(ROOT / "assets/web/vrm_viewer.html")
        if name.startswith("js/"):
            return str(ROOT / "assets/web" / name)
        if name.startswith("animations/"):
            return str(ROOT / "assets" / name)
        if name.endswith(".vrm"):
            return str(ROOT / "assets/models" / Path(name).name)
        return str(ROOT / "not-found")

    def log_message(self, *args: object) -> None:
        pass



def main() -> None:
    models = sys.argv[1:] or MODELS
    OUT.mkdir(parents=True, exist_ok=True)
    server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_port}"
    with sync_playwright() as p:
        browser = p.chromium.launch(args=["--use-angle=d3d11", "--enable-gpu"])
        page = browser.new_page(viewport={"width": SIZE, "height": SIZE})
        page.add_init_script(
            "window.events=[];window.chrome=window.chrome||{};"
            "window.chrome.webview={postMessage:m=>window.events.push(m)}"
        )
        page.goto(f"{base}/viewer.html?background=gradient_glow&motion=still")
        page.wait_for_function("typeof window.loadModel==='function'")
        for model in models:
            page.evaluate("() => { window.events=[]; }")
            page.evaluate("url => window.loadModel(url)", f"{base}/{model}.vrm")
            page.wait_for_function("window.events.includes('vrm_loaded')", timeout=60000)
            page.wait_for_timeout(6000)  # 等问候动作做完、头发静下来
            # 抿嘴微笑；挑头摆得最正、眼睛睁着的一刻拍（待机时她会歪头、看别处）
            data = page.evaluate(PICK, [SIZE, SMILE.get(model, 0.7), SKIN.get(model)])
            image = Image.open(io.BytesIO(base64.b64decode(data.split(",", 1)[1])))
            image = image.convert("RGBA").resize((SIZE, SIZE), Image.LANCZOS)
            target = OUT / f"{model}.webp"
            image.save(target, "WEBP", quality=88, method=6)
            print(f"{model}: {target.stat().st_size // 1024} KB, alpha {image.getchannel('A').getextrema()}")
        browser.close()
    server.shutdown()


if __name__ == "__main__":
    main()
