// Opt-in real-machine probe for the see-through desktop pet (Windows).
//
// Uses its own empty store in a temporary folder (never the real chat history)
// and no model key, so nothing is sent anywhere. It puts a plain magenta window
// behind the pet and checks, on real screen pixels, that the magenta shows
// through around her, that clicks beside her would land on the window behind,
// that the controls appear when the mouse is on her, and that leaving pet mode
// brings the normal window back. The mouse is moved for about four seconds and
// put back. Only the rectangle of the app's own window is captured.
//
//   flutter build windows --profile -t tool/windows_pet_probe.dart
//   build\windows\x64\runner\Profile\ai_girlfriend.exe
//
// Result: <PROBE_OUT>/pet.log and PNG files; exit code 0 on PASS.
import 'dart:async';
import 'dart:io';

import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/appearance.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/main.dart' as app;
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/widgets/avatar_display.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';

// ASCII only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.
const _helper = r'''
param([string]$Op,[int]$X,[int]$Y,[int]$W,[int]$H,[string]$File)
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
Add-Type -Namespace P -Name U -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
[DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(System.Drawing.Point p);
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
[DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
[DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
'@ -ReferencedAssemblies System.Drawing
[void][P.U]::SetProcessDPIAware()
switch ($Op) {
  'back' {
    $f = New-Object System.Windows.Forms.Form
    $f.FormBorderStyle = 'None'; $f.StartPosition = 'Manual'; $f.ShowInTaskbar = $false
    $f.BackColor = [System.Drawing.Color]::Magenta; $f.TopMost = $true
    $f.Bounds = New-Object System.Drawing.Rectangle $X,$Y,$W,$H
    $t = New-Object System.Windows.Forms.Timer; $t.Interval = 90000
    $t.add_Tick({ $f.Close() }); $t.Start()
    [System.Windows.Forms.Application]::Run($f)
  }
  'shot' {
    $b = New-Object System.Drawing.Bitmap $W,$H
    $g = [System.Drawing.Graphics]::FromImage($b)
    $g.CopyFromScreen($X,$Y,0,0,$b.Size); $g.Dispose()
    $n = 0; $m = 0
    for ($i = 2; $i -lt $W; $i += 6) { for ($j = 2; $j -lt $H; $j += 6) {
      $c = $b.GetPixel($i,$j); $n++
      if ($c.R -gt 245 -and $c.G -lt 10 -and $c.B -gt 245) { $m++ } } }
    $b.Save($File); $b.Dispose()
    Write-Output ('{0}' -f [math]::Round(100.0 * $m / $n, 1))
  }
  'print' {
    # The app's own window only, whatever is in front of it. X is the pid.
    $w = (Get-Process -Id $X).MainWindowHandle
    $b = New-Object System.Drawing.Bitmap $Y,$H
    $g = [System.Drawing.Graphics]::FromImage($b); $dc = $g.GetHdc()
    [void][P.U]::PrintWindow($w, $dc, 2)
    $g.ReleaseHdc($dc); $g.Dispose(); $b.Save($File)
  }
  'under' {
    $old = [System.Windows.Forms.Cursor]::Position
    [void][P.U]::SetCursorPos($X,$Y); Start-Sleep -Milliseconds 500
    $hit = [P.U]::WindowFromPoint((New-Object System.Drawing.Point $X,$Y))
    $p = 0; [void][P.U]::GetWindowThreadProcessId($hit,[ref]$p)
    if ($File) {
      $b = New-Object System.Drawing.Bitmap $W,$H
      $g = [System.Drawing.Graphics]::FromImage($b)
      Start-Sleep -Milliseconds 400
      $r = $File.Split('|'); $g.CopyFromScreen([int]$r[1],[int]$r[2],0,0,$b.Size); $b.Save($r[0])
    }
    [void][P.U]::SetCursorPos($old.X,$old.Y)
    Write-Output $p
  }
}
''';

