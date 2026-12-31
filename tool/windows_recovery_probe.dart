// Opt-in real-machine probe: her picture comes back by itself after a crash (Windows).
//
// Runs the real app on an empty temporary store with the companion OFF. First the page
// loses its WebGL context (what a graphics driver reset does), then the page process of
// this probe's own embedded browser is killed, then its browser process. Each time she
// has to be back in her room without anyone touching anything.
//
//   flutter run --profile -d windows -t tool/windows_recovery_probe.dart
//   PROBE_KINDS=browser ... (the browser process; not in the default three)
//
// Result: <Documents>/windows-recovery-probe.log, exit code 0 on PASS.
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
import 'package:ai_girlfriend/main.dart' as app;
import 'package:ai_girlfriend/presentation/widgets/avatar_display.dart';

import 'windows_room_probe.dart' show findElement, powershell, until;

// Kills one kind of embedded browser process below [RootPid], never anything else.
const _killScript = r'''
param([int]$RootPid, [string]$Kind)
$all = Get-CimInstance Win32_Process -Filter "Name='msedgewebview2.exe'"
$browser = $all | Where-Object { $_.ParentProcessId -eq $RootPid }
$hit = if ($Kind -eq 'browser') { $browser } else {
  $all | Where-Object { ($browser.ProcessId -contains $_.ParentProcessId) -and $_.CommandLine -match "--type=$Kind" }
}
foreach ($p in $hit) { Stop-Process -Id $p.ProcessId -Force }
Write-Output "killed $(@($hit).Count) $Kind"
''';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final output = File('${docs.path}/windows-recovery-probe.log');
  await output.writeAsString('Recovery\n');
  Future<void> log(String value) =>
      output.writeAsString('$value\n', mode: FileMode.append, flush: true);
  // At most three per run: a fourth crash within ten minutes shows "reload" on purpose.
  final kinds = (Platform.environment['PROBE_KINDS'] ?? 'context,renderer,gpu-process')
      .split(',');
  var code = 0;
  final store = Directory.systemTemp.createTempSync('ai_gf_recovery_store_');
  final script = File('${store.path}/kill.ps1');
  try {
    await script.writeAsString(_killScript);
    Hive.init(store.path);
    final storage = StorageService();
    await storage.init(keyDirectoryProvider: () async => store);
    await storage.setSetting(AppConstants.onboardedKey, true);
    app.globalStorageService = storage;
    app.companionAutoStart = false;
    runApp(ProviderScope(overrides: [
      storageServiceProvider.overrideWithValue(storage),
      desktopBridgeProvider.overrideWithValue(createDesktopBridge()),
    ], child: const app.AiGirlfriendApp()));
    await until(() => findElement((e) => e.widget is AvatarDisplay) != null);

    Future<dynamic> js(String text) {
      final dynamic avatar =
          (findElement((e) => e.widget is AvatarDisplay)! as StatefulElement)
              .state;
      return (avatar.windowsController.executeScript(text) as Future<dynamic>)
          .timeout(const Duration(seconds: 3));
    }

    // Seated in her room, frames going out, and this is a page we have not marked yet.
    Future<bool> alive() async {
      try {
        final text = await js('JSON.stringify({ok: !window.__old && !!currentVrm?.expressionManager'
            ' && window.pageHealth() === "ok" && window.roomStatus().active, n: window.renderStats().rendered})');
        final before = jsonDecode(text as String) as Map<String, dynamic>;
        if (before['ok'] != true) return false;
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final after = await js('window.renderStats().rendered') as num;
        return after > (before['n'] as num) + 5;
      } catch (_) {
        return false;
      }
    }

    await until(alive);
    await log('up');
    for (final kind in kinds) {
      await Future<void>.delayed(const Duration(seconds: 1));
      await js('window.__old = true');
      if (kind == 'context') {
        await log('context: ${await js('[...document.querySelectorAll("canvas")].map(c => c.getContext("webgl2"))'
            '.filter(Boolean).map(gl => { gl.getExtension("WEBGL_lose_context").loseContext(); return gl.isContextLost(); }).join()')}');
      } else {
        await log(await powershell(
            script.path, ['-RootPid', '$pid', '-Kind', kind]));
      }
      final watch = Stopwatch()..start();
      await until(alive, timeout: const Duration(seconds: 40));
      await log('$kind: back after ${(watch.elapsedMilliseconds / 1000).toStringAsFixed(1)} s');
    }
    await log('PASS');
  } catch (error) {
    code = 1;
    await log('FAIL $error');
  }
  await Hive.close();
  try {
    store.deleteSync(recursive: true);
  } catch (_) {}
  exit(code);
}
