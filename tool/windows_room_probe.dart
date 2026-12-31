// Opt-in real-machine probe for the 3D room (Windows).
//
// Runs the real app on its own empty store in a temporary folder, with the companion OFF
// (nothing is sent, the real chat history is not opened). The first character lives in
// her 3D room by default; the probe checks that the room files arrived in the installed
// copy and that she is seated, then compares the load of the room with the old flat
// background, walks through every light, goes through the pet window and back, and then
// through the rooms of all characters.
//
//   flutter run --release -d windows -t tool/windows_room_probe.dart
//
// PROBE_REST=1: only minimize and restore the window, and compare memory before, while
// hidden and after (the page lets go of the room and of her textures while hidden).
//
// Result: <Documents>/windows-room-probe.log, exit code 0 on PASS.
// Pictures of the page: <Documents>/windows-room-probe-<name>.png
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ai_girlfriend/core/constants.dart';
import 'package:ai_girlfriend/core/rooms.dart';
import 'package:ai_girlfriend/data/desktop_bridge.dart';
import 'package:ai_girlfriend/data/storage_service.dart';
import 'package:ai_girlfriend/domain/background_provider.dart';
import 'package:ai_girlfriend/domain/character_provider.dart';
import 'package:ai_girlfriend/domain/companion/companion_controller.dart';
import 'package:ai_girlfriend/main.dart' as app;
import 'package:ai_girlfriend/presentation/pages/home_page.dart';
import 'package:ai_girlfriend/presentation/widgets/avatar_display.dart';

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

