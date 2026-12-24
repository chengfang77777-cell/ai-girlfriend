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

  /// 把这句再念一遍
  final VoidCallback? onReplayVoice;

  /// 你随这句话发的图片
  final String? imagePath;
  final bool isSelected;

  /// 是否显示时间。一条回复拆成几条气泡时，只有最后一条带时间。
  final bool showTime;

  /// 出现时是否带淡入上滑。刚刚边写边显示过的回复换成正式气泡时不再动一次。
  final bool animateIn;

  /// 长按 / 右键“复制”时复制的文字；不给则复制这条气泡自己的文字。
  /// 一条回复拆成几条气泡时，复制的是整条回复。
  final String? copyText;

  /// 让她把这句换个说法重说；只有她最新的一条回复给这个回调。
  final VoidCallback? onRegenerate;

  /// 搜索时要标出来的词。
  final String? highlight;

  const ChatBubble({
    super.key,
    required this.message,
    required this.type,
    required this.timestamp,
    this.onCopy,
    this.onDelete,
    this.onReplayVoice,
    this.imagePath,
    this.isSelected = false,
    this.showTime = true,
    this.animateIn = true,
    this.copyText,
    this.onRegenerate,
    this.highlight,
  });

  @override
  State<ChatBubble> createState() => _ChatBubbleState();
}

class _ChatBubbleState extends State<ChatBubble>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  /// 鼠标停在这条上：旁边露出操作按钮（原来只有右键才找得到）
  bool _hover = false;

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
                    size: 18, color: AppTheme.textSecondary),
                const SizedBox(width: 8),
                const Text('再念一遍'),
              ],
            ),
          ),
        if (widget.onRegenerate != null)
          PopupMenuItem<String>(
            value: 'again',
            child: Row(
              children: [
                Icon(Icons.refresh_rounded,
                    size: 18, color: AppTheme.textSecondary),
                const SizedBox(width: 8),
                const Text('让她重说一句'),
              ],
            ),
          ),
        PopupMenuItem<String>(
          value: 'copy',
          child: Row(
            children: [
              Icon(Icons.copy_rounded, size: 18, color: AppTheme.textSecondary),
              const SizedBox(width: 8),
              const Text('复制'),
            ],
          ),
        ),
        PopupMenuItem<String>(
          value: 'delete',
          child: Row(
            children: [
              Icon(Icons.delete_outline_rounded,
                  size: 18, color: AppTheme.angry),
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
      } else if (value == 'again') {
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

  /// 消息文字；搜索时把命中的词标出来。
  Widget _buildText(bool isUser) {
    final style = TextStyle(
      fontSize: 14,
      color: isUser ? AppTheme.bubbleUserText : AppTheme.bubbleAiText,
      height: 1.6,
    );
    final word = widget.highlight?.trim().toLowerCase() ?? '';
    final text = widget.message;
    final lower = text.toLowerCase();
    // 个别字符转小写后长度会变，位置对不上，这种就不标
    if (word.isEmpty || lower.length != text.length || !lower.contains(word)) {
      return Text(text, style: style);
    }
    final spans = <TextSpan>[];
    var from = 0;
    for (var at = lower.indexOf(word);
        at >= 0;
        at = lower.indexOf(word, from)) {
      if (at > from) spans.add(TextSpan(text: text.substring(from, at)));
      from = at + word.length;
      spans.add(TextSpan(
          text: text.substring(at, from),
          style: const TextStyle(
              backgroundColor: Color(0xFFFFD66B), color: Color(0xFF1C1C1E))));
    }
    if (from < text.length) spans.add(TextSpan(text: text.substring(from)));
    return Text.rich(TextSpan(children: spans), style: style);
  }

  /// 你发的图片：点开看大图。文件不在了就不显示。
  Widget _buildImage(String path) {
    final file = File(path);
    if (!file.existsSync()) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => showDialog<void>(
            context: context,
            builder: (_) => Dialog(
              clipBehavior: Clip.antiAlias,
              child: InteractiveViewer(child: Image.file(file)),
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220, maxHeight: 220),
              child: Image.file(file, fit: BoxFit.cover),
            ),
          ),
        ),
      ),
    );
  }

  /// 气泡旁边的“···”：点开和右键是同一个菜单。
  Widget _buildMoreButton() => IgnorePointer(
        ignoring: !_hover,
        child: AnimatedOpacity(
          opacity: _hover ? 1 : 0,
          duration: const Duration(milliseconds: 120),
          child: Builder(
            builder: (context) => Tooltip(
              message: '更多操作',
              child: InkResponse(
                radius: 16,
                onTap: () {
                  final box = context.findRenderObject()! as RenderBox;
                  _showActions(
                      box.localToGlobal(box.size.bottomLeft(Offset.zero)));
                },
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(Icons.more_horiz_rounded,
                      size: 17, color: AppTheme.textSecondary),
                ),
              ),
            ),
          ),
        ),
      );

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
            child: MouseRegion(
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: Row(
                mainAxisAlignment:
                    isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
                children: [
                  if (isUser) _buildMoreButton(),
                  Flexible(
                      child: GestureDetector(
                    onLongPressStart: (details) =>
                        _showActions(details.globalPosition),
                    onSecondaryTapDown: (details) =>
                        _showActions(details.globalPosition),
                    child: Container(
                      constraints:
                          BoxConstraints(maxWidth: (panelWidth - 24) * 0.86),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 15, vertical: 10),
                      decoration: BoxDecoration(
                        // 她的话是半透明白，你的话带一点主色；都不描粗边
                        color: isUser ? AppTheme.bubbleUser : AppTheme.bubbleAi,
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
                                  : AppTheme.bubbleAiBorder,
                          width: widget.isSelected ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (widget.imagePath case final path?
                              when path.isNotEmpty)
                            _buildImage(path),
                          _buildText(isUser),
                          if (widget.showTime) ...[
                            const SizedBox(height: 4),
                            Text(
                              _formatTime(widget.timestamp),
                              style: TextStyle(
                                  fontSize: 10,
                                  color: isUser
                                      ? Colors.white.withOpacity(.72)
                                      : AppTheme.textSecondary),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )),
                  if (!isUser) _buildMoreButton(),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }
}
