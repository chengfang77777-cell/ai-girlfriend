"""在无界面浏览器里打开真正的形象页面，进房间、摆到指定动作的指定时刻，抽帧拼成一张图。

python tool/room_shots.py <输出.png> <时段> <动作:起:止:张数 ...|view:取景,..> [--cam x,y,z,tx,ty,tz] [--size WxH] [--cols N] [--crop l,t,r,b] [--model senpai]
"""
import sys, io, threading, argparse, json
from pathlib import Path
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import unquote, urlparse
from PIL import Image, ImageDraw
from playwright.sync_api import sync_playwright
ROOT = Path(__file__).resolve().parents[1]
P = argparse.ArgumentParser(); P.add_argument('out'); P.add_argument('mode'); P.add_argument('what', nargs='*'); P.add_argument('--cam'); P.add_argument('--size', default='960x720'); P.add_argument('--cols', type=int, default=6); P.add_argument('--crop'); P.add_argument('--model', default='senpai'); P.add_argument('--scale', type=float, default=1); P.add_argument('--room', default='suwan'); P.add_argument('--js'); P.add_argument('--motion', help='先从这个目录找动作（还没收进应用的新动作）'); P.add_argument('--cams', help='几个机位，用分号隔开；每一行是一个机位，每一列是一个时刻'); A = P.parse_args()
class H(SimpleHTTPRequestHandler):
    def translate_path(self, path):
        n = unquote(urlparse(path).path).lstrip('/')
        if n == 'viewer.html': return str(ROOT / 'assets/web/vrm_viewer.html')
        if n.startswith('js/'): return str(ROOT / 'assets/web' / n)
        if A.motion and n.startswith('scenes/') and (Path(A.motion) / Path(n).name).exists(): return str(Path(A.motion) / Path(n).name)
        if n.startswith(('animations/', 'scenes/')): return str(ROOT / 'assets' / n)
        if n.endswith('.vrm'): return str(ROOT / 'assets/models' / Path(n).name)
        return str(ROOT / 'none')
    def log_message(self, *a): pass
srv = ThreadingHTTPServer(('127.0.0.1', 0), H); threading.Thread(target=srv.serve_forever, daemon=True).start(); base = f'http://127.0.0.1:{srv.server_port}'
# 跟着身体某处拍：骨头名:水平角:俯角:距离。水平角 0 = 从她正前方看，90 = 从她左手边看；俯角 90 = 正上方
FOLLOW = """c=>{const v=window.currentVrm,p=v.scene.position.clone(),n=c[0];v.scene.updateMatrixWorld(true);
 const H=v.humanoid,w=b=>H.getRawBoneNode(b).getWorldPosition(v.scene.position.clone());
 if(n==='L'||n==='R'){const s=n==='L'?'left':'right';p.copy(w(s+'Hand')).lerp(w(s+'MiddleProximal'),.9)} else if(n==='B'){p.copy(w('leftHand')).lerp(w('rightHand'),.5)} else p.copy(w(n));
 const a=c[1]*Math.PI/180,e=c[2]*Math.PI/180,d=+c[3]; window.debugCamera([p.x+d*Math.sin(a)*Math.cos(e),p.y+d*Math.sin(e),p.z+d*Math.cos(a)*Math.cos(e),p.x,p.y,p.z])}"""
w, h = map(int, A.size.split('x')); shots = []; CAMS = [c.split(':') if c[0].isalpha() else list(map(float, c.split(','))) for c in A.cams.split(';')] if A.cams else [None]
with sync_playwright() as p:
    b = p.chromium.launch(headless=True, args=['--use-angle=d3d11', '--enable-gpu', '--ignore-gpu-blocklist']); pg = b.new_page(viewport={'width': w, 'height': h}); errs = []
    pg.on('pageerror', lambda e: errs.append(str(e))); pg.on('console', lambda m: errs.append(m.text) if m.type in ('error', 'warning') and 'GL Driver' not in m.text else None)
    pg.add_init_script("window.events=[];window.chrome=window.chrome||{};window.chrome.webview={postMessage:m=>window.events.push(m)}")
    pg.goto(base + '/viewer.html'); pg.wait_for_function("typeof window.loadModel==='function'")
    pg.evaluate("([b,m,r,u])=>{window._vrmBaseUrl=b; window._characterName={senpai:'温柔学姐',genki:'活泼青梅',tsundere:'傲娇同桌',oneesan:'知性御姐',iyashi:'治愈邻家',ram:'拉姆',rem:'蕾姆'}[u]; if(r)window.setRoom(r,m); window.loadModel(b+'/'+u+'.vrm');}", [base, A.mode, A.room, A.model]); pg.wait_for_function("window.events.includes('vrm_loaded')||window.events.some(e=>e.startsWith('vrm_error'))", timeout=60000)
    print('EVENTS', pg.evaluate('window.events'), pg.evaluate('window.roomStatus()'))
    if A.js: pg.evaluate(A.js)
    def snap(label):
        im = Image.open(io.BytesIO(pg.screenshot())).convert('RGB')
        if A.crop: l, t, r, bb = map(float, A.crop.split(',')); im = im.crop((int(l * w), int(t * h), int(r * w), int(bb * h)))
        if A.scale != 1: im = im.resize((int(im.width * A.scale), int(im.height * A.scale)), Image.LANCZOS)
        ImageDraw.Draw(im).text((6, 4), label, fill=(255, 60, 60)); shots.append(im)
    def cam(): 
        if A.cam: c = list(map(float, A.cam.split(','))); pg.evaluate("c=>window.debugCamera(c)", c)
    pg.wait_for_timeout(900)
    for x in A.what:
        if x.startswith('view:'):
            pg.wait_for_timeout(4500)
            for v in x[5:].split(','): pg.evaluate("v=>window.setCameraPreset(v)", v); pg.wait_for_timeout(900); snap(v)
            continue
        n, a, e, k = x.rsplit(':', 3); a, e, k = float(a), float(e), int(k); cam()
        ok = pg.evaluate("n=>window.debugPose(n,0)", n if n[1:2] == ':' else n + '.vrma')
        if ok is not True: print('POSE', n, ok)
        pg.evaluate("t=>window.debugPose(null,t)", a); pg.wait_for_timeout(700)          # 等手里的东西从上一个位置过渡完
        for i in range(k):
            t = a + (e - a) * i / max(1, k - 1); pg.evaluate("t=>window.debugPose(null,t)", t); pg.wait_for_timeout(130)
            for c in CAMS:
                if c and isinstance(c[0], str): pg.evaluate(FOLLOW, c); pg.wait_for_timeout(70)
                elif c: pg.evaluate("c=>window.debugCamera(c)", c); pg.wait_for_timeout(70)
                snap(f'{n} {t:.2f}')
    print('ERR', errs[:8]); b.close()
if A.cams: shots = [s for i in range(len(CAMS)) for s in shots[i::len(CAMS)]]
if shots:
    W, HH = shots[0].size; c = min(A.cols, len(shots)); S = Image.new('RGB', (W * c, HH * -(-len(shots) // c)))
    for i, s in enumerate(shots): S.paste(s, (i % c * W, i // c * HH))
    S.save(A.out); print('OUT', S.size)
