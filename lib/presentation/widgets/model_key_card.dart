import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/api_keys.dart';
import '../../data/llm_provider.dart';
import '../../domain/character_provider.dart';
import '../../domain/chat_provider.dart';

/// 下拉框里的一个模型。
class ModelOption {
  const ModelOption({
    required this.id,
    required this.name,
    required this.description,
    required this.vendor,
  });

  final String id;
  final String name;
  final String description;

  /// 密钥归属的平台（见 [LlmProvider.vendorNames]）
  final String vendor;

  /// 「自动（免费优先）」：不属于哪家平台，密钥在选具体模型时填。
  const ModelOption.auto(this.description)
      : id = LlmProvider.autoId,
        name = '自动（免费优先）',
        vendor = '';

  bool get isAuto => id == LlmProvider.autoId;

  factory ModelOption.of(LlmProvider provider) => ModelOption(
        id: provider.id,
        name: provider.name,
        description: provider.description,
        vendor: provider.vendor,
      );
}

/// 设置页里的一张“模型 + 密钥”卡片：语言模型、识图模型、语音模型、语音输入
/// 各用一张，排版完全一样。
///
/// 上面一个模型下拉框，下面是这个模型所属平台的密钥输入框。换模型时自动带出
/// 之前给那家平台填过的密钥；这一格没填、但别的用途里填过同一家平台的密钥时，
/// 会沿用并在状态行里说明。
class ModelKeyCard extends ConsumerStatefulWidget {
  const ModelKeyCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.role,
    required this.options,
    required this.selectedId,
    this.onSelected,
    this.onKeySaved,
    this.onTest,
    this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final ModelRole role;
  final List<ModelOption> options;
  final String selectedId;

  /// 换了模型。为 null 时下拉框只读（只有一个选项的用途）。
  final ValueChanged<String>? onSelected;

  /// 密钥保存之后。
  final VoidCallback? onKeySaved;

  /// 测试连接：返回给用户看的结果。为 null 时不显示按钮。
  final Future<String> Function(ModelOption option, String key)? onTest;

  /// 卡片底部的附加内容（比如豆包语音的音色槽位）。
  final Widget? child;

  @override
  ConsumerState<ModelKeyCard> createState() => _ModelKeyCardState();
}

class _ModelKeyCardState extends ConsumerState<ModelKeyCard> {
  final _controller = TextEditingController();
  bool _obscure = true;
  bool _testing = false;
  String? _testResult;

  ModelOption get _option => widget.options.firstWhere(
      (option) => option.id == widget.selectedId,
      orElse: () => widget.options.first);

  ApiKeys get _keys => ApiKeys(ref.read(storageServiceProvider));

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ModelKeyCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedId != widget.selectedId) {
      _load();
      _testResult = null;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 把输入框换成当前模型那家平台实际在用的密钥：这个用途下存过的优先，
  /// 没存过就显示沿用的那把（状态行会说明它是从哪儿来的）。
  void _load() {
    _controller.text =
        _option.isAuto ? '' : _keys.read(widget.role, _option.vendor);
  }

  Future<void> _save() async {
    await _keys.save(widget.role, _option.vendor, _controller.text);
    ref.read(apiKeysVersionProvider.notifier).state++;
    widget.onKeySaved?.call();
    if (!mounted) return;
    setState(() => _testResult = null);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('${widget.title}的密钥已保存'),
      behavior: SnackBarBehavior.floating,
    ));
  }

  Future<void> _test() async {
    final test = widget.onTest;
    if (test == null || _testing) return;
    final typed = _controller.text.trim();
    final key =
        typed.isNotEmpty ? typed : _keys.read(widget.role, _option.vendor);
    final allowEmpty = _option.isAuto ||
        _option.id == LlmProvider.customChatId ||
        _option.id == LlmProvider.customVisionId;
    if (key.isEmpty && !allowEmpty) {
      setState(() => _testResult = '还没有填密钥');
      return;
    }
    setState(() {
      _testing = true;
      _testResult = null;
    });
    String result;
    try {
      result = await test(_option, key);
    } catch (error) {
      result = '连接失败：$error';
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      _testResult = result;
    });
  }

  /// 状态行：密钥是这里填的、沿用的，还是没有。
  ({String text, bool ok}) _status() {
    if (_option.isAuto) {
      return (text: '密钥沿用已经填过的；要补填，先在上面选那个模型', ok: true);
    }
    final typed = _controller.text.trim();
    final resolved = _keys.resolve(widget.role, _option.vendor);
    if (typed != resolved.key) return (text: '有改动，点「保存」后生效', ok: false);
    if (resolved.isEmpty) return (text: '尚未填写密钥', ok: false);
    if (resolved.isOwn) return (text: '已保存', ok: true);
    final vendor = LlmProvider.vendorNames[_option.vendor] ?? _option.vendor;
    return (
      text: resolved.borrowedFrom != null
          ? '沿用「${resolved.borrowedFrom!.label}」里填过的$vendor密钥；想在这里用另一把，直接改了保存'
          : '沿用之前填过的$vendor密钥；想在这里用另一把，直接改了保存',
      ok: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final noteStyle = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: colorScheme.onSurfaceVariant, height: 1.5);
    final option = _option;
    final vendor = LlmProvider.vendorNames[option.vendor] ?? option.vendor;
    final status = _status();
    final onSelected = widget.onSelected;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(widget.icon, color: colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(widget.title,
                      style: Theme.of(context)
                          .textTheme
                          .titleMedium
                          ?.copyWith(fontWeight: FontWeight.w600))),
            ]),
            const SizedBox(height: 4),
            Text(widget.subtitle, style: noteStyle),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: option.id,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '模型'),
              items: [
                for (final item in widget.options)
                  DropdownMenuItem(
                      value: item.id,
                      child: Text(item.name, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: onSelected == null || widget.options.length < 2
                  ? null
                  : (value) {
                      if (value != null && value != widget.selectedId) {
                        onSelected(value);
                      }
                    },
            ),
            const SizedBox(height: 6),
            Text(option.description, style: noteStyle),
            if (!option.isAuto) ...[
              const SizedBox(height: 16),
            TextField(
              controller: _controller,
              obscureText: _obscure,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _save(),
              decoration: InputDecoration(
                labelText: '$vendor API Key',
                hintText: '粘贴$vendor的 API Key',
                suffixIcon: IconButton(
                  icon:
                      Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                  onPressed: () => setState(() => _obscure = !_obscure),
                  tooltip: _obscure ? '显示' : '隐藏',
                ),
              ),
            ),
            ],
            const SizedBox(height: 12),
            Row(children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: status.ok ? AppTheme.primaryColor : AppTheme.textHint,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                  child: Text(status.text,
                      style: TextStyle(
                          fontSize: 12,
                          color: status.ok
                              ? AppTheme.primaryColor
                              : colorScheme.onSurfaceVariant))),
              if (widget.onTest != null) ...[
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _testing ? null : _test,
                  child: _testing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('测试连接'),
                ),
              ],
              if (!option.isAuto) ...[
                const SizedBox(width: 8),
                FilledButton.tonal(onPressed: _save, child: const Text('保存')),
              ],
            ]),
            if (_testResult != null) ...[
              const SizedBox(height: 8),
              Text(_testResult!, style: noteStyle),
            ],
            if (widget.child != null) ...[
              const SizedBox(height: 16),
              widget.child!,
            ],
          ],
        ),
      ),
    );
  }
}
