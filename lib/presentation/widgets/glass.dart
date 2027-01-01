import 'dart:ui';

import 'package:flutter/material.dart';

import '../../core/theme.dart';
import 'press_scale.dart';

/// 玻璃质感的统一参数（参照 iOS 的材质：背景模糊 + 提高饱和度 + 半透明白 +
/// 边缘高光）。颜色全部是中性的，页面上的色彩来自后面透出来的内容。
class Glass {
  Glass._();

  /// 测开销用（tool/windows_render_probe.dart）：关掉所有玻璃的背景模糊
  static bool blurEnabled = true;

  /// 背景模糊半径
  static const double blur = 30;

  /// 模糊之后把透出来的颜色提亮一些，玻璃才显得通透而不是发灰
  static const double saturation = 1.6;

  /// 浮在形象上的面板
  static Color get panel => _pick(0x8FFFFFFF, 0xCC202024);

  /// 导航条、状态条这类小块，更透
  static Color get bar => _pick(0x75FFFFFF, 0xBF202024);

  /// 背景偏暗（夜空、黄昏）时用的面板和小块：白得更实，深色文字才有足够对比
  static Color get panelOnDark => _pick(0xB8FFFFFF, 0xB8202024);
  static Color get barOnDark => _pick(0xC2FFFFFF, 0xAD202024);

  /// 普通页面上的卡片（下面是柔和的渐变底，不需要再做模糊）
  static Color get card => AppTheme.card;

  /// 控件的底（分段选择的轨道、未选中的按钮）
  static Color get fill => _pick(0x1F767680, 0x3D767680);

  static Color get hairline => AppTheme.border;

  /// 分段选择里选中的那一格
  static Color get thumb => _pick(0xFFFFFFFF, 0xFF636369);

  static Color _pick(int light, int dark) =>
      Color(AppTheme.isDark ? dark : light);

  static const List<BoxShadow> shadow = [
    BoxShadow(color: Color(0x1A000000), blurRadius: 40, offset: Offset(0, 16)),
    BoxShadow(color: Color(0x0D000000), blurRadius: 6, offset: Offset(0, 1)),
  ];

  static final ImageFilter _filter = ImageFilter.compose(
    outer: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
    inner: const ColorFilter.matrix(<double>[
      0.2126 + 0.7874 * saturation, 0.7152 - 0.7152 * saturation,
      0.0722 - 0.0722 * saturation, 0, 0, //
      0.2126 - 0.2126 * saturation, 0.7152 + 0.2848 * saturation,
      0.0722 - 0.0722 * saturation, 0, 0, //
      0.2126 - 0.2126 * saturation, 0.7152 - 0.7152 * saturation,
      0.0722 + 0.9278 * saturation, 0, 0, //
      0, 0, 0, 1, 0,
    ]),
  );
}

/// 一块磨砂玻璃：模糊并提亮后面的内容，表面是从上到下略微变淡的半透明白，
/// 边缘有一圈左上亮、右下淡的高光。
///
/// [blur] 为 false 时不做背景模糊（用在渐变底的普通页面上，省性能）。
class GlassSurface extends StatelessWidget {
  const GlassSurface({
    super.key,
    required this.child,
    this.radius = 24,
    this.padding,
    this.color,
    this.blur = true,
    this.shadow = true,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;

  /// 不给时用 [Glass.panel]
  final Color? color;
  final bool blur;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final borderRadius = BorderRadius.circular(radius);
    final color = this.color ?? Glass.panel;
    final dark = AppTheme.isDark;
    Widget body = CustomPaint(
      foregroundPainter: _RimPainter(radius, dark),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              // 顶部多一点白，像光从上面打下来
              Color.alphaBlend(
                  dark ? const Color(0x0FFFFFFF) : const Color(0x33FFFFFF),
                  color),
              color,
            ],
            stops: const [0, .55],
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: padding == null
              ? child
              : Padding(padding: padding!, child: child),
        ),
      ),
    );
    if (blur && Glass.blurEnabled) body = BackdropFilter(filter: Glass._filter, child: body);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadow ? Glass.shadow : null,
      ),
      child: ClipRRect(borderRadius: borderRadius, child: body),
    );
  }
}

