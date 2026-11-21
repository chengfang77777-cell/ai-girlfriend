import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme.dart';

/// Message type enum for chat bubble styling
enum MessageType {
  user,
  ai,
}

/// Chat bubble widget for displaying chat messages.
///
/// Messages size themselves against their chat panel, with a timestamp and
/// a long-press / secondary-click menu for copy and delete.
class ChatBubble extends StatefulWidget {
  final String message;
  final MessageType type;
  final DateTime timestamp;
  final VoidCallback? onCopy;
  final VoidCallback? onDelete;
  final VoidCallback? onReplayVoice;
  final VoidCallback? onRegenerate;
  final String? imagePath;
  final bool isSelected;

  /// 是否显示时间。一条回复拆成几条气泡时，只有最后一条带时间。
  final bool showTime;

  /// 出现时是否带淡入上滑。刚刚边写边显示过的回复换成正式气泡时不再动一次。
  final bool animateIn;

  /// 长按 / 右键“复制”时复制的文字；不给则复制这条气泡自己的文字。
  /// 一条回复拆成几条气泡时，复制的是整条回复。
  final String? copyText;

  const ChatBubble({
    super.key,
    required this.message,
    required this.type,
    required this.timestamp,
    this.onCopy,
    this.onDelete,
    this.onReplayVoice,
    this.onRegenerate,
    this.imagePath,
    this.isSelected = false,
    this.showTime = true,
    this.animateIn = true,
    this.copyText,
  });

  @override
  State<ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<ChatBubble>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      duration: const Duration(milliseconds: 300),
      vsync: this,
    );
    _fadeAnim = CurvedAnimation(parent: _animController, curve: Curves.easeOut);
    _slideAnim = Tween<Offset>(
      begin: const Offset(0, 0.3),
      end: Offset.zero,
    ).animate(
        CurvedAnimation(parent: _animController, curve: Curves.easeOutCubic));
    if (widget.animateIn) {
      _animController.forward();
    } else {
      _animController.value = 1;
    }
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  String _formatTime(DateTime time) {
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  void _showActions(Offset globalPosition) {
    HapticFeedback.mediumImpact();
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final position = overlay.globalToLocal(globalPosition);
    showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(position.dx, position.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: [
        if (widget.onReplayVoice != null)
          PopupMenuItem<String>(
            value: 'replay',
            child: Row(
              children: [
                Icon(Icons.volume_up_outlined,
                    size: 18, color: Colors.grey[700]),
                const SizedBox(width: 8),
                const Text('朗读语音'),
              ],
            ),
          ),
        if (widget.onRegenerate != null)
          PopupMenuItem<String>(
            value: 'regenerate',
            child: Row(
              children: [
                Icon(Icons.refresh_rounded, size: 18, color: Colors.grey[700]),
                const SizedBox(width: 8),
                const Text('重新生成'),
              ],
            ),
          ),
        PopupMenuItem<String>(
          value: 'copy',
          child: Row(
            children: [
              Icon(Icons.copy, size: 18, color: Colors.grey[600]),
              const SizedBox(width: 8),
              const Text('复制'),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'delete',
          child: Row(
            children: [
              Icon(Icons.delete_outline, size: 18, color: Colors.red[400]),
              const SizedBox(width: 8),
              const Text('删除'),
            ],
          ),
        ),
      ],
    ).then((value) {
      if (!mounted) return;
      if (value == 'replay') {
        widget.onReplayVoice?.call();
      } else if (value == 'regenerate') {
        widget.onRegenerate?.call();
      } else if (value == 'copy') {
        Clipboard.setData(
            ClipboardData(text: widget.copyText ?? widget.message));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('已复制到剪贴板'),
            duration: Duration(seconds: 1),
          ),
        );
        widget.onCopy?.call();
      } else if (value == 'delete') {
        // 由上层数据源负责删除并刷新列表，避免本地状态与数据源不同步导致消息闪现
        widget.onDelete?.call();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isUser = widget.type == MessageType.user;
    return LayoutBuilder(builder: (context, constraints) {
      final panelWidth = constraints.hasBoundedWidth
          ? constraints.maxWidth
          : MediaQuery.sizeOf(context).width;
      return FadeTransition(
        opacity: _fadeAnim,
        child: SlideTransition(
          position: _slideAnim,
          child: Padding(
            // 同一条回复拆出来的几条气泡挨得近一些
            padding: EdgeInsets.fromLTRB(12, 6, 12, widget.showTime ? 6 : 0),
            child: Align(
              alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
              child: GestureDetector(
                onLongPressStart: (details) =>
                    _showActions(details.globalPosition),
                onSecondaryTapDown: (details) =>
                    _showActions(details.globalPosition),
                child: Container(
                  constraints:
                      BoxConstraints(maxWidth: (panelWidth - 24) * 0.88),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                  decoration: BoxDecoration(
                    // 她的话是半透明白，你的话带一点主色；都不描粗边
                    color: isUser
                        ? AppTheme.bubbleUser.withOpacity(.92)
                        : Colors.white.withOpacity(.74),
                    borderRadius: BorderRadius.only(
                      topLeft: const Radius.circular(20),
                      topRight: const Radius.circular(20),
                      bottomLeft: Radius.circular(isUser ? 20 : 6),
                      bottomRight: Radius.circular(isUser ? 6 : 20),
                    ),
                    border: Border.all(
                      color: widget.isSelected
                          ? AppTheme.primaryColor
                          : isUser
                              ? Colors.transparent
                              : Colors.white.withOpacity(.85),
                      width: widget.isSelected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.imagePath != null &&
                          widget.imagePath!.isNotEmpty &&
                          File(widget.imagePath!).existsSync())
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: GestureDetector(
                            onTap: () => showDialog<void>(
                              context: context,
                              builder: (ctx) => Dialog(
                                child: InteractiveViewer(
                                  child: Image.file(File(widget.imagePath!)),
                                ),
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 220,
                                  maxHeight: 220,
                                ),
                                child: Image.file(
                                  File(widget.imagePath!),
                                  fit: BoxFit.cover,
                                ),
                              ),
                            ),
                          ),
                        ),
                      Text(
                        widget.message,
                        style: TextStyle(
                          fontSize: 14,
                          color: isUser
                              ? AppTheme.bubbleUserText
                              : AppTheme.bubbleAiText,
                          height: 1.6,
                        ),
                      ),
                      if (widget.showTime) ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _formatTime(widget.timestamp),
                              style: TextStyle(
                                  fontSize: 10,
                                  color: isUser
                                      ? Colors.white.withOpacity(.6)
                                      : AppTheme.textSecondary),
                            ),
                            if (!isUser && widget.onReplayVoice != null) ...[
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: widget.onReplayVoice,
                                child: Icon(Icons.volume_up_outlined,
                                    size: 13, color: AppTheme.textSecondary),
                              ),
                            ],
                            if (!isUser && widget.onRegenerate != null) ...[
                              const SizedBox(width: 6),
                              InkWell(
                                onTap: widget.onRegenerate,
                                child: Icon(Icons.refresh_rounded,
                                    size: 13, color: AppTheme.textSecondary),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    });
  }
}
