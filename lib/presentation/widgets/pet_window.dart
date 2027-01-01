import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../domain/companion/companion_settings.dart';
import '../../domain/companion/pet_layout.dart';
import 'glass.dart';

/// 去掉背景的桌宠：桌面上只有她，按住她就能拖走，滚轮改大小，右键出菜单。
/// 鼠标移上来才在头顶露出一条小按钮；她说的话、番茄钟也在头顶。
class PetWindow extends StatefulWidget {
  const PetWindow({
    super.key,
    required this.layout,
    required this.hidden,
    required this.petBox,
    required this.controls,
    required this.avatar,
    required this.bubble,
    required this.clock,
    required this.chat,
    required this.recording,
    required this.sizeCm,
    required this.onRegions,
    required this.onDrag,
    required this.onMenu,
    required this.onResize,
    required this.onBig,
    required this.onHide,
    required this.onPanel,
    this.onMic,
  });

  final PetLayout layout;

  /// 窗口四边伸到屏幕外的部分
  final EdgeInsets hidden;

  /// 页面报上来的、她此刻在画面里占的范围；还没报时为空
  final Rect petBox;
  final bool controls;
  final Widget avatar;

  /// 头顶气泡里的话
  final Widget bubble;

  /// 番茄钟还剩多少，没在计时时为 null
  final Widget? clock;

  /// 输入框
  final Widget chat;
  final bool recording;
  final double sizeCm;

  /// 哪些地方能点，变了就告诉系统
  final ValueChanged<List<Rect>> onRegions;

  /// `start` / `move` / `end`
  final ValueChanged<String> onDrag;
  final VoidCallback onMenu;
  final void Function({double? cm, double factor}) onResize;
  final VoidCallback onBig, onHide;

  /// 输入框、大小滑块开着没有：开着时别急着把按钮收起来
  final ValueChanged<bool> onPanel;
  final VoidCallback? onMic;

  @override
  State<PetWindow> createState() => _PetWindowState();
}

enum _Panel { none, chat, size }

class _PetWindowState extends State<PetWindow> {
  _Panel _panel = _Panel.none;
  Offset? _press;
  bool _dragging = false;
  bool _over = false;

  static const _barHeight = 40.0, _gap = 8.0;

  @override
  void didUpdateWidget(PetWindow old) {
    super.didUpdateWidget(old);
    if (old.controls && !widget.controls) _panel = _Panel.none;
  }

  Rect get _body {
    final layout = widget.layout;
    final box = widget.petBox.isEmpty
        ? layout.figure
        : widget.petBox.shift(layout.stage.topLeft);
    // 再小也要好点中
    return Rect.fromCenter(
        center: box.center,
        width: max(box.width, 36),
        height: max(box.height, 48));
  }

  bool get _above => widget.layout.above(widget.hidden);

  /// 按钮那一块占的地方，连着她的头顶（中间不留缝，鼠标移过去不会断）
  Rect get _controlsArea {
    final layout = widget.layout, hidden = widget.hidden;
    final tall = _barHeight +
        _gap +
        switch (_panel) { _Panel.none => 0, _Panel.chat => 130, _Panel.size => 52 };
    final left = hidden.left, right = layout.window.width - hidden.right;
    return _above
        ? Rect.fromLTRB(left, layout.figure.top - tall, right, layout.figure.top)
        : Rect.fromLTRB(
            left, layout.figure.bottom, right, layout.figure.bottom + tall);
  }

  void _toggle(_Panel panel) {
    setState(() => _panel = _panel == panel ? _Panel.none : panel);
    widget.onPanel(_panel != _Panel.none);
  }

  void _endDrag() {
    _press = null;
    if (!_dragging) return;
    setState(() => _dragging = false);
    widget.onDrag('end');
  }

  Widget _figure() => MouseRegion(
        cursor: _dragging
            ? SystemMouseCursors.grabbing
            : _over
                ? SystemMouseCursors.grab
                : MouseCursor.defer,
        opaque: false,
        onHover: (event) {
          final over = _body
              .shift(-widget.layout.stage.topLeft)
              .contains(event.localPosition);
          if (over != _over) setState(() => _over = over);
        },
        child: Listener(
          // 摸头、戳脸还是页面自己认：这里只看有没有拖起来
          behavior: HitTestBehavior.translucent,
          onPointerDown: (event) {
            if (event.buttons == kSecondaryButton) return widget.onMenu();
            if (event.buttons == kPrimaryButton) _press = event.position;
          },
          onPointerMove: (event) {
            final press = _press;
            if (press == null) return;
            if (!_dragging) {
              if ((event.position - press).distance < 4) return;
              setState(() => _dragging = true);
              widget.onDrag('start');
            }
            widget.onDrag('move');
          },
          onPointerUp: (_) => _endDrag(),
          onPointerCancel: (_) => _endDrag(),
          onPointerSignal: (event) {
            if (event is PointerScrollEvent && event.scrollDelta.dy != 0) {
              widget.onResize(
                  factor: exp(-event.scrollDelta.dy.clamp(-240, 240) * .0012));
            }
          },
        ),
      );

