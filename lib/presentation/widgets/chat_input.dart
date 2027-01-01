import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme.dart';
import 'press_scale.dart';

/// Chat input widget with rounded text field and send button.
///
/// Supports optional image attachment (file pick + Ctrl+V paste) and stopping
/// an active streaming generation via [onStop].
class ChatInput extends StatefulWidget {
  final ValueChanged<String>? onSend;
  final void Function(String text, Uint8List? imageBytes)? onSendWithImage;
  final Future<Uint8List?> Function()? onPickImage;
  final Future<Uint8List?> Function()? onPasteImage;
  final VoidCallback? onStop;
  final bool isLoading;
  final String? errorMessage;
  final TextEditingController? controller;

  /// 输入框的焦点；不给时自己管。主页用它在按快捷键后把焦点还回来。
  final FocusNode? focusNode;

  /// 她正在说话时，发送按钮左边多一个“停下”
  final VoidCallback? onStopSpeaking;

  /// 输入框和发送按钮之间的麦克风
  final Widget? mic;

  const ChatInput({
    super.key,
    this.onSend,
    this.onSendWithImage,
    this.onPickImage,
    this.onPasteImage,
    this.onStop,
    this.isLoading = false,
    this.errorMessage,
    this.controller,
    this.focusNode,
    this.onStopSpeaking,
    this.mic,
  });

  @override
  State<ChatInput> createState() => _ChatInputState();
}

class _ChatInputState extends State<ChatInput> with WidgetsBindingObserver {
  late TextEditingController _controller;
  late FocusNode _focusNode;
  Uint8List? _pendingImage;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? TextEditingController();
    _focusNode = widget.focusNode ?? FocusNode();
    _controller.addListener(_onTextChanged);
    _focusNode.addListener(_onFocusChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  void _onTextChanged() => setState(() {});

  @override
  void didUpdateWidget(covariant ChatInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == widget.controller) return;
    final previousValue = _controller.value;
    _controller.removeListener(_onTextChanged);
    if (oldWidget.controller == null) _controller.dispose();
    _controller =
        widget.controller ?? TextEditingController.fromValue(previousValue);
    _controller.addListener(_onTextChanged);
  }

  void _onFocusChanged() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Let the desktop FocusManager restore its suspended control first.
    Future.microtask(() {
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          ModalRoute.of(context)?.isCurrent == false) {
        return;
      }
      // Restore an idle chat, without taking focus from another control.
      final primaryFocus = FocusManager.instance.primaryFocus;
      if (primaryFocus == null || primaryFocus is FocusScopeNode) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusNode.removeListener(_onFocusChanged);
    _controller.removeListener(_onTextChanged);
    if (widget.controller == null) _controller.dispose();
    if (widget.focusNode == null) _focusNode.dispose();
    super.dispose();
  }

  bool get _canSend =>
      (_controller.text.trim().isNotEmpty || _pendingImage != null) &&
      !widget.isLoading;

  void _sendMessage() {
    if (!_canSend) return;
    final rawText = _controller.text.trim();
    final image = _pendingImage;
    final text = rawText.isNotEmpty ? rawText : '你看这张图';

    HapticFeedback.lightImpact();
    if (widget.onSendWithImage != null) {
      widget.onSendWithImage!(text, image);
    } else {
      widget.onSend?.call(text);
    }
    _controller.clear();
    if (_pendingImage != null) {
      setState(() => _pendingImage = null);
    }
    // 保持输入框焦点
    _focusNode.requestFocus();
  }

  Future<void> _handlePickImage() async {
    final picker = widget.onPickImage;
    if (picker == null || widget.isLoading) return;
    final bytes = await picker();
    if (!mounted || bytes == null || bytes.isEmpty) return;
    setState(() => _pendingImage = bytes);
    _focusNode.requestFocus();
  }

  Future<bool> _handlePasteImageIfPresent() async {
    final paster = widget.onPasteImage;
    if (paster == null || widget.isLoading) return false;
    final bytes = await paster();
    if (!mounted || bytes == null || bytes.isEmpty) return false;
    setState(() => _pendingImage = bytes);
    return true;
  }

