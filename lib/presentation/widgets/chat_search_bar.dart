import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme.dart';
import 'glass.dart';

/// 聊天面板里的查找条：输入就找，回车 / 上下按钮在命中之间跳，Esc 关掉。
class ChatSearchBar extends StatelessWidget {
  const ChatSearchBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.total,
    required this.current,
    required this.onChanged,
    required this.onOlder,
    required this.onNewer,
    required this.onClose,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// 命中多少条、现在停在第几条（从 0 数）
  final int total;
  final int current;
  final ValueChanged<String> onChanged;
  final VoidCallback onOlder;
  final VoidCallback onNewer;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final empty = controller.text.trim().isEmpty;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): onClose,
        const SingleActivator(LogicalKeyboardKey.arrowUp): onOlder,
        const SingleActivator(LogicalKeyboardKey.arrowDown): onNewer,
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(children: [
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              autofocus: true,
              onChanged: onChanged,
              onSubmitted: (_) {
                onOlder();
                focusNode.requestFocus();
              },
              style: TextStyle(fontSize: 14, color: AppTheme.textPrimary),
              decoration: InputDecoration(
                isDense: true,
                hintText: '在你们的聊天里找',
                prefixIcon: const Icon(Icons.search_rounded, size: 19),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
                empty
                    ? ''
                    : total == 0
                        ? '没找到'
                        : '${current + 1} / $total',
                style:
                    TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
          ),
          GlassIconButton(
              tooltip: '更早的一条（回车）',
              size: 32,
              icon: Icons.keyboard_arrow_up_rounded,
              onPressed: current + 1 < total ? onOlder : null),
          GlassIconButton(
              tooltip: '更近的一条',
              size: 32,
              icon: Icons.keyboard_arrow_down_rounded,
              onPressed: current > 0 && total > 0 ? onNewer : null),
          GlassIconButton(
              tooltip: '关闭查找（Esc）',
              size: 32,
              icon: Icons.close_rounded,
              onPressed: onClose),
        ]),
      ),
    );
  }
}
