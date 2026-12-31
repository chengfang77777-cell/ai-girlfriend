// Opt-in real-machine probe for the window itself (Windows): full screen,
// minimizing, closing to the tray, being covered, the left Ctrl talk key, and
// looping a recording without a gap.
//
// Uses its own empty store in a temporary folder and no network: the real chat
// history is not opened. It presses Ctrl and F24 for a moment and plays a
// quiet sound for about 15 seconds.
//
//   flutter run --profile -d windows -t tool/windows_shell_probe.dart
//
// With PROBE_LOOK=1 it only shows a stormy night with the weather sound on, in
// a window, in full screen and in study mode; "SHOT name" means an outside
// script may screenshot now.
//
// Result: <Documents>/windows-shell-probe.log, exit code 0 on PASS.
import 'dart:async';
import 'dart:io';

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/loop_player.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/main.dart' as app;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

const _script = r'''
param([string]$What, [int]$TargetPid, [string]$Arg)
Add-Type @"
using System; using System.Text; using System.Runtime.InteropServices;
public class P {
 public delegate bool E(IntPtr h, IntPtr l);
 [DllImport("user32.dll")] public static extern bool EnumWindows(E e, IntPtr l);
 [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint p);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr h, StringBuilder s, int n);
 [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int c);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
 [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr h);
 [DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
 [DllImport("user32.dll")] public static extern int GetWindowLongW(IntPtr h, int i);
 [DllImport("user32.dll")] public static extern void keybd_event(byte v, byte s, uint f, IntPtr e);
 [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
 [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
 [StructLayout(LayoutKind.Sequential)] public struct R { public int l, t, r, b; }
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out R r);
}
"@
[void][P]::SetProcessDPIAware()
$script:w = [IntPtr]::Zero
[void][P]::EnumWindows({ param($h, $l)
  $q = 0; [void][P]::GetWindowThreadProcessId($h, [ref]$q)
  $c = New-Object Text.StringBuilder 64; [void][P]::GetClassNameW($h, $c, 64)
  if ($q -eq $TargetPid -and $c.ToString() -eq 'FLUTTER_RUNNER_WIN32_WINDOW') { $script:w = $h }
  $true }, [IntPtr]::Zero)
switch ($What) {
  'show' { [void][P]::ShowWindow($w, [int]$Arg) }
  'tray' { [void][P]::PostMessageW($w, 0x8051, [IntPtr]::Zero, [IntPtr]0x202) }
  'close' { [void][P]::PostMessageW($w, 0x10, [IntPtr]::Zero, [IntPtr]::Zero) }
  'ctrl' {
    [P]::keybd_event(0xA2, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 120
    if ($Arg -eq 'early') { [P]::keybd_event(0x87, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 80; [P]::keybd_event(0x87, 0, 2, [IntPtr]::Zero) }
    Start-Sleep -Milliseconds 600
    if ($Arg -eq 'late') { [P]::keybd_event(0x87, 0, 0, [IntPtr]::Zero); Start-Sleep -Milliseconds 80; [P]::keybd_event(0x87, 0, 2, [IntPtr]::Zero) }
    Start-Sleep -Milliseconds 200; [P]::keybd_event(0xA2, 0, 2, [IntPtr]::Zero)
  }
  'cover' {
    Add-Type -AssemblyName System.Windows.Forms
    $f = New-Object Windows.Forms.Form; $f.FormBorderStyle = 'None'; $f.BackColor = 'DimGray'; $f.ShowInTaskbar = $false
    $r = New-Object P+R; [void][P]::GetWindowRect($w, [ref]$r)
    $f.StartPosition = 'Manual'; $f.SetBounds($r.l, $r.t, $r.r - $r.l, $r.b - $r.t); $f.TopMost = $true
    $f.Show(); $f.Activate()
    for ($i = 0; $i -lt 30; $i++) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 }
    $f.Close()
  }
}
Start-Sleep -Milliseconds 700
$r = New-Object P+R; [void][P]::GetWindowRect($w, [ref]$r)
$cap = ([P]::GetWindowLongW($w, -16) -band 0x00C00000) -ne 0
Write-Output ("visible={0} iconic={1} zoomed={2} caption={3} front={4} rect={5},{6},{7},{8}" -f [P]::IsWindowVisible($w), [P]::IsIconic($w), [P]::IsZoomed($w), $cap, ([P]::GetForegroundWindow() -eq $w), $r.l, $r.t, $r.r, $r.b)
''';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final output = File('${docs.path}/windows-shell-probe.log');
  await output.writeAsString('Window behaviour\n');
  Future<void> log(String value) =>
      output.writeAsString('$value\n', mode: FileMode.append, flush: true);
  var code = 0;
  final store = Directory.systemTemp.createTempSync('ai_gf_shell_store_');
  final script = File('${store.path}/window.ps1');
  try {
    await script.writeAsString(_script);
    Future<String> win(String what, [String arg = '']) async {
      final result = await Process.run('powershell', [
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script.path,
        '-What', what, '-TargetPid', '$pid', if (arg.isNotEmpty) ...['-Arg', arg],
      ]).timeout(const Duration(seconds: 30));
      final line = '${result.stdout}'.trim().split('\n').last.trim();
      await log('  ${what.padRight(6)} $arg -> $line ${result.stderr}'.trimRight());
      return line;
    }

    void check(bool ok, String what) {
      if (!ok) throw StateError(what);
    }

    Hive.init(store.path);
    final storage = StorageService();
    await storage.init(keyDirectoryProvider: () async => store);
    await storage.setSetting(AppConstants.onboardedKey, true);
    // Quiet: no greeting, no weather sound while the window is moved about.
    await storage.setSetting('companion_greet_on_open', false);
    await storage.setSetting('companion_proactive', false);
    final look = Platform.environment['PROBE_LOOK'] == '1';
    await storage.setSetting('companion_weather_sound', look);
    if (look) {
      await storage.setSetting('companion_weather_volume', .4);
      await storage.setSetting(AppConstants.roomWeatherKey, 'storm');
      await storage.setSetting(AppConstants.roomLightKey, 'dusk');
    }
    app.globalStorageService = storage;
    app.companionAutoStart = false;
    final bridge = createDesktopBridge();
    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      desktopBridgeProvider.overrideWithValue(bridge),
    ], child: const app.AiGirlfriendApp()));
    await Future<void>.delayed(const Duration(seconds: 6));
    late CompanionController companion;
    void visit(Element e) {
      if (e.widget is ProviderScope) {
        e.visitChildren((child) => companion =
            ProviderScope.containerOf(child, listen: false)
                .read(companionControllerProvider));
        return;
      }
      e.visitChildren(visit);
    }

    visit(WidgetsBinding.instance.rootElement!);
    await companion.start();

    if (look) {
      Future<void> tap(bool Function(Widget) match, {bool hover = false}) async {
        RenderBox? box;
        void find(Element e) {
          if (box == null && match(e.widget)) {
            box = e.findRenderObject() as RenderBox?;
          }
          e.visitChildren(find);
        }

        find(WidgetsBinding.instance.rootElement!);
        final at = box!.localToGlobal(box!.size.center(Offset.zero));
        if (hover) {
          GestureBinding.instance
            ..handlePointerEvent(PointerAddedEvent(
                device: 77, kind: PointerDeviceKind.mouse, position: at))
            ..handlePointerEvent(PointerHoverEvent(
                device: 77, kind: PointerDeviceKind.mouse, position: at));
          await Future<void>.delayed(const Duration(seconds: 1));
          return;
        }
        GestureBinding.instance
          ..handlePointerEvent(PointerDownEvent(position: at))
          ..handlePointerEvent(PointerUpEvent(position: at));
        await Future<void>.delayed(const Duration(seconds: 1));
      }

      await win('show', '3');
      await Future<void>.delayed(const Duration(seconds: 14));
      await log('SHOT window');
      await Future<void>.delayed(const Duration(seconds: 4));
      // The volume bar under the speaker button.
      await tap((w) => w is Tooltip && w.message == '关掉环境音', hover: true);
      await log('SHOT volume');
      await Future<void>.delayed(const Duration(seconds: 4));
      await tap((w) => w is Tooltip && w.message == '全屏（F11）');
      await Future<void>.delayed(const Duration(seconds: 2));
      await log('SHOT full');
      await Future<void>.delayed(const Duration(seconds: 4));
      await tap((w) => w is Text && w.data == '陪学');
      await Future<void>.delayed(const Duration(seconds: 2));
      await log('SHOT study');
      await Future<void>.delayed(const Duration(seconds: 4));
      await bridge.setTray(enabled: false);
      await log('PASS');
      return;
    }

    // ---- Full screen from a normal and from a maximized window.
    final normal = await win('show', '9');
    check(await bridge.setFullscreen(true), 'full screen refused');
    var now = await win('state');
    check(now.contains('caption=False'), 'full screen keeps the title bar');
    await bridge.setFullscreen(false);
    now = await win('state');
    check(now.split('rect=').last == normal.split('rect=').last &&
            now.contains('caption=True'),
        'the window did not come back to its size');
    await win('show', '3');
    final large = await win('state');
    await bridge.setFullscreen(true);
    now = await win('state');
    check(now.contains('caption=False'), 'full screen from maximized');
    await win('show', '6');
    now = await win('show', '9');
    check(now.contains('caption=False') && now.contains('iconic=False'),
        'full screen is lost after minimizing');
    await bridge.setFullscreen(false);
    now = await win('state');
    check(now.contains('zoomed=True') &&
            now.split('rect=').last == large.split('rect=').last,
        'the maximized state did not come back');

    // ---- Minimized: stays on the taskbar, the tray icon brings it back.
    await win('show', '6');
    check((await bridge.foregroundInfo()).selfMinimized, 'not seen as minimized');
    await companion.tickNow();
    await companion.tickNow();
    now = await win('state');
    check(now.contains('visible=True iconic=True'), 'left the taskbar');
    await companion.toggleWindow();
    now = await win('state');
    check(now.contains('iconic=False zoomed=True'), 'tray click did not restore');

    // ---- Closing: into the tray and back.
    now = await win('close');
    check(now.contains('visible=False'), 'closing did not hide the window');
    check(companion.windowHidden, 'Dart does not know it was closed');
    now = await win('tray');
    check(!companion.windowHidden, 'the tray icon did not call her back');
    check(now.contains('visible=True') && now.contains('zoomed=True'),
        'did not come back from the tray');

    // ---- Covered by another window.
    await win('show', '6');
    await win('show', '3');
    await Future<void>.delayed(const Duration(seconds: 1));
    final covered = <bool>[];
    final sub = bridge.windowCovered.listen(covered.add);
    unawaited(Future<void>.delayed(const Duration(seconds: 4), () async {
      await log('  drawing while covered: '
          '${covered.isNotEmpty && covered.last ? 'told to stop' : 'not told'}');
    }));
    await win('cover');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await log('covered: $covered');
    check(covered.length >= 2 && covered.first && !covered.last,
        'covering was not noticed');
    await sub.cancel();

    // ---- Left Ctrl: held alone it talks, as part of a shortcut it does not.
    final keys = <String>[];
    final down = bridge.pttKey.listen((v) => keys.add(v ? 'down' : 'up'));
    final cancel = bridge.pttCancel.listen((_) => keys.add('cancel'));
    await bridge.setPushToTalkKey(0x11);
    await win('ctrl', 'alone');
    await log('held alone: $keys');
    check(keys.join(',') == 'down,up', 'holding left Ctrl');
    keys.clear();
    await win('ctrl', 'early');
    await log('shortcut: $keys');
    check(keys.isEmpty, 'a shortcut started talking');
    await win('ctrl', 'late');
    await log('shortcut after a pause: $keys');
    check(keys.join(',') == 'down,cancel', 'a late shortcut was not taken back');
    keys.clear();
    await bridge.setPushToTalkKey(0xA3);
    await win('ctrl', 'alone');
    check(keys.isEmpty, 'left Ctrl counted while only the right one should');
    await down.cancel();
    await cancel.cancel();

    // ---- Looping: the second round starts before the first one ends.
    final loop = CrossfadeLoopPlayer(overlap: const Duration(seconds: 2));
    await loop.playLoopAsset('ambience/bird_3.mp3', .05);
    final rounds = <int>[];
    for (var i = 0; i < 24; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      rounds.add(loop.passes);
    }
    await log('rounds sounding at once: $rounds');
    check(rounds.contains(2) && !rounds.contains(0) && rounds.every((n) => n <= 2),
        'the loop has a gap or piles up');
    await loop.dispose();
    await bridge.setTray(enabled: false);
    await log('PASS');
  } catch (error, stack) {
    code = 1;
    await log('FAIL: $error\n$stack');
  } finally {
    await Hive.close();
    try {
      store.deleteSync(recursive: true);
    } catch (_) {}
    exit(code);
  }
}
