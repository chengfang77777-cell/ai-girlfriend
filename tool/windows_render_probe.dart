// Opt-in real-machine probe for how much the avatar page renders (Windows).
//
// Runs the real app on its own empty store in a temporary folder, with the
// companion OFF (nothing is sent, the real chat history is not opened), waits for the model and for the
// background gesture pre-build to finish, then holds a few states for several
// seconds each and reports for every one of them:
//   * how often the page is called (requestAnimationFrame) and how many frames
//     it actually draws per second (window.renderStats in vrm_viewer.html);
//   * the CPU time used by this process tree (the app plus its WebView2
//     processes), as a percentage of one core;
//   * the GPU load of this process tree from the Windows "GPU Engine" counters,
//     and the whole NVIDIA card's load and power draw from nvidia-smi (a laptop
//     GPU lowers its clock under light load, so the percentages alone are not
//     comparable; the power draw is).
// States: "uncapped" (the old behaviour: one frame per display refresh),
// "capped" (the default: 50-60 frames a second), measured twice in alternation,
// and "hidden" (no drawing at all). It then minimizes and hides the window to
// see which of them the app notices on its own, and checks that the new page
// pieces (eye-life.js, lighting) arrived in the installed copy.
//
//   flutter run --profile -d windows -t tool/windows_render_probe.dart
//
// With PROBE_SOAK=<minutes> in the environment it then keeps running: she is
// patted, and every character is loaded in turn, while the memory of the process
// tree is logged; memory that keeps growing round after round is a leak.
//
// With PROBE_PARTS=1 it only measures, in a maximized window, what the frame
// rate and the room cost, and stops there.
//
// Result: <Documents>/windows-render-probe.log, exit code 0 on PASS.
// A line "SHOT name x y w h" means: an outside script may screenshot now.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/domain/companion/companion_settings.dart';
import 'package:ai_girlfriend/main.dart' as app;
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/widgets/avatar_display.dart';
import 'package:ai_girlfriend/presentation/widgets/glass.dart';

Element? findElement(bool Function(Element) match) {
  Element? found;
  void visit(Element e) {
    if (found != null) return;
    if (match(e)) {
      found = e;
      return;
    }
    e.visitChildren(visit);
  }

  final root = WidgetsBinding.instance.rootElement;
  if (root != null) visit(root);
  return found;
}