  /// Ctrl+V 时剪贴板里是图片就当附件，是文字就照常粘贴。
  Widget _pasteImages(Widget child) {
    if (widget.onPasteImage == null) return child;
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.keyV, control: true):
            PasteTextIntent(SelectionChangedCause.keyboard),
      },
      child: Actions(
        actions: {
          PasteTextIntent: CallbackAction<PasteTextIntent>(onInvoke: (_) {
            unawaited(_paste());
            return null;
          }),
        },
        child: child,
      ),
    );
  }

  Future<void> _paste() async {
    if (await _handlePasteImageIfPresent()) return;
    final clip = (await Clipboard.getData('text/plain'))?.text;
    if (clip == null || clip.isEmpty || !mounted) return;
    final value = _controller.value;
    final selection = value.selection.isValid
        ? value.selection
        : TextSelection.collapsed(offset: value.text.length);
    _controller.value = TextEditingValue(
      text: value.text.replaceRange(selection.start, selection.end, clip),
      selection:
          TextSelection.collapsed(offset: selection.start + clip.length),
    );
  }

  @override
  Widget build(BuildContext context) {
    // 背景交给外层的玻璃面板，这里只排版
    return Padding(
      padding: EdgeInsets.only(
        left: 10,
        right: 10,
        top: 10,
        bottom: MediaQuery.of(context).padding.bottom + 10,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Error message
          if (widget.errorMessage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                widget.errorMessage!,
                style: TextStyle(
                  color: AppTheme.angry,
                  fontSize: 12,
                ),
              ),
            ),
          if (_pendingImage != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.memory(
                        _pendingImage!,
                        width: 72,
                        height: 72,
                        fit: BoxFit.cover,
                      ),
                    ),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: GestureDetector(
                        onTap: () => setState(() => _pendingImage = null),
                        child: Container(
                          width: 20,
                          height: 20,
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.close,
                              size: 13, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (widget.onPickImage != null) ...[
                SizedBox(
                  width: 40,
                  height: 46,
                  child: IconButton(
                    tooltip: '发送图片（也支持 Ctrl+V 粘贴截图）',
                    onPressed: widget.isLoading ? null : _handlePickImage,
                    icon: Icon(Icons.add_photo_alternate_outlined,
                        size: 21, color: AppTheme.textSecondary),
                  ),
                ),
                const SizedBox(width: 2),
              ],
              // Text input field
              Expanded(
                child: _pasteImages(Container(
                  constraints: const BoxConstraints(maxHeight: 120),
                  decoration: BoxDecoration(
                    color: AppTheme.isDark
                        ? const Color(0x24FFFFFF)
                        : const Color(0x9EFFFFFF),
                    borderRadius: BorderRadius.circular(23),
                    border: Border.all(
                      color: _focusNode.hasFocus
                          ? AppTheme.primaryColor.withOpacity(.45)
                          : Colors.transparent,
                      width: 1.2,
                    ),
                  ),
                  child: TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    autofocus: true,
                    maxLines: null,
                    textInputAction: TextInputAction.send,
                    keyboardType: TextInputType.text,
                    decoration: InputDecoration(
                      hintText: '输入消息',
                      hintStyle: TextStyle(
                        color: AppTheme.textHint,
                        fontSize: 15,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 13,
                      ),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                    ),
                    textCapitalization: TextCapitalization.sentences,
                    // The default send action unfocuses before onSubmitted,
                    // including when a blank/loading draft cannot be sent.
                    onEditingComplete: _controller.clearComposing,
                    onSubmitted: (_) => _sendMessage(),
                    // Blank desktop clicks should not end typing. Other
                    // fields and routes still request their own focus normally.
                    onTapOutside: (_) {},
                    style: TextStyle(
                      fontSize: 15,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                )),
              ),
              if (widget.mic != null) ...[
                const SizedBox(width: 4),
                widget.mic!,
                const SizedBox(width: 4),
              ] else
                const SizedBox(width: 8),
              if (widget.onStopSpeaking != null) ...[
                SizedBox(
                  width: 46,
                  height: 46,
                  child: IconButton.filledTonal(
                      tooltip: '停止朗读（Esc）',
                      onPressed: widget.onStopSpeaking,
                      icon: const Icon(Icons.stop_rounded, size: 22)),
                ),
                const SizedBox(width: 8),
              ],
              // Send button
              PressScale(
                pressed: .84,
                enabled: _canSend || (widget.isLoading && widget.onStop != null),
                child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOut,
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: widget.isLoading && widget.onStop != null
                      ? AppTheme.accentRose
                      : _canSend
                          ? AppTheme.send
                          : AppTheme.send.withOpacity(.22),
                  shape: BoxShape.circle,
                ),
                child: Tooltip(
                  message:
                      widget.isLoading && widget.onStop != null ? '停止生成' : '发送消息',
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: widget.isLoading && widget.onStop != null
                          ? widget.onStop
                          : (_canSend ? _sendMessage : null),
                      child: Center(
                        // 箭头和停止键换着转一下，不是硬切
                        child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 220),
                        switchInCurve: Curves.easeOutBack,
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(
                                scale: animation,
                                child: RotationTransition(
                                    turns: Tween<double>(begin: -.12, end: 0)
                                        .animate(animation),
                                    child: child)),
                        child: widget.isLoading && widget.onStop != null
                            ? const Icon(Icons.stop_rounded,
                                key: ValueKey('stop'),
                                color: Colors.white, size: 22)
                            : widget.isLoading
                            ? SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    AppTheme.textSecondary,
                                  ),
                                ),
                              )
                            : Icon(
                                Icons.arrow_upward_rounded,
                                color: _canSend
                                    ? Colors.white
                                    : AppTheme.send.withOpacity(.75),
                                size: 22,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