typedef Load = ({double? cpu, double? gpu, double? cardLoad, double? cardWatts});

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
    );
  } catch (_) {
    return (cpu: null, gpu: null, cardLoad: null, cardWatts: null);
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
$gpuSum = 0.0; $gpuN = 0; $nvU = 0.0; $nvP = 0.0; $nvN = 0
for ($i = 0; $i -lt $Seconds; $i++) {
  try {
    $s = Get-Counter '\GPU Engine(*engtype_3D)\Utilization Percentage' -ErrorAction Stop
    $total = 0.0
    foreach ($c in $s.CounterSamples) {
      if ($c.InstanceName -match 'pid_(\d+)_' -and $ids.Contains([int]$Matches[1])) { $total += $c.CookedValue }
    }
    $gpuSum += $total; $gpuN++
  } catch { Start-Sleep -Milliseconds 1000 }
  try {
    $line = & nvidia-smi --query-gpu=utilization.gpu,power.draw --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    if ($line -match '^\s*([\d.]+)\s*,\s*([\d.]+)') { $nvU += [double]$Matches[1]; $nvP += [double]$Matches[2]; $nvN++ }
  } catch {}
}
$elapsed = $watch.Elapsed.TotalSeconds
$cpu1 = Get-Cpu
$cpu = [math]::Round(($cpu1 - $cpu0) / $elapsed * 100, 1)
$gpu = if ($gpuN -gt 0) { [math]::Round($gpuSum / $gpuN, 1) } else { 'nan' }
$nvu = if ($nvN -gt 0) { [math]::Round($nvU / $nvN, 1) } else { 'nan' }
$nvp = if ($nvN -gt 0) { [math]::Round($nvP / $nvN, 1) } else { 'nan' }
Write-Output "cpu=$cpu gpu=$gpu nvutil=$nvu nvpower=$nvp"
''';

// Private memory of the process tree, in MB.
const _memoryScript = r'''
param([int]$RootPid, [switch]$Detail)
$all = Get-CimInstance Win32_Process | Select-Object ProcessId, ParentProcessId, Name
$ids = New-Object System.Collections.Generic.HashSet[int]
[void]$ids.Add($RootPid)
do {
  $added = $false
  foreach ($p in $all) {
    if ($p.Name -ne 'powershell.exe' -and $p.Name -ne 'conhost.exe' -and $ids.Contains([int]$p.ParentProcessId) -and $ids.Add([int]$p.ProcessId)) { $added = $true }
  }
} while ($added)
$sum = 0; $parts = @()
foreach ($id in $ids) { $q = Get-Process -Id $id -ErrorAction SilentlyContinue; if ($q) { $sum += $q.PrivateMemorySize64; if ($q.PrivateMemorySize64 -gt 60MB) { $parts += [math]::Round($q.PrivateMemorySize64 / 1MB) } } }
if ($Detail) {
  $card = 0.0
  try {
    foreach ($c in (Get-Counter '\GPU Process Memory(*)\Dedicated Usage' -ErrorAction Stop).CounterSamples) {
      if ($c.InstanceName -match 'pid_(\d+)_' -and $ids.Contains([int]$Matches[1])) { $card += $c.CookedValue }
    }
  } catch {}
  Write-Output "$([math]::Round($sum / 1MB)) MB in all ($($parts -join ' + ')), graphics memory $([math]::Round($card / 1MB)) MB"
  exit 0
}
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

class _Done implements Exception {
  const _Done();
}

String _n(double? value, [String unit = '']) =>
    value == null || value.isNaN ? 'n/a' : '${value.toStringAsFixed(1)}$unit';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final output = File('${docs.path}/windows-room-probe.log');
  await output.writeAsString('3D room\n');
  Future<void> log(String value) =>
      output.writeAsString('$value\n', mode: FileMode.append, flush: true);
  var exitCode = 0;
  final bridge = createDesktopBridge();
  final store = Directory.systemTemp.createTempSync('ai_gf_render_store_');
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final loadScript =
      File('${Directory.systemTemp.path}/ai_girlfriend_load_$stamp.ps1');
  final memoryScript =
      File('${Directory.systemTemp.path}/ai_girlfriend_memory_$stamp.ps1');
  final windowScript =
      File('${Directory.systemTemp.path}/ai_girlfriend_window_$stamp.ps1');
  try {
    await loadScript.writeAsString(_loadScript);
    await windowScript.writeAsString(_windowScript);
    await memoryScript.writeAsString(_memoryScript);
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
    await log('model ready after ${loadWatch.elapsedMilliseconds} ms');
    Future<Map<String, dynamic>> json(String expression) async =>
        jsonDecode(await js('JSON.stringify($expression)') as String)
            as Map<String, dynamic>;
    Future<void> shot(String name) async {
      final data = await js('(() => { const keep = window.chrome.webview.postMessage; let out = null;'
          ' window.chrome.webview.postMessage = m => { if (String(m).startsWith("photo_data:")) out = m.slice(11); else keep.call(window.chrome.webview, m); };'
          ' try { window.capturePhoto(); } finally { window.chrome.webview.postMessage = keep; } return out; })()');
      if (data is String) {
        await File('${docs.path}/windows-room-probe-$name.png')
            .writeAsBytes(base64Decode(data.split(',').last));
      }
    }

    final container = ProviderScope.containerOf(
        findElement((e) => e.widget is HomePage)!,
        listen: false);
    var room = await json('window.roomStatus()');
    await log('room: $room, light by the clock: ${container.read(roomLightProvider).name}');
    if (room['active'] != true || room['id'] != 'suwan') {
      throw StateError('She is not in her room');
    }
    if (room['mode'] != container.read(roomLightProvider).name) {
      throw StateError('The page shows another light than the app wants');
    }
    await Future<void>.delayed(const Duration(seconds: 6));
    await until(() async => await js('window._prebuildLeft === 0') == true,
        timeout: const Duration(seconds: 180));

    if (Platform.environment['PROBE_REST'] == '1') {
      Future<void> memory(String name) async => log('$name: '
          '${await powershell(memoryScript.path, ['-RootPid', '$pid', '-Detail'])}');
      Future<void> window(int command) => powershell(
          windowScript.path, ['-TargetPid', '$pid', '-Command', '$command']);
      final everyone = container.read(allCharactersProvider);
      for (final id in ['preset_01', 'preset_05', 'preset_07']) {
        container.read(currentCharacterIdProvider.notifier).state =
            everyone.firstWhere((c) => c.id == id).id;
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await until(() async =>
            await js('!!currentVrm?.expressionManager') == true &&
            (await json('window.roomStatus()'))['active'] == true);
        await Future<void>.delayed(const Duration(seconds: 6));
        await until(() async => await js('window._prebuildLeft === 0') == true,
            timeout: const Duration(seconds: 180));
        await memory('$id shown');
        await shot('rest-$id-before');
        await window(6);
        await Future<void>.delayed(const Duration(seconds: 8));
        await memory('$id just hidden');
        await until(() async =>
            (await json('window.renderStats()'))['rested'] == true);
        await Future<void>.delayed(const Duration(seconds: 12));
        await memory('$id resting');
        // How long until she moves again, and the longest pause in the seconds after.
        await js('window.__back = null; (() => { const keep = window.setRenderActive; '
            'window.setRenderActive = on => { const from = performance.now(), job = keep(on); '
            'if (on && !window.__back) { let last = from; window.__back = {ready: null, first: null, gap: 0}; '
            'job.then(() => { window.__back.ready = Math.round(performance.now() - from); }); '
            'const drawn = window.renderStats().rendered; const look = () => { const now = performance.now(), s = window.renderStats(); '
            'if (window.__back.first === null) { if (s.rendered > drawn + 1) { window.__back.first = Math.round(now - from); last = now; } } '
            'else { window.__back.gap = Math.max(window.__back.gap, Math.round(now - last)); last = now; } '
            'if (now - from < 4000) requestAnimationFrame(look); }; requestAnimationFrame(look); window.setRenderActive = keep; } return job; }; })()');
        await window(9);
        await Future<void>.delayed(const Duration(seconds: 5));
        await log('$id back: ${await js('JSON.stringify(window.__back)')} ms, '
            '${await json('window.renderStats()')}, ${await json('window.roomStatus()')}');
        await shot('rest-$id-after');
        await memory('$id shown again');
      }
      await log('PASS');
      throw const _Done();
    }

    Future<Load> measure(String name) async {
      await Future<void>.delayed(const Duration(seconds: 3));
      final before = await json('window.renderStats()');
      final watch = Stopwatch()..start();
      final load = await measureLoad(loadScript.path, 6);
      final after = await json('window.renderStats()');
      final fps = ((after['rendered'] as num) - (before['rendered'] as num)) /
          (watch.elapsedMilliseconds / 1000);
      await log('$name: ${fps.toStringAsFixed(1)} frames/s | '
          'app CPU ${_n(load.cpu, '% of one core')}, app GPU ${_n(load.gpu, '%')} | '
          'NVIDIA card ${_n(load.cardLoad, '%')}, ${_n(load.cardWatts, ' W')} | '
          'page ${await js('JSON.stringify([innerWidth, innerHeight, devicePixelRatio])')}');
      if (fps < 40) throw StateError('Too few frames: $fps');
      return load;
    }

    void background(String? id) =>
        container.read(backgroundIdProvider.notifier).state = id;
    // PROBE_QUICK=1 skips the load measurement.
    final quick = Platform.environment['PROBE_QUICK'] == '1';
    for (var round = 1; round <= (quick ? 0 : 2); round++) {
      await measure('room #$round');
      background('sakura_falling');
      await until(() async =>
          (await json('window.roomStatus()'))['active'] == false);
      await measure('flat background #$round');
      if (round == 1) await shot('flat');
      background(null);
      await until(() async =>
          (await json('window.roomStatus()'))['active'] == true);
    }

    for (final light in RoomLight.values) {
      container.read(roomLightChoiceProvider.notifier).state = light;
      await Future<void>.delayed(const Duration(seconds: 5));
      room = await json('window.roomStatus()');
      await shot(light.name);
      await log('light ${light.name}: $room');
      if (room['mode'] != light.name || room['fading'] == true) {
        throw StateError('The light did not change to ${light.name}');
      }
    }

    // She knows what is around her: the prompt names the cat, and what her hands are doing.
    final companion = container.read(companionControllerProvider);
    String around() {
      final text = companion.buildSituation(container.read(currentCharacterIdProvider)!);
      final at = text.indexOf('=== 你身边');
      return at < 0 ? '' : text.substring(at).split('\n\n').first;
    }
    if (!around().contains('橘猫')) throw StateError('She does not know about the cat');
    await js('window.triggerAction("pet_cat", "neutral")');
    await Future<void>.delayed(const Duration(seconds: 3));
    await shot('petting');
    await log('around her:\n${around()}');
    if (!around().contains('正在摸猫')) throw StateError('She does not know she is petting the cat');
    // Asked again while she is still doing it: she finishes and goes back to idle.
    await js('window.triggerAction("pet_cat", "neutral")');
    await until(() async =>
            (await json('window.roomStatus()'))['doing'] != 'sit_pet.vrma',
        timeout: const Duration(seconds: 15));

    // The window follows the weather, the room follows the festival, and she knows both.
    await log('today: weather ${container.read(roomWeatherProvider).name}, festival ${container.read(roomFestivalProvider)?.name}');
    room = await json('window.roomStatus()');
    if (room['festival'] != (container.read(roomFestivalProvider)?.name ?? '')) {
      throw StateError('The page shows another festival than the app wants: $room');
    }
    for (final kind in [RoomWeather.rain, RoomWeather.snow]) {
      container.read(roomWeatherChoiceProvider.notifier).state = kind;
      await Future<void>.delayed(const Duration(seconds: 5));
      room = await json('window.roomStatus()');
      await shot('weather-${kind.name}');
      await log('weather ${kind.name}: $room');
      if (room['weather'] != kind.name) throw StateError('The weather did not change');
      if (!around().contains(kind == RoomWeather.rain ? '在下雨' : '在下雪')) {
        throw StateError('She does not know the weather: ${around()}');
      }
    }
    container.read(roomWeatherChoiceProvider.notifier).state = null;

    // A click on the cat: she pets it.
    final clicked = await js(r'''(() => {
      for (let y = 4; y < innerHeight; y += 8) for (let x = 4; x < innerWidth; x += 8) {
        if (window.roomThingAt(x, y)?.name !== 'cat') continue;
        for (const type of ['pointerdown', 'pointerup']) {
          document.elementFromPoint(x, y).dispatchEvent(new PointerEvent(type,
            {bubbles: true, isPrimary: true, button: 0, pointerId: 1, clientX: x, clientY: y}));
        }
        return true;
      }
      return false;
    })()''');
    if (clicked != true) throw StateError('The cat cannot be clicked');
    await until(() async =>
            (await json('window.roomStatus()'))['doing'] == 'sit_pet.vrma',
        timeout: const Duration(seconds: 15));
    await log('clicked the cat: ${await json('window.roomStatus()')}');

    // The pet window shows only her, standing.
    await js('window.setPetView(true)');
    await Future<void>.delayed(const Duration(seconds: 3));
    room = await json('window.roomStatus()');
    await shot('pet');
    await log('pet window: $room');
    if (room['active'] != false) throw StateError('The room is still there in the pet window');
    if (around().isNotEmpty) throw StateError('She still talks about the room in the pet window');
    await js('window.setPetView(false)');
    await Future<void>.delayed(const Duration(seconds: 3));
    room = await json('window.roomStatus()');
    await log('back from the pet window: $room');
    if (room['active'] != true) throw StateError('She did not come back to her room');

    // Every character has a room of her own. Walk through all of them twice, straight from
    // one room into the next: the second lap shows whether memory keeps growing.
    final everyone = container.read(allCharactersProvider);
    for (var lap = 1; lap <= 2; lap++) {
      for (final character in everyone) {
        final wanted = Rooms.of(character);
        container.read(currentCharacterIdProvider.notifier).state = character.id;
        final watch = Stopwatch()..start();
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await until(() async =>
            await js('!!currentVrm?.expressionManager') == true &&
            (wanted == null || (await json('window.roomStatus()'))['id'] == wanted.id &&
                (await json('window.roomStatus()'))['active'] == true));
        final ready = watch.elapsedMilliseconds;
        await Future<void>.delayed(const Duration(seconds: 3));
        room = await json('window.roomStatus()');
        await log('lap $lap ${character.name}: ready after $ready ms, '
            '${await powershell(memoryScript.path, ['-RootPid', '$pid'])} MB, $room');
        if (wanted == null || room['id'] != wanted.id || room['active'] != true) {
          throw StateError('${character.name} is not in her room');
        }
        if (around().isEmpty) throw StateError('${character.name} does not know her room');
        if (lap == 1) {
          await shot('room-${wanted.id}');
          if (!quick) await measure(character.name);
        }
      }
    }
    await log('PASS');
  } on _Done {
    // PROBE_REST stops here.
  } catch (error, stack) {
    exitCode = 1;
    await log('FAIL $error\n$stack');
  }
  await Hive.close();
  for (final item in <FileSystemEntity>[store, loadScript, windowScript, memoryScript]) {
    try {
      item.deleteSync(recursive: true);
    } catch (_) {}
  }
  exit(exitCode);
}
