import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../data/desktop_bridge.dart';
import '../../domain/companion/voice_input.dart';

/// 设置里的「麦克风」：选哪一个，当场试音量。
class MicTile extends StatefulWidget {
  const MicTile({
    super.key,
    required this.bridge,
    required this.voice,
    required this.selected,
    required this.onSelected,
  });

  final DesktopBridge bridge;
  final VoiceInput voice;

  /// 选中的设备编号，空串是系统默认
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  State<MicTile> createState() => _MicTileState();
}

class _MicTileState extends State<MicTile> {
  /// 测这么久自己停下
  static const _testFor = Duration(seconds: 15);

  /// 这么久还没声音就下结论
  static const _giveUp = Duration(seconds: 3);

  /// 说话时该有的音量
  static const _clearRms = 300.0;

  List<MicDevice> _devices = const [];
  bool _testing = false;
  double _level = 0;
  double _peak = 0;
  bool _waitedLong = false;
  String? _result;
  Timer? _stopTimer;
  Timer? _giveUpTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final devices = await widget.bridge.micDevices();
    if (mounted) setState(() => _devices = devices);
  }

  MicDevice? get _current =>
      _devices.where((d) => d.id == widget.selected).firstOrNull ??
      _devices.where((d) => d.isDefault).firstOrNull;

  Future<void> _start() async {
    setState(() {
      _testing = true;
      _level = _peak = 0;
      _waitedLong = false;
      _result = null;
    });
    _giveUpTimer = Timer(_giveUp, () {
      if (mounted) setState(() => _waitedLong = true);
    });
    _stopTimer = Timer(_testFor, _stop);
    // 刚才可能在 Windows 里取消了静音、插上了耳机
    unawaited(_refresh());
    final ok = await widget.voice.startTest((rms) {
      if (!mounted || !_testing) return;
      setState(() {
        _level = rms;
        _peak = math.max(_peak, rms);
      });
    });
    if (!mounted) {
      await widget.voice.stopTest();
    } else if (!ok) {
      _end('麦克风打不开，请检查连接和 Windows 的麦克风权限');
    }
  }

  void _stop() {
    final verdict = _verdict;
    _end(verdict == _talk ? null : verdict);
  }

  void _end(String? result) {
    _stopTimer?.cancel();
    _giveUpTimer?.cancel();
    unawaited(widget.voice.stopTest());
    if (mounted) {
      setState(() {
        _testing = false;
        _result = result;
      });
    }
  }

  static const _talk = '请对着麦克风说一句话';

  String get _verdict {
    if (_peak >= _clearRms) return '收音正常';
    if (!_waitedLong) return _talk;
    if (_peak < VoiceInput.silentRms) {
      return _current?.muted ?? false
          ? '该麦克风在 Windows 中处于静音状态，请在系统声音设置中取消静音'
          : '没有收到声音，请检查耳机的静音开关，或更换麦克风';
    }
    return '音量偏低，请靠近麦克风，或在 Windows 声音设置中调高输入音量';
  }

  void _choose(String? id) {
    if (id == null || id == widget.selected) return;
    if (_testing) _end(null);
    setState(() => _result = null);
    widget.onSelected(id);
  }

  @override
  void dispose() {
    _stopTimer?.cancel();
    _giveUpTimer?.cancel();
    if (_testing) unawaited(widget.voice.stopTest());
    super.dispose();
  }

  /// 音量换成进度条的长度：耳语到大声说话大约是 -60～-10 分贝。
  static double _bar(double rms) {
    if (rms <= 0) return 0;
    final db = 20 * math.log(rms / 32768) / math.ln10;
    return ((db + 60) / 50).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final standard = _devices.where((d) => d.isDefault).firstOrNull;
    final missing = widget.selected.isNotEmpty &&
        !_devices.any((d) => d.id == widget.selected);
    final note = _testing ? _verdict : _result;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ListTile(
        leading: const Icon(Icons.mic_none_rounded),
        title: const Text('麦克风'),
        subtitle: Text(missing && _devices.isNotEmpty
            ? '所选设备未连接，当前使用系统默认设备'
            : '按键说话和开放麦使用的录音设备'),
        trailing: OutlinedButton(
          key: const ValueKey('mic-test'),
          onPressed: _testing ? _stop : _start,
          child: Text(_testing ? '停止' : '测试'),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(56, 0, 24, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DropdownButton<String>(
            key: const ValueKey('mic-device'),
            isExpanded: true,
            value: widget.selected,
            onTap: _refresh,
            items: [
              DropdownMenuItem(
                  value: '',
                  child: Text(
                      standard == null ? '系统默认' : '系统默认（${standard.name}）',
                      overflow: TextOverflow.ellipsis)),
              for (final device in _devices)
                DropdownMenuItem(
                    value: device.id,
                    child: Text(device.name, overflow: TextOverflow.ellipsis)),
              if (missing)
                DropdownMenuItem(
                    value: widget.selected, child: const Text('未连接的设备')),
            ],
            onChanged: _choose,
          ),
          if (_testing) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                  key: const ValueKey('mic-level'),
                  value: _bar(_level),
                  minHeight: 8,
                  color: colors.primary,
                  backgroundColor: colors.primary.withOpacity(.14)),
            ),
          ],
          if (note != null) ...[
            const SizedBox(height: 8),
            Text(note,
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
          ],
        ]),
      ),
    ]);
  }
}
