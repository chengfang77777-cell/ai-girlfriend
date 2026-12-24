import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// 统一的二次确认。[danger] 为 true 时确认按钮是红色。
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  bool danger = false,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Text(message)),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消')),
        TextButton(
            autofocus: true,
            onPressed: () => Navigator.of(ctx).pop(true),
            style: danger
                ? TextButton.styleFrom(foregroundColor: AppTheme.angry)
                : null,
            child: Text(confirmLabel)),
      ],
    ),
  );
  return confirmed == true;
}
