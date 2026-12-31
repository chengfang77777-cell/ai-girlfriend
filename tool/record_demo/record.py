"""录演示：启动 main.dart 构建出来的应用，只录它的窗口和它自己的声音。

python tool/record_demo/record.py <输出文件夹> <app_audio.exe>

app_audio.exe 用 VS2022 编译：cl /EHsc /O2 /std:c++17 app_audio.cpp ole32.lib mmdevapi.lib runtimeobject.lib

输出 video.mkv、audio.wav（环境声）、voice.wav（她的声音）、demo.log（每个时刻的毫秒时间）和 sync.json（画面、声音各从哪一毫秒开始）。
"""
import json, os, re, shutil, subprocess, sys, tempfile, threading, time
from pathlib import Path
import win32con, win32gui, win32process
ROOT = Path(__file__).resolve().parents[2]; out = Path(sys.argv[1]).resolve(); audio_exe = str(Path(sys.argv[2]).resolve()); out.mkdir(parents=True, exist_ok=True)
EXE = ROOT / 'build/windows/x64/runner/Release/ai_girlfriend.exe'
docs = Path(tempfile.mkdtemp(prefix='ai_gf_demo_')); log = docs / 'demo.log'
app = subprocess.Popen([str(EXE)], env={**os.environ, 'DEMO_DOCS': str(docs), 'DEMO_SETTINGS': str(Path.home() / 'Documents')}, cwd=str(EXE.parent))
video = audio = voice = None
def text(): return log.read_text('utf8') if log.exists() else ''
def wait(word, seconds):
    end = time.time() + seconds
    while time.time() < end:
        t = text()
        if 'FAIL' in t: raise SystemExit(t)
        if word in t: return
        if app.poll() is not None: raise SystemExit('应用退出了\n' + t)
        time.sleep(.1)
    raise SystemExit(f'等不到 {word}\n' + t)
def window():
    found = []
    def look(h, _):
        if win32gui.IsWindowVisible(h) and win32process.GetWindowThreadProcessId(h)[1] == app.pid and win32gui.GetClassName(h) == 'FLUTTER_RUNNER_WIN32_WINDOW': found.append(h)
    win32gui.EnumWindows(look, None); return found[0] if found else None
try:
    while not (hwnd := window()): time.sleep(.1)
    l, t, r, b = win32gui.GetWindowRect(hwnd); _, _, cw, ch = win32gui.GetClientRect(hwnd); w, h = 1600 + r - l - cw, 900 + b - t - ch
    # 放最前面：被别的窗口盖住时，应用会自己停画
    win32gui.SetWindowPos(hwnd, win32con.HWND_TOPMOST, 150, 40, w, h, win32con.SWP_NOACTIVATE)
    wait('ready', 240); time.sleep(1)
    stop = docs / 'stop'; sync = {}
    audio = subprocess.Popen([audio_exe, str(app.pid), str(out / 'audio.wav'), str(stop)], stdout=subprocess.PIPE, text=True)
    sync['audio'] = int(audio.stdout.readline().split()[1])
    # 她的声音由 WebView 播，那几个进程不算在应用名下，另收一路
    rows = subprocess.run(['powershell', '-NoProfile', '-Command', "Get-CimInstance Win32_Process -Filter \"Name='msedgewebview2.exe'\" | ? { $_.CommandLine -match 'webview-exe-name=ai_girlfriend.exe' -and $_.CommandLine -notmatch '--type=' } | % { \"$($_.ProcessId) $($_.ParentProcessId)\" }"], capture_output=True, text=True).stdout.split('\n')
    print('应用', app.pid, 'WebView（进程 父进程）', rows)
    voice = subprocess.Popen([audio_exe, rows[0].split()[0], str(out / 'voice.wav'), str(stop)], stdout=subprocess.PIPE, text=True)
    sync['voice'] = int(voice.stdout.readline().split()[1])
    video = subprocess.Popen(['ffmpeg', '-hide_banner', '-y', '-filter_complex', f'gfxcapture=hwnd={hwnd}:capture_cursor=0:max_framerate=60,hwdownload,format=bgra,showinfo,format=yuv420p',
        '-c:v', 'h264_nvenc', '-preset', 'p5', '-cq', '16', str(out / 'video.mkv')], stdin=subprocess.PIPE, stderr=subprocess.PIPE)
    tail = []
    def read():
        for line in video.stderr:
            if 'video' not in sync and re.search(rb'\bn: *0 ', line): sync['video'] = int(time.time() * 1000)
            tail[:] = (tail + [line.decode('utf8', 'ignore').strip()])[-6:]
    threading.Thread(target=read, daemon=True).start()
    end = time.time() + 15
    while 'video' not in sync:
        if time.time() > end or video.poll() is not None: raise SystemExit('录不了画面\n' + '\n'.join(tail))
        time.sleep(.05)
    (docs / 'go').write_text('')
    wait(' done', 300); time.sleep(1.5)
    video.stdin.write(b'q'); video.stdin.flush(); video.wait(20); stop.write_text(''); audio.wait(10); voice.wait(10)
    (out / 'sync.json').write_text(json.dumps(sync)); shutil.copy(log, out / 'demo.log'); print(text())
finally:
    for p in (video, audio, voice, app):
        if p and p.poll() is None:
            try: p.wait(8)
            except subprocess.TimeoutExpired: p.kill()
    time.sleep(1); shutil.rmtree(docs, ignore_errors=True)   # 里面有密钥的副本，用完就删