Future<void> until(FutureOr<bool> Function() ready,
    {Duration timeout = const Duration(seconds: 120)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!await ready()) {
    if (DateTime.now().isAfter(deadline)) throw StateError('Probe timed out');
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

typedef Load = ({
  double? cpu,
  double? gpu,
  double? cardLoad,
  double? cardWatts,
  double? own,
  double? mhz
});

/// Runs a PowerShell script file and returns the last line it printed.
Future<String> powershell(String scriptPath, List<String> arguments,
    {int timeoutSeconds = 60}) async {
  final result = await Process.run('powershell', [
    '-NoProfile',
    '-ExecutionPolicy',
    'Bypass',
    '-File',
    scriptPath,
    ...arguments,
  ]).timeout(Duration(seconds: timeoutSeconds));
  return '${result.stdout}'.trim().split('\n').last.trim();
}

/// CPU and GPU load of this process and everything it started, averaged over
/// about [seconds] seconds.
Future<Load> measureLoad(String scriptPath, int seconds) async {
  try {
    final line = await powershell(
        scriptPath, ['-RootPid', '$pid', '-Seconds', '$seconds'],
        timeoutSeconds: seconds * 3 + 40);
    double? field(String name) => double.tryParse(
        RegExp('$name=([-0-9.]+)').firstMatch(line)?.group(1) ?? '');
    return (
      cpu: field('cpu'),
      gpu: field('gpu'),
      cardLoad: field('nvutil'),
      cardWatts: field('nvpower'),
      own: field('own'),
      mhz: field('mhz'),
    );
  } catch (_) {
    return (
      cpu: null,
      gpu: null,
      cardLoad: null,
      cardWatts: null,
      own: null,
      mhz: null
    );
  }
}

// ASCII only: Windows PowerShell 5.1 reads a script without a BOM as ANSI.
const _loadScript = r'''
param([int]$RootPid, [int]$Seconds = 6)
$all = Get-CimInstance Win32_Process | Select-Object ProcessId, ParentProcessId
$ids = New-Object System.Collections.Generic.HashSet[int]
[void]$ids.Add($RootPid)
do {
  $added = $false
  foreach ($p in $all) {
    if ($ids.Contains([int]$p.ParentProcessId) -and -not $ids.Contains([int]$p.ProcessId)) {
      [void]$ids.Add([int]$p.ProcessId); $added = $true
    }
  }
} while ($added)
# This script and what it starts (nvidia-smi) are children of the app too: leave them out.
$own = New-Object System.Collections.Generic.HashSet[int]
[void]$own.Add($PID)
do {
  $added = $false
  foreach ($p in $all) {
    if ($own.Contains([int]$p.ParentProcessId) -and -not $own.Contains([int]$p.ProcessId)) {
      [void]$own.Add([int]$p.ProcessId); $added = $true
    }
  }
} while ($added)
foreach ($id in $own) { [void]$ids.Remove($id) }
function Get-Cpu {
  $t = 0.0
  foreach ($id in $ids) {
    $p = Get-Process -Id $id -ErrorAction SilentlyContinue
    if ($p -and $p.CPU) { $t += $p.CPU }
  }
  return $t
}
$cpu0 = Get-Cpu
$watch = [System.Diagnostics.Stopwatch]::StartNew()
$own3d = 0.0; $clock = 0.0; $gpuSum = 0.0; $gpuN = 0; $nvU = 0.0; $nvP = 0.0; $nvN = 0
for ($i = 0; $i -lt $Seconds; $i++) {
  try {
    $s = Get-Counter '\GPU Engine(*engtype_3D)\Utilization Percentage' -ErrorAction Stop
    $total = 0.0
    foreach ($c in $s.CounterSamples) {
      if ($c.InstanceName -match 'pid_(\d+)_' -and $ids.Contains([int]$Matches[1])) { $total += $c.CookedValue; if ([int]$Matches[1] -eq $RootPid) { $own3d += $c.CookedValue } }
    }
    $gpuSum += $total; $gpuN++
  } catch { Start-Sleep -Milliseconds 1000 }
  try {
    $line = & nvidia-smi --query-gpu=utilization.gpu,power.draw,clocks.gr --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    if ($line -match '^\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)') { $clock += [double]$Matches[3]; $nvU += [double]$Matches[1]; $nvP += [double]$Matches[2]; $nvN++ }
  } catch {}
}
$elapsed = $watch.Elapsed.TotalSeconds
$cpu1 = Get-Cpu
$cpu = [math]::Round(($cpu1 - $cpu0) / $elapsed * 100, 1)
$gpu = if ($gpuN -gt 0) { [math]::Round($gpuSum / $gpuN, 1) } else { 'nan' }
$nvu = if ($nvN -gt 0) { [math]::Round($nvU / $nvN, 1) } else { 'nan' }
$nvp = if ($nvN -gt 0) { [math]::Round($nvP / $nvN, 1) } else { 'nan' }
$own = if ($gpuN -gt 0) { [math]::Round($own3d / $gpuN, 1) } else { 'nan' }
$mhz = if ($nvN -gt 0) { [math]::Round($clock / $nvN) } else { 'nan' }
Write-Output "cpu=$cpu gpu=$gpu nvutil=$nvu nvpower=$nvp own=$own mhz=$mhz"
''';

// Private memory of the process tree, in MB.
const _memoryScript = r'''
param([int]$RootPid)
$all = Get-CimInstance Win32_Process | Select-Object ProcessId, ParentProcessId, Name
$ids = New-Object System.Collections.Generic.HashSet[int]
[void]$ids.Add($RootPid)
do {
  $added = $false
  foreach ($p in $all) {
    if ($p.Name -ne 'powershell.exe' -and $p.Name -ne 'conhost.exe' -and $ids.Contains([int]$p.ParentProcessId) -and $ids.Add([int]$p.ProcessId)) { $added = $true }
  }
} while ($added)
$sum = 0
foreach ($id in $ids) { $q = Get-Process -Id $id -ErrorAction SilentlyContinue; if ($q) { $sum += $q.PrivateMemorySize64 } }
Write-Output ([math]::Round($sum / 1MB))
''';

// Minimizes (6) or restores (9) the main window of a process.
const _windowScript = r'''
param([int]$TargetPid, [int]$Command)
Add-Type -Namespace Probe -Name Win -MemberDefinition '[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hwnd, int command);'
$p = Get-Process -Id $TargetPid
if ($p.MainWindowHandle -eq 0) { Write-Output 'no-window'; exit 0 }
[void][Probe.Win]::ShowWindow($p.MainWindowHandle, $Command)
Write-Output 'ok'
''';

String _n(double? value, [String unit = '']) =>
    value == null || value.isNaN ? 'n/a' : '${value.toStringAsFixed(1)}$unit';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final output = File('${docs.path}/windows-render-probe.log');
  await output.writeAsString('Avatar rendering load\n');
  Future<void> log(String value) =>
      output.writeAsString('$value\n', mode: FileMode.append, flush: true);
  var exitCode = 0;
  final bridge = createDesktopBridge();
  final store = Directory.systemTemp.createTempSync('ai_gf_render_store_');
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final loadScript =
      File('${Directory.systemTemp.path}/ai_girlfriend_load_$stamp.ps1');
  final windowScript =
      File('${Directory.systemTemp.path}/ai_girlfriend_window_$stamp.ps1');
  try {
    await loadScript.writeAsString(_loadScript);
    await windowScript.writeAsString(_windowScript);
    Hive.init(store.path);
    final storage = StorageService();
    await storage.init(keyDirectoryProvider: () async => store);
    await storage.setSetting(AppConstants.onboardedKey, true);
    app.globalStorageService = storage;
    // The companion stays off: this probe runs on the real chat history, and
    // she must not start talking on her own (and write to it) while it runs.
    app.companionAutoStart = false;

    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      desktopBridgeProvider.overrideWithValue(bridge),
    ], child: const app.AiGirlfriendApp()));

    await until(() => findElement((e) => e.widget is HomePage) != null);
    await until(() => findElement((e) => e.widget is AvatarDisplay) != null);
    final dynamic avatar =
        (findElement((e) => e.widget is AvatarDisplay)! as StatefulElement)
            .state;
    Future<dynamic> js(String code) =>
        avatar.windowsController.executeScript(code) as Future<dynamic>;
    final loadWatch = Stopwatch()..start();
    await until(() async {
      try {
        return await js('!!currentVrm?.expressionManager') == true;
      } catch (_) {
        return false;
      }
    });
    await log('model ready');

    // The gestures are pre-built in the background after the greeting; that
    // keeps the page busy and would be counted as rendering cost.
    await Future<void>.delayed(const Duration(seconds: 6));
    await until(() async => await js('window._prebuildLeft === 0') == true,
        timeout: const Duration(seconds: 180));
    await Future<void>.delayed(const Duration(seconds: 3));
    await log('gesture pre-build finished '
        '${(loadWatch.elapsedMilliseconds / 1000).toStringAsFixed(0)} s after the model');

    // ---- The new page pieces reached the installed copy.
    final pieces = jsonDecode(await js('JSON.stringify({'
        'eyes: typeof window.EyeLife === "object",'
        'stats: typeof window.renderStats === "function",'
        'presence: typeof window.Presence === "object",'
        'sceneLight: typeof window.SceneLight === "object",'
        'touch: typeof window.touchHer === "function",'
        'lights: currentVrm.scene.parent.children.filter(c => c.isLight).map(l => l.intensity),'
        'models: currentVrm.scene.parent.children.filter(c => { let skinned = false; c.traverse(o => { skinned ||= o.isSkinnedMesh; }); return skinned; }).length,'
        'gl: (() => { const c = document.querySelector("body>canvas:not(#bg-canvas)");'
        ' const g = c.getContext("webgl2") || c.getContext("webgl");'
        ' const e = g && g.getExtension("WEBGL_debug_renderer_info");'
        ' return e ? g.getParameter(e.UNMASKED_RENDERER_WEBGL) : "unknown"; })(),'
        'size: [innerWidth, innerHeight, devicePixelRatio]'
        '})') as String) as Map<String, dynamic>;
    await log('page: $pieces');
    if (pieces['eyes'] != true ||
        pieces['stats'] != true ||
        pieces['presence'] != true ||
        pieces['sceneLight'] != true ||
        pieces['touch'] != true) {
      throw StateError('The installed page is not the current one');
    }
    if (pieces['models'] != 1) throw StateError('Expected exactly one model');

    Future<Map<String, dynamic>> stats() async =>
        jsonDecode(await js('JSON.stringify(window.renderStats())') as String)
            as Map<String, dynamic>;

    /// Holds the current state and reports calls / drawn frames per second and
    /// the load during that time.
    Future<({double raf, double drawn, Load load})> measure(String name,
        {int seconds = 6}) async {
      await Future<void>.delayed(const Duration(seconds: 2));
      final before = await stats();
      final watch = Stopwatch()..start();
      final load = await measureLoad(loadScript.path, seconds);
      final after = await stats();
      final elapsed = watch.elapsedMilliseconds / 1000;
      final raf = ((after['raf'] as num) - (before['raf'] as num)) / elapsed;
      final drawn =
          ((after['rendered'] as num) - (before['rendered'] as num)) / elapsed;
      await log('$name: page called ${raf.toStringAsFixed(1)}/s, '
          'frames drawn ${drawn.toStringAsFixed(1)}/s | '
          'app CPU ${_n(load.cpu, '% of one core')}, '
          'app GPU ${_n(load.gpu, '%')} (Flutter ${_n(load.own, '%')}) '
          'at ${_n(load.mhz, ' MHz')} | '
          'NVIDIA card ${_n(load.cardLoad, '%')}, ${_n(load.cardWatts, ' W')}');
      return (raf: raf, drawn: drawn, load: load);
    }

    final rect = await bridge.windowRect();
    await log('SHOT home ${rect?.x} ${rect?.y} ${rect?.width} ${rect?.height}');
    await Future<void>.delayed(const Duration(seconds: 3));

    // ---- Touch: patting her head makes her blush (the companion is off, so
    // she does not answer; only the face and posture react).
    final patted = await js('window.touchHer("pat", 1)');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final blush = await js('window.blushLevel()');
    await log('pat: accepted=$patted, blush=$blush');
    await log('SHOT pat ${rect?.x} ${rect?.y} ${rect?.width} ${rect?.height}');
    if (patted != true || blush is! num || blush < 0.5) {
      throw StateError('Patting her head did not show on her face');
    }
    await Future<void>.delayed(const Duration(seconds: 4));

    // ---- PROBE_PARTS=1: only where the load comes from, in a maximized window.
    if (Platform.environment['PROBE_PARTS'] == '1') {
      await powershell(windowScript.path, ['-TargetPid', '$pid', '-Command', '3']);
      await Future<void>.delayed(const Duration(seconds: 4));
      final size = await js('JSON.stringify([innerWidth, innerHeight, devicePixelRatio])');
      await log('page size $size');
      await js('window.setRenderCap(60)');
      await measure('60 frames a second');
      await js('currentVrm.scene.visible = false');
      await measure('60, without her');
      await js('currentVrm.scene.visible = true');
      Glass.blurEnabled = false;
      WidgetsBinding.instance.reassembleApplication();
      await measure('60, no glass blur');
      Glass.blurEnabled = true;
      WidgetsBinding.instance.reassembleApplication();
      await measure('left alone');
      await js('window.setRenderActive(false)');
      await measure('not drawing');
      await js('window.setRenderActive(true)');
      await measure('drawn again');
      await log('PASS');
      return;
    }

    final capped = <({double raf, double drawn, Load load})>[];
    final uncapped = <({double raf, double drawn, Load load})>[];
    for (var round = 1; round <= 2; round++) {
      await js('window.setRenderCap(0)');
      uncapped.add(await measure('uncapped #$round (old behaviour)'));
      await js('window.setRenderCap(60)');
      capped.add(await measure('capped #$round (default)'));
    }
    await js('window.setRenderActive(false)');
    final hidden = await measure('hidden (no drawing)');
    await js('window.setRenderActive(true)');

    for (final run in capped) {
      if (run.drawn > 70) {
        throw StateError('The frame cap is not holding: ${run.drawn}/s');
      }
      if (run.drawn < 40) {
        throw StateError('Too few frames while visible: ${run.drawn}/s');
      }
    }
    if (hidden.drawn > 0.5) {
      throw StateError('Still drawing while hidden: ${hidden.drawn}/s');
    }

    // ---- Which "she cannot be seen" states does the app notice by itself?
    Future<void> observe(String name) async {
      await Future<void>.delayed(const Duration(seconds: 3));
      final state = await stats();
      final where = await bridge.windowRect();
      await log('$name: lifecycle=${WidgetsBinding.instance.lifecycleState}, '
          'window at ${where?.x},${where?.y} ${where?.width}x${where?.height}, '
          'drawing ${state['active'] == true ? 'ON' : 'off'}');
    }

    await log('minimize: '
        '${await powershell(windowScript.path, ['-TargetPid', '$pid', '-Command', '6'])}');
    await observe('minimized');
    await log('restore: '
        '${await powershell(windowScript.path, ['-TargetPid', '$pid', '-Command', '9'])}');
    await observe('restored');
    await bridge.setWindowVisible(false);
    await observe('hidden by the app');
    await bridge.setWindowVisible(true);
    await observe('shown again');
    if ((await stats())['active'] != true) {
      throw StateError('Drawing did not come back after showing the window');
    }

    // ---- The companion hides her (game companion keeps only her voice): the
    // page must stop drawing, and start again when she is called back.
    // Only with the open microphone and the pet window off: the companion is
    // started for a few seconds here, and it must not hear or resize anything.
    // (It stays quiet for its first minute, and never looks at the screen in
    // chat mode.)
    final settings = CompanionSettings.load(storage);
    if (settings.openMic || settings.petMode) {
      await log('hidden by the companion: SKIPPED '
          '(open microphone or pet window is switched on)');
    } else {
      final home = findElement((e) => e.widget is HomePage)!;
      final controller =
          ProviderScope.containerOf(home).read(companionControllerProvider);
      await controller.start();
      await controller.toggleWindow();
      await observe('hidden by the companion');
      final off = (await stats())['active'] != true;
      await controller.toggleWindow();
      await observe('called back');
      final on = (await stats())['active'] == true;
      await bridge.setTray(enabled: false);
      if (!off) throw StateError('Still drawing while the companion hid her');
      if (!on) throw StateError('Drawing did not resume when she came back');
    }

    final soak = double.tryParse(Platform.environment['PROBE_SOAK'] ?? '') ?? 0;
    if (soak > 0) {
      final memoryScript = File('${store.path}/memory.ps1');
      await memoryScript.writeAsString(_memoryScript);
      final container = ProviderScope.containerOf(
          findElement((e) => e.widget is HomePage)!,
          listen: false);
      final everyone = container.read(allCharactersProvider);
      final watch = Stopwatch()..start();
      final rounds = <double>[];
      while (watch.elapsed.inSeconds < soak * 60) {
        for (final character in everyone) {
          container.read(currentCharacterIdProvider.notifier).state =
              character.id;
          await Future<void>.delayed(const Duration(seconds: 1));
          await until(() async {
            try {
              return await js('!!currentVrm?.expressionManager') == true;
            } catch (_) {
              return false;
            }
          });
          await Future<void>.delayed(const Duration(seconds: 5));
          await js('window.touchHer("pat", 1)');
          await Future<void>.delayed(const Duration(seconds: 2));
        }
        final memory =
            double.parse(await powershell(memoryScript.path, ['-RootPid', '$pid']));
        rounds.add(memory);
        final heap = await js('performance.memory.usedJSHeapSize') as num;
        await log('soak ${watch.elapsed.inSeconds} s, '
            '${rounds.length * everyone.length} character changes: '
            '${memory.toStringAsFixed(0)} MB private, page heap '
            '${(heap / 1048576).toStringAsFixed(0)} MB');
      }
    }

    await log('PASS');
  } catch (error, stack) {
    exitCode = 1;
    await log('FAIL: $error\n$stack');
  } finally {
    await Hive.close();
    try {
      store.deleteSync(recursive: true);
    } catch (_) {}
    for (final file in [loadScript, windowScript]) {
      try {
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    exit(exitCode);
  }
}
