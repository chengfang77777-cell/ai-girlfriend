"""动作实验台的本地服务：把项目根目录当静态站点，另外接收页面 POST 上来的检查结果和截图。

    python tool/motion_lab/serve.py <端口> <输出目录>

GET  /...              项目里的文件（只读）
GET  /out/<文件名>      输出目录里的文件（转换好的 .vrma 等）
POST /save?name=<文件名>  把请求体写进 <输出目录>/<文件名>（文件名里不能有路径）
只监听 127.0.0.1。
"""
import http.server
import os
import sys
import urllib.parse

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
OUT = os.path.abspath(sys.argv[2]) if len(sys.argv) > 2 else os.path.join(ROOT, "build", "motion_lab")


class Handler(http.server.SimpleHTTPRequestHandler):
    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".js": "application/javascript",
        ".vrm": "application/octet-stream",
        ".vrma": "application/octet-stream",
    }

    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=ROOT, **kwargs)

    def translate_path(self, path):
        # /out/<文件名>：输出目录里的文件（转换好的 .vrma、检查结果），只取文件名，不能出目录
        if path.startswith("/out/"):
            return os.path.join(OUT, os.path.basename(urllib.parse.unquote(path.split("?")[0])))
        # 应用里的页面从 /js/ 取脚本（GLTFLoader 也这样引用），这里对应到 assets/web/js/
        if path.startswith("/js/"):
            path = "/assets/web" + path
        # 应用里动作文件放在模型旁边的 animations/ 下；直接打开 vrm_viewer.html 时对应到 assets/animations/
        if path.startswith("/assets/models/animations/"):
            path = "/assets/animations/" + path[len("/assets/models/animations/"):]
        return super().translate_path(path)

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def do_POST(self):
        query = urllib.parse.parse_qs(urllib.parse.urlparse(self.path).query)
        name = os.path.basename(query.get("name", ["out.bin"])[0])
        length = int(self.headers.get("Content-Length", "0"))
        body = self.rfile.read(length)
        os.makedirs(OUT, exist_ok=True)
        with open(os.path.join(OUT, name), "wb") as f:
            f.write(body)
        self.send_response(200)
        self.send_header("Content-Type", "text/plain")
        self.end_headers()
        self.wfile.write(b"ok")

    def log_message(self, format, *args):
        pass


if __name__ == "__main__":
    http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