Element? _find(bool Function(Element) match) {
  Element? found;
  void visit(Element e) {
    if (found != null) return;
    if (match(e)) {
      found = e;
    } else {
      e.visitChildren(visit);
    }
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

Future<void> _until(FutureOr<bool> Function() ready, String what) async {
  final deadline = DateTime.now().add(const Duration(seconds: 60));
  while (!await ready()) {
    if (DateTime.now().isAfter(deadline)) throw StateError('Timed out: $what');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final out = Platform.environment['PROBE_OUT'] ??
      Directory.systemTemp.createTempSync('ai_gf_pet_').path;
  final logFile = File('$out/pet.log')..writeAsStringSync('');
  void log(String text) =>
      logFile.writeAsStringSync('$text\n', mode: FileMode.append, flush: true);
  final temp = Directory.systemTemp.createTempSync('ai_gf_pet_store_');
  final script = File('${temp.path}/helper.ps1')..writeAsStringSync(_helper);
  Process? backdrop;
  var code = 1;
  List<String> command(String op, List<Object> numbers, [String file = '']) => [
        '-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-File', //
        script.path, op, for (final n in numbers) '$n',
        if (file.isNotEmpty) file,
      ];
  Future<String> run(String op, List<Object> numbers,
          [String file = '']) async =>
      '${(await Process.run('powershell', command(op, numbers, file))).stdout}'
          .trim();
  try {
    Hive.init(temp.path);
    final storage = StorageService();
    await storage.init(keyDirectoryProvider: () async => temp);
    await storage.setSetting(AppConstants.onboardedKey, true);
    app.globalStorageService = storage;
    app.companionAutoStart = false;
    final bridge = createDesktopBridge();
    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      desktopBridgeProvider.overrideWithValue(bridge),
    ], child: const app.AiGirlfriendApp()));
    await _until(() => _find((e) => e.widget is AvatarDisplay) != null, 'home');
    final container = ProviderScope.containerOf(
        _find((e) => e.widget is HomePage)!,
        listen: false);
    final companion = container.read(companionControllerProvider);
    await companion.updateSettings(
        companion.settings.copyWith(proactive: false, pushToTalkKey: 0));
    await companion.start();
    final dynamic avatar =
        (_find((e) => e.widget is AvatarDisplay)! as StatefulElement).state;
    Future<dynamic> js(String text) async =>
        await avatar.windowsController.executeScript(text);
    await _until(() async {
      try {
        return await js('!!window.currentVrm?.expressionManager') == true;
      } catch (_) {
        return false;
      }
    }, 'model');
    await Future<void>.delayed(const Duration(seconds: 4));
    var rect = (await bridge.windowRect())!;
    Future<void> window(String name) async {
      final r = (await bridge.windowRect())!;
      await run('print', [pid, r.width, 0, r.height], '$out/$name.png');
    }

    await window('normal');
    // Dark mode must repaint everything without loading the page again.
    await js('window.__mark = 1');
    container.read(themeModeProvider.notifier).state = ThemeMode.dark;
    await Future<void>.delayed(const Duration(milliseconds: 700));
    await window('dark');
    final kept = await js('window.__mark') == 1;
    log('page kept across the dark switch: $kept');
    container.read(themeModeProvider.notifier).state = ThemeMode.light;

    await companion.updateSettings(companion.settings.copyWith(petMode: true));
    await Future<void>.delayed(const Duration(seconds: 1));
    rect = (await bridge.windowRect())!;
    log('pet window ${rect.width}x${rect.height}');
    backdrop = await Process.start(
        'powershell',
        command('back', [
          rect.x - 20,
          rect.y - 20,
          rect.width + 40,
          rect.height + 40
        ]));
    await Future<void>.delayed(const Duration(seconds: 3));
    // The backdrop came last: put the pet above it again.
    await companion
        .updateSettings(companion.settings.copyWith(petSeeThrough: false));
    await Future<void>.delayed(const Duration(milliseconds: 600));
    await run('shot', [rect.x, rect.y, rect.width, 500], '$out/pet_solid.png');
    await companion
        .updateSettings(companion.settings.copyWith(petSeeThrough: true));
    await Future<void>.delayed(const Duration(seconds: 2));
    rect = (await bridge.windowRect())!;
    final box = rect;
    final through = double.parse(await run(
        'shot', [box.x, box.y, box.width, box.height], '$out/pet.png'));
    log('desktop shows through on $through% of the pet window');

    final beside = int.parse(
        await run('under', [box.x + 8, box.y + box.height ~/ 3, 0, 0]));
    final onHer = int.parse(await run(
        'under',
        [
          box.x + box.width ~/ 2,
          box.y + box.height ~/ 2,
          box.width,
          box.height
        ],
        '$out/pet_hover.png|${box.x}|${box.y}'));
    log('beside her -> ${beside == pid ? 'pet' : beside == backdrop.pid ? 'window behind' : 'other $beside'}, '
        'on her -> ${onHer == pid ? 'pet' : 'other $onHer'}');
    final stats = await js('JSON.stringify(window.renderStats())');
    log('render $stats');

    await companion.updateSettings(companion.settings.copyWith(petMode: false));
    await Future<void>.delayed(const Duration(seconds: 2));
    backdrop.kill();
    await window('back_to_normal');
    final pass = kept &&
        through > 35 &&
        through < 95 &&
        beside == backdrop.pid &&
        onHer == pid;
    log(pass ? 'PASS' : 'FAIL');
    code = pass ? 0 : 1;
  } catch (error, stack) {
    log('ERROR $error\n$stack');
  } finally {
    backdrop?.kill();
    await Hive.close();
    try {
      temp.deleteSync(recursive: true);
    } catch (_) {}
    exit(code);
  }
}
