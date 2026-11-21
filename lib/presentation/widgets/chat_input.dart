import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/theme.dart';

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
    _focusNode = FocusNode();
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
    _focusNode.dispose();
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
                  color: Colors.red[400],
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
                    icon: const Icon(Icons.add_photo_alternate_outlined,
                        size: 21, color: AppTheme.textSecondary),
                  ),
                ),
                const SizedBox(width: 2),
              ],
              // Text input field
              Expanded(
                child: Shortcuts(
                  shortcuts: widget.onPasteImage == null
                      ? const <ShortcutActivator, Intent>{}
                      : const {
                          SingleActivator(LogicalKeyboardKey.keyV,
                              control: true): PasteTextIntent(
                              SelectionChangedCause.keyboard),
                        },
                  child: Actions(
                    actions: {
                      if (widget.onPasteImage != null)
                        PasteTextIntent: CallbackAction<PasteTextIntent>(
                          onInvoke: (intent) {
                            _handlePasteImageIfPresent().then((handled) async {
                              if (handled || !mounted) return;
                              final data =
                                  await Clipboard.getData('text/plain');
                              final clip = data?.text;
                              if (clip == null || clip.isEmpty || !mounted) {
                                return;
                              }
                              final val = _controller.value;
                              final sel = val.selection.isValid
                                  ? val.selection
                                  : TextSelection.collapsed(
                                      offset: val.text.length);
                              final nextText = val.text
                                  .replaceRange(sel.start, sel.end, clip);
                              _controller.value = TextEditingValue(
                                text: nextText,
                                selection: TextSelection.collapsed(
                                    offset: sel.start + clip.length),
                              );
                            });
                            return null;
                          },
                        ),
                    },
                    child: Container(
                      constraints: const BoxConstraints(maxHeight: 120),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(.62),
                        borderRadius: BorderRadius.circular(23),
                        border: Border.all(
                          color: _focusNode.hasFocus
                              ? AppTheme.primaryColor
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
                        decoration: const InputDecoration(
                          hintText: '说点什么吧...',
                          hintStyle: TextStyle(
                            color: AppTheme.textHint,
                            fontSize: 15,
                          ),
                          contentPadding: EdgeInsets.symmetric(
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
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Send / Stop button
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: widget.isLoading && widget.onStop != null
                      ? AppTheme.accentRose
                      : _canSend
                          ? AppTheme.primaryColor
                          : const Color(0x29787880),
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
                        child: widget.isLoading
                            ? (widget.onStop != null
                                ? const Icon(Icons.stop_rounded,
                                    color: Colors.white, size: 22)
                                : const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                      valueColor: AlwaysStoppedAnimation<Color>(
                                        Colors.white,
                                      ),
                                    ),
                                  ))
                            : const Icon(
                                Icons.arrow_upward_rounded,
                                color: Colors.white,
                                size: 22,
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