  Widget _sizePanel() {
    const low = CompanionSettings.minPetSizeCm,
        high = CompanionSettings.maxPetSizeCm;
    return _PetCard(
      key: const ValueKey('size'),
      child: SizedBox(
        height: 44,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(width: 14),
          Text('${widget.sizeCm.toStringAsFixed(1)} 厘米',
              style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()])),
          Flexible(
            child: SizedBox(
              width: 140,
              // 按倍数走：小的时候也调得细
              child: Slider(
                value: log(widget.sizeCm.clamp(low, high)),
                min: log(low),
                max: log(high),
                onChanged: (value) => widget.onResize(cm: exp(value)),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _bar() => _PetCard(
        child: SizedBox(
          height: _barHeight,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(width: 4),
            _PetTool(
                icon: Icons.chat_bubble_outline_rounded,
                tooltip: '输入文字',
                active: _panel == _Panel.chat,
                onTap: () => _toggle(_Panel.chat)),
            _PetTool(
                icon: widget.recording
                    ? Icons.stop_circle_outlined
                    : Icons.mic_none_rounded,
                color: widget.recording ? AppTheme.angry : null,
                tooltip: widget.recording ? '结束并发送' : '语音输入',
                onTap: widget.onMic),
            _PetTool(
                icon: Icons.photo_size_select_small_rounded,
                tooltip: '调整大小（或使用滚轮）',
                active: _panel == _Panel.size,
                onTap: () => _toggle(_Panel.size)),
            _PetTool(
                icon: Icons.open_in_full_rounded,
                tooltip: '回到大窗口',
                onTap: widget.onBig),
            _PetTool(
                icon: Icons.visibility_off_outlined,
                tooltip: '隐藏（点击托盘图标恢复）',
                onTap: widget.onHide),
            const SizedBox(width: 4),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final layout = widget.layout, above = _above;
    final area = _controlsArea;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.onRegions([_body, if (widget.controls) area]);
      }
    });
    Widget pop(Widget child) => AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          reverseDuration: const Duration(milliseconds: 140),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation.drive(CurveTween(curve: const Interval(0, .7))),
            child: ScaleTransition(
                alignment:
                    above ? Alignment.bottomCenter : Alignment.topCenter,
                scale: Tween<double>(begin: .86, end: 1)
                    .chain(CurveTween(curve: Curves.easeOutBack))
                    .animate(animation),
                child: child),
          ),
          child: child,
        );
    // 从她身边往外排：按钮，打开的面板，番茄钟，她说的话
    final column = <Widget>[
      pop(widget.controls ? _bar() : const SizedBox.shrink()),
      pop(!widget.controls
          ? const SizedBox.shrink()
          : switch (_panel) {
              _Panel.none => const SizedBox.shrink(),
              _Panel.size => _spaced(_sizePanel(), above),
              _Panel.chat => _spaced(
                  _PetCard(
                      key: const ValueKey('chat'),
                      child: SizedBox(width: 300, child: widget.chat)),
                  above),
            }),
      if (widget.clock != null) _spaced(widget.clock!, above),
      _spaced(widget.bubble, above),
    ];
    const reach = PetLayout.band + 40;
    return Stack(clipBehavior: Clip.none, children: [
      Positioned.fromRect(
          rect: layout.stage,
          // 被拎起来时微微变大
          child: AnimatedScale(
              scale: _dragging ? 1.05 : 1,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutBack,
              child: widget.avatar)),
      Positioned.fromRect(rect: layout.stage, child: _figure()),
      Positioned(
        left: widget.hidden.left + 6,
        right: widget.hidden.right + 6,
        top: above ? layout.figure.top - reach : layout.figure.bottom,
        height: reach,
        child: Align(
          alignment: above ? Alignment.bottomCenter : Alignment.topCenter,
          child: Padding(
            padding: EdgeInsets.only(
                bottom: above ? _gap : 0, top: above ? 0 : _gap),
            child: Column(
                mainAxisSize: MainAxisSize.min,
                children: above ? column.reversed.toList() : column),
          ),
        ),
      ),
    ]);
  }

  static Widget _spaced(Widget child, bool above) => Padding(
      padding: EdgeInsets.only(bottom: above ? 6 : 0, top: above ? 0 : 6),
      child: child);
}

/// 桌面上的小卡片：后面是什么都有可能，底色要实，字才看得清。
class _PetCard extends StatelessWidget {
  const _PetCard({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => GlassSurface(
        radius: 22,
        color: AppTheme.popup.withOpacity(.97),
        blur: false,
        shadow: true,
        child: child,
      );
}

/// 她头顶的气泡、番茄钟用的样子
class PetBubble extends StatelessWidget {
  const PetBubble({super.key, required this.text, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: _PetCard(
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: 13, vertical: icon == null ? 9 : 5),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[
                Icon(icon, size: 13, color: AppTheme.textSecondary),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(text,
                    maxLines: icon == null ? 4 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: icon == null ? 13 : 12,
                        height: 1.45,
                        color: AppTheme.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()])),
              ),
            ]),
          ),
        ),
      );
}

class _PetTool extends StatelessWidget {
  const _PetTool(
      {required this.icon,
      required this.tooltip,
      required this.onTap,
      this.active = false,
      this.color});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool active;
  final Color? color;

  @override
  Widget build(BuildContext context) => GlassIconButton(
      icon: icon,
      tooltip: tooltip,
      onPressed: onTap,
      active: active,
      color: color,
      size: 34);
}
