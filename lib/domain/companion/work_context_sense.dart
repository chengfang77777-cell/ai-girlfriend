import 'package:flutter/foundation.dart';

import '../../data/desktop_bridge.dart';
import 'companion_settings.dart';
import 'screen_journal.dart';
import 'screen_sense.dart';

/// 一次清洗后的工作区原生文本快照。
class WorkContextReading {
  const WorkContextReading({
    required this.time,
    required this.process,
    required this.title,
    this.url = '',
    this.selectedText = '',
    this.focusedText = '',
    this.clipboardText = '',
    this.ocrText = '',
  });

  final DateTime time;
  final String process;
  final String title;
  final String url;
  final String selectedText;
  final String focusedText;
  final String clipboardText;
  final String ocrText;

  /// 提取出的有效正文总长度（用于判断是否足以替代截屏）。
  int get textLength =>
      selectedText.length +
      focusedText.length +
      clipboardText.length +
      ocrText.length;

  bool get hasUsableText => textLength >= 16 || url.isNotEmpty;
}

/// 工作模式原生文本感知：用 Windows UI Automation + 剪贴板 + WinRT 离线 OCR
/// 直接拿到清晰原文与报错，避免把代码/文档压成模糊截图再送云端猜字。
class WorkContextSense {
  WorkContextSense({
    required this.bridge,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final DesktopBridge bridge;
  final DateTime Function() _clock;

  WorkContextReading? _latest;
  WorkContextReading? get latest => _latest;

  String _recentClipboard = '';
  DateTime? _recentClipboardAt;
  DateTime? _lastPollAt;

  static const Duration minPollGap = Duration(seconds: 4);
  static const Duration clipboardTtl = Duration(minutes: 4);
  static const Duration readingTtl = Duration(seconds: 90);

  /// 视觉/设计类软件：这类画面本身是图形而不是纯文字，仍需要发原图看画面。
  static const Set<String> visualApps = {
    'photoshop.exe',
    'figma.exe',
    'blender.exe',
    'illustrator.exe',
    'afterfx.exe',
    'adobe premiere pro.exe',
    'mspaint.exe',
    'paintdotnet.exe',
    'krita.exe',
    'gimp-2.10.exe',
    'clipstudiopaint.exe',
    'acad.exe',
    'photos.exe',
    'pureref.exe',
  };

  static bool isVisualApp(String process) =>
      visualApps.contains(process.trim().toLowerCase());

  /// 用户是否在明确问视觉外观（配色/排版/构图/图片本身）而非文字内容。
  static final _visualAskReg = RegExp(
      r'配色|颜色|构图|排版|好看吗|美观|画得|长什么样|这张图|图标长|图片里|图表|曲线|界面样式|视觉效果');

  static bool asksVisualAppearance(String userText) =>
      _visualAskReg.hasMatch(userText);

  static final List<RegExp> _secretPatterns = [
    // OpenAI / DeepSeek / GitHub / Google / AWS / JWT 风格凭据
    RegExp(r'\b(sk-[A-Za-z0-9_\-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|AIza[A-Za-z0-9_\-]{25,}|AKIA[0-9A-Z]{16})\b'),
    RegExp(r'\bBearer\s+[A-Za-z0-9\-._~+/]+=*', caseSensitive: false),
    RegExp(r'\beyJ[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}\b'),
    // password / secret / token / api_key 键值赋值
    RegExp(
      r'((?:password|passwd|pwd|secret|api[_\-]?key|access[_\-]?token|private[_\-]?key|cookie)\s*[:=]\s*)([^\s,;,"\x27]{4,})',
      caseSensitive: false,
    ),
    RegExp(r'-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z ]*PRIVATE KEY-----'),
    // 32 位以上连续十六进制串（通常是密钥或签名）
    RegExp(r'\b[a-fA-F0-9]{32,}\b'),
  ];

  /// 清理控制字符、脱敏潜在密码/API Key，并裁剪长度。
  static String sanitize(String raw, {int maxChars = 700}) {
    var text = raw.replaceAll('\r', '').trim();
    if (text.isEmpty) return '';
    for (final pattern in _secretPatterns) {
      text = text.replaceAllMapped(pattern, (m) {
        if (m.groupCount >= 2 && m.group(1) != null) {
          return '${m.group(1)}[已脱敏]';
        }
        return '[已脱敏]';
      });
    }
    text = text.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    if (text.length > maxChars) {
      text = '${text.substring(0, maxChars)}…';
    }
    return text;
  }

  void clear() {
    _latest = null;
    _recentClipboard = '';
    _recentClipboardAt = null;
    _lastPollAt = null;
  }

  /// 刷新工作区原生文本（UI Automation + 剪贴板 + 本地离线 OCR）。
  Future<WorkContextReading?> refresh(
    ScreenSnapshot? snapshot,
    CompanionSettings settings, {
    bool force = false,
  }) async {
    if (snapshot == null ||
        settings.paused ||
        snapshot.blocked ||
        snapshot.mode == ScreenMode.quiet ||
        snapshot.mode == ScreenMode.away) {
      return null;
    }
    final now = _clock();
    if (!force &&
        _lastPollAt != null &&
        now.difference(_lastPollAt!) < minPollGap) {
      return _latest;
    }
    _lastPollAt = now;

    final self =
        snapshot.foreground.isSelf || snapshot.foreground.process.isEmpty;
    final process = self ? (_latest?.process ?? '') : snapshot.foreground.process;
    final title = self ? (_latest?.title ?? '') : snapshot.foreground.title;

    // 若前台是隐私屏蔽名单里的应用，绝不读取其文本或剪贴板
    if (process.isNotEmpty && settings.blockedApps.contains(process)) {
      return null;
    }

    try {
      final raw = await bridge.readWorkContext(
        process: process,
        ocrFallback: !isVisualApp(process),
      );
      if (raw == null) return null;

      final cleanClip = sanitize(raw.clipboardText, maxChars: 600);
      if (cleanClip.isNotEmpty) {
        _recentClipboard = cleanClip;
        _recentClipboardAt = now;
      } else if (_recentClipboardAt != null &&
          now.difference(_recentClipboardAt!) > clipboardTtl) {
        _recentClipboard = '';
        _recentClipboardAt = null;
      }

      final reading = WorkContextReading(
        time: now,
        process: process,
        title: title,
        url: sanitize(raw.url, maxChars: 220),
        selectedText: sanitize(raw.selectedText, maxChars: 600),
        focusedText: sanitize(raw.focusedText, maxChars: 700),
        clipboardText: _recentClipboard,
        ocrText: sanitize(raw.ocrText, maxChars: 700),
      );
      if (reading.hasUsableText) {
        _latest = reading;
        return reading;
      }
      return null;
    } catch (error) {
      debugPrint('[WorkContextSense] refresh failed: $error');
      return null;
    }
  }

  /// 是否已有足够清晰的新鲜工作区原生文本（可直接用于回答，不必再等云端识图）。
  bool hasFreshUsableText(DateTime now) {
    final current = _latest;
    if (current == null) return false;
    return now.difference(current.time) <= readingTtl && current.hasUsableText;
  }

  /// 渲染成给语言模型的高精度文本情境块。
  String render(DateTime now) {
    final current = _latest;
    if (current == null || now.difference(current.time) > readingTtl) {
      return '';
    }
    if (!current.hasUsableText) return '';
    final ageSec = now.difference(current.time).inSeconds;
    final ageLabel = ageSec <= 5 ? '刚刚' : '$ageSec秒前';
    final appName = ScreenJournal.friendlyName(current.process);
    final buffer = StringBuffer()
      ..writeln('=== 工作区实时原文（本机原生读取，精准无模糊，$ageLabel）===');
    if (current.process.isNotEmpty) {
      buffer.writeln(
          '- 应用：$appName${current.title.isEmpty ? '' : ' · ${current.title}'}');
    }
    if (current.url.isNotEmpty) {
      buffer.writeln('- 网页地址：${current.url}');
    }
    if (current.selectedText.isNotEmpty) {
      buffer.writeln('- 当前选中文本：\n${current.selectedText}');
    }
    if (current.clipboardText.isNotEmpty &&
        current.clipboardText != current.selectedText) {
      buffer.writeln('- 刚刚复制的片段：\n${current.clipboardText}');
    }
    final body =
        current.focusedText.isNotEmpty ? current.focusedText : current.ocrText;
    if (body.isNotEmpty && body != current.selectedText) {
      buffer.writeln('- 当前窗口正文/终端原文：\n$body');
    }
    return buffer.toString().trim();
  }
}