/// 玻璃边缘的高光：一像素宽，左上最亮，中间几乎看不见，右下再亮一点。
class _RimPainter extends CustomPainter {
  const _RimPainter(this.radius, this.dark);

  final double radius;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(.5);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dark
            ? const [
                Color(0x40FFFFFF),
                Color(0x1AFFFFFF),
                Color(0x0FFFFFFF),
                Color(0x24FFFFFF),
              ]
            : const [
                Color(0xE6FFFFFF),
                Color(0x40FFFFFF),
                Color(0x26FFFFFF),
                Color(0x8CFFFFFF),
              ],
        stops: const [0, .35, .7, 1],
      ).createShader(rect);
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(radius - .5)), paint);
  }

  @override
  bool shouldRepaint(_RimPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.dark != dark;
}

/// 普通页面（设置、角色列表等）的底：浅灰白上有几团很淡的冷暖色光晕，
/// 让半透明的卡片有颜色可透。静态绘制，没有动画。
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child, this.visible = true});

  final Widget child;

  /// 桌宠去掉背景时为 false：什么都不画，透出桌面。
  final bool visible;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
        painter: visible ? _BackdropPainter(AppTheme.isDark) : null,
        child: child);
  }
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter(this.dark);

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..color = AppTheme.bgLight);
    void glow(Alignment center, double radius, Color color) {
      canvas.drawRect(
          rect,
          Paint()
            ..shader = RadialGradient(
              center: center,
              radius: radius,
              colors: [color, color.withOpacity(0)],
            ).createShader(rect));
    }

    if (dark) {
      glow(const Alignment(-.9, -1), 1.1, const Color(0x4D34406B));
      glow(const Alignment(1, -.6), 1.0, const Color(0x40693347));
      glow(const Alignment(.2, 1.1), 1.2, const Color(0x332A4A43));
      return;
    }
    glow(const Alignment(-.9, -1), 1.1, const Color(0x8CDCE3FF));
    glow(const Alignment(1, -.6), 1.0, const Color(0x80FFE1E8));
    glow(const Alignment(.2, 1.1), 1.2, const Color(0x73E2F1EC));
  }

  @override
  bool shouldRepaint(_BackdropPainter oldDelegate) => oldDelegate.dark != dark;
}

/// 圆形图标按钮：平时透明，选中时带一层浅色底。
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.active = false,
    this.color,
    this.size = 40,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool active;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final foreground =
        color ?? AppTheme.textPrimary.withOpacity(enabled ? .86 : .3);
    return Tooltip(
      message: tooltip,
      child: PressScale(
        enabled: enabled,
        pressed: .86,
        child: Material(
          color: active ? Glass.fill : Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          animationDuration: const Duration(milliseconds: 180),
          child: InkWell(
            onTap: onPressed,
            hoverColor: Glass.fill,
            hoverDuration: const Duration(milliseconds: 120),
            child: SizedBox(
              width: size,
              height: size,
              // 图标换了（开 / 关、播放 / 停）时缩着换过去
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (child, animation) => ScaleTransition(
                    scale: Tween<double>(begin: .6, end: 1)
                        .chain(CurveTween(curve: Curves.easeOutBack))
                        .animate(animation),
                    child: FadeTransition(
                        opacity: animation
                            .drive(CurveTween(curve: const Interval(0, .6))),
                        child: child)),
                child: Icon(icon,
                    key: ValueKey(icon), size: size * .5, color: foreground),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一组里的一个选项。
class GlassSegment<T> {
  const GlassSegment({
    required this.value,
    required this.label,
    required this.icon,
    this.tooltip,
  });

  final T value;
  final String label;
  final IconData icon;
  final String? tooltip;
}

/// 胶囊形分段选择：选中的一格是白色滑块，换选项时滑过去。[compact] 时只显示图标。
class GlassSegmented<T> extends StatefulWidget {
  const GlassSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.compact = false,
    this.accent,
  });

  final List<GlassSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;
  final bool compact;

  /// 选中项的强调色（例如正在看屏幕时用它提醒）
  final Color? accent;

  @override
  State<GlassSegmented<T>> createState() => _GlassSegmentedState<T>();
}

class _GlassSegmentedState<T> extends State<GlassSegmented<T>> {
  final _row = GlobalKey();
  final _keys = <T, GlobalKey>{};

  /// 滑块该在的位置；第一次排版之前不知道，先不画
  Rect? _thumb;

  /// 每一格宽窄不一，排完版才知道滑块停在哪、多宽
  void _measure() {
    if (!mounted) return;
    final row = _row.currentContext?.findRenderObject();
    final cell = _keys[widget.selected]?.currentContext?.findRenderObject();
    if (row is! RenderBox || cell is! RenderBox || !cell.hasSize) return;
    final rect = cell.localToGlobal(Offset.zero, ancestor: row) & cell.size;
    if (rect != _thumb) setState(() => _thumb = rect);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final thumb = _thumb;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Glass.fill,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Stack(children: [
          if (thumb != null)
            AnimatedPositioned.fromRect(
              rect: thumb,
              duration: const Duration(milliseconds: 360),
              curve: Curves.easeInOutCubicEmphasized,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Glass.thumb,
                  borderRadius: BorderRadius.circular(17),
                  boxShadow: const [
                    BoxShadow(
                        color: Color(0x1F000000),
                        blurRadius: 8,
                        offset: Offset(0, 3)),
                    BoxShadow(color: Color(0x0A000000), blurRadius: 1),
                  ],
                ),
              ),
            ),
          Row(key: _row, mainAxisSize: MainAxisSize.min, children: [
            for (final segment in widget.segments)
              _SegmentButton<T>(
                key: _keys.putIfAbsent(segment.value, GlobalKey.new),
                segment: segment,
                selected: segment.value == widget.selected,
                compact: widget.compact,
                accent: widget.accent,
                onTap: () => widget.onSelected(segment.value),
              ),
          ]),
        ]),
      ),
    );
  }
}

class _SegmentButton<T> extends StatelessWidget {
  const _SegmentButton({
    super.key,
    required this.segment,
    required this.selected,
    required this.compact,
    required this.onTap,
    this.accent,
  });

  final GlassSegment<T> segment;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final foreground = selected
        ? (accent ?? AppTheme.textPrimary)
        : AppTheme.textSecondary;
    return Tooltip(
      message: segment.tooltip ?? segment.label,
      child: Semantics(
        button: true,
        selected: selected,
        label: segment.label,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(17),
            onTap: onTap,
            child: PressScale(
              pressed: .94,
              child: Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: compact ? 10 : 13, vertical: 7),
                child: TweenAnimationBuilder<Color?>(
                  duration: const Duration(milliseconds: 220),
                  tween: ColorTween(end: foreground),
                  builder: (context, color, _) =>
                      Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(segment.icon, size: 16, color: color),
                    if (!compact) ...[
                      const SizedBox(width: 6),
                      ExcludeSemantics(
                        child: Text(segment.label,
                            style: TextStyle(
                                fontSize: 13,
                                height: 1.2,
                                fontWeight: selected
                                    ? FontWeight.w600
                                    : FontWeight.w400,
                                color: color)),
                      ),
                    ],
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 一条小状态：图标 + 一句话。[dot] 不为空时在最前面加一个状态点。
class GlassPill extends StatelessWidget {
  const GlassPill({
    super.key,
    required this.icon,
    required this.text,
    this.dot,
    this.onTap,
    this.trailing,
    this.color,
  });

  final IconData icon;
  final String text;
  final Color? dot;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      enabled: onTap != null,
      pressed: .96,
      child: GlassSurface(
      radius: 18,
      color: color ?? Glass.bar,
      shadow: false,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (dot != null) ...[
              Container(
                  width: 8,
                  height: 8,
                  decoration:
                      BoxDecoration(color: dot, shape: BoxShape.circle)),
              const SizedBox(width: 8),
            ],
            Icon(icon, size: 15, color: AppTheme.textSecondary),
            const SizedBox(width: 7),
            Flexible(
              child: Text(text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12, height: 1.3, color: AppTheme.textPrimary)),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ]),
        ),
      ),
      ),
    );
  }
}
