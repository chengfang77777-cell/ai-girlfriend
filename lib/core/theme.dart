import 'package:flutter/material.dart';

class AppTheme {
  static bool _dark = false;

  /// 现在是不是深色。颜色都是按它现取的（不是常量），切换后所有界面要重建一次，
  /// 见 main.dart 里的 `_applyBrightness`。
  static bool get isDark => _dark;
  static set isDark(bool value) => _dark = value;

  static Color _pick(int light, int dark) => Color(_dark ? dark : light);

  // Primary colors
  static Color get primaryColor => _pick(0xFF2C2C2E, 0xFFF2F2F7);
  static Color get primaryLight => _pick(0xFFE5E5EA, 0xFF3A3A3E);
  static Color get primaryDark => _pick(0xFF1C1C1E, 0xFFF5F5F7);
  static Color get primarySoft => _pick(0xFFECECF1, 0xFF323236);

  // Accent colors
  static Color get accentPink => _pick(0xFFE8627F, 0xFFF0839B);
  static Color get accentRose => _pick(0xFFD23F60, 0xFFF58BA3);
  static const Color accentPeach = Color(0xFFE6C8BE);

  /// 发送按钮：深色浅色下都是这个粉，箭头是白的
  static const Color send = Color(0xFFE8627F);

  // Background colors
  static Color get bgLight => _pick(0xFFF2F2F7, 0xFF131316);
  static Color get bgCardLight => _pick(0xFFFFFFFF, 0xFF232327);

  /// 普通页面上的卡片：半透明，透出底下的柔光
  static Color get card => _pick(0xA8FFFFFF, 0xB3242429);
  static Color get cardBorder => _pick(0xCCFFFFFF, 0x1AFFFFFF);

  /// 浮在最上面的对话框、菜单
  static Color get popup => _pick(0xF7FFFFFF, 0xF72A2A2E);

  /// 输入框的底
  static Color get field => _pick(0x99FFFFFF, 0x14FFFFFF);

  // Text colors
  static Color get textPrimary => _pick(0xFF1C1C1E, 0xFFF5F5F7);
  static Color get textSecondary => _pick(0xFF636368, 0xFFAEAEB4);
  static Color get textOnPrimary => _pick(0xFFFFFFFF, 0xFF1C1C1E);
  static Color get textHint => _pick(0xFF76767B, 0xFF8E8E94);

  // Chat bubble colors
  static Color get bubbleUser => _pick(0xEB2C2C2E, 0xF25A5A62);
  static Color get bubbleAi => _pick(0xBDFFFFFF, 0x24FFFFFF);
  static Color get bubbleAiBorder => _pick(0xD9FFFFFF, 0x1FFFFFFF);
  static const Color bubbleUserText = Color(0xFFFFFFFF);
  static Color get bubbleAiText => textPrimary;

  /// 出错、删除、清除
  static Color get angry => _pick(0xFFD9363E, 0xFFFF7B7F);

  // Border and divider
  static Color get border => _pick(0x1F3C3C43, 0x24FFFFFF);
  static Color get divider => _pick(0x143C3C43, 0x14FFFFFF);

  // Shadow
  static Color get shadow => _pick(0x14000000, 0x52000000);

  static const String fontFamily = 'Microsoft YaHei UI';
  static const List<String> fontFallback = [
    'Microsoft YaHei',
    'PingFang SC',
    'Noto Sans CJK SC',
    'sans-serif'
  ];

  /// 组件主题里单独写的文字样式不会继承全局字体，都从这里拿，字体才一致。
  static TextStyle _text(double size, FontWeight weight,
          {Color? color, double? height}) =>
      TextStyle(
          fontFamily: fontFamily,
          fontFamilyFallback: fontFallback,
          fontSize: size,
          fontWeight: weight,
          color: color,
          height: height);

  /// 按钮按下去时，两头圆的胶囊（[rest]）收成圆角方块，松手再变回来：
  /// Material 3 新版按钮的手感。形状、底色、水波都由系统按钮自己过渡。
  static ButtonStyle _lively(ButtonStyle style, OutlinedBorder rest,
          {double corner = 12, double pressed = .95}) =>
      style.copyWith(
        animationDuration: const Duration(milliseconds: 180),
        shape: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.pressed)
                ? RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(corner))
                : rest),
        foregroundBuilder: (context, states, child) => AnimatedScale(
          scale: states.contains(WidgetState.pressed) ? pressed : 1,
          duration: Duration(
              milliseconds: states.contains(WidgetState.pressed) ? 90 : 320),
          curve: states.contains(WidgetState.pressed)
              ? Curves.easeOut
              : Curves.easeOutBack,
          child: child,
        ),
      );

  /// 测试和旧代码里用的名字；和 [current] 是同一套。
  static ThemeData get lightTheme => current;

  /// 按 [isDark] 生成整套主题。
  static ThemeData get current {
    return ThemeData(
      useMaterial3: true,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
      splashFactory: InkSparkle.splashFactory,
      splashColor: _pick(0x1F1C1C1E, 0x29FFFFFF),
      highlightColor: Colors.transparent,
      hoverColor: _pick(0x0D1C1C1E, 0x14FFFFFF),
      brightness: _dark ? Brightness.dark : Brightness.light,
      colorScheme: (_dark
              ? const ColorScheme.dark()
              : const ColorScheme.light())
          .copyWith(
        primary: primaryColor,
        onPrimary: textOnPrimary,
        primaryContainer: primaryLight,
        onPrimaryContainer: primaryDark,
        secondary: accentPink,
        onSecondary: textOnPrimary,
        secondaryContainer: _pick(0xFFE9E9EE, 0xFF3A3A3E),
        onSecondaryContainer: primaryDark,
        tertiary: accentPeach,
        onTertiary: textOnPrimary,
        error: angry,
        onError: textOnPrimary,
        surface: bgLight,
        onSurface: textPrimary,
        onSurfaceVariant: textSecondary,
        surfaceContainerHighest: primarySoft,
        surfaceContainerLow: bgCardLight,
        outline: border,
        outlineVariant: divider,
      ),
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: 64,
        titleTextStyle: _text(20, FontWeight.w600, color: textPrimary),
      ),
      // 卡片：半透明白加一圈白边，透出页面底下的柔光（不投影，和 iOS 的分组卡片一样平）
      cardTheme: CardTheme(
        color: card,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: cardBorder),
        ),
      ),
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: bgCardLight,
        selectedItemColor: primaryColor,
        unselectedItemColor: textHint,
        type: BottomNavigationBarType.fixed,
        elevation: 8,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: _lively(
            ElevatedButton.styleFrom(
              backgroundColor: primaryColor,
              foregroundColor: textOnPrimary,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              textStyle: _text(14, FontWeight.w600),
              elevation: 0,
              shadowColor: shadow,
            ),
            const StadiumBorder()),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: _lively(
            OutlinedButton.styleFrom(
              foregroundColor: primaryColor,
              side: BorderSide(color: _pick(0x333C3C43, 0x3DFFFFFF)),
              textStyle: _text(14, FontWeight.w600),
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
            ),
            const StadiumBorder()),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: _lively(
            FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              textStyle: _text(14, FontWeight.w600),
            ),
            const StadiumBorder()),
      ),
      iconButtonTheme: IconButtonThemeData(
          style: _lively(const ButtonStyle(), const CircleBorder(),
              corner: 11, pressed: .86)),
      iconTheme: IconThemeData(color: _pick(0xFF3A3A3C, 0xFFD8D8DE), size: 22),
      listTileTheme: ListTileThemeData(
        contentPadding: EdgeInsets.symmetric(horizontal: 20, vertical: 4),
        iconColor: primaryColor,
      ),
      textButtonTheme: TextButtonThemeData(
        style: _lively(
            TextButton.styleFrom(
              foregroundColor: primaryColor,
              textStyle: _text(14, FontWeight.w600),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
            const StadiumBorder()),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: field,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: primaryColor, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: angry),
        ),
        hintStyle: _text(14, FontWeight.w400, color: textHint),
        prefixIconColor: textHint,
        suffixIconColor: primaryColor,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: primarySoft,
        selectedColor: primaryColor,
        labelStyle: _text(13, FontWeight.w400, color: primaryDark),
        secondaryLabelStyle:
            _text(13, FontWeight.w400, color: textOnPrimary),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        side: BorderSide(color: border),
      ),
      dialogTheme: DialogTheme(
        backgroundColor: popup,
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shadowColor: const Color(0x29000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: _pick(0xE61C1C1E, 0xF23C3C42),
        contentTextStyle:
            _text(13.5, FontWeight.w400, color: Colors.white, height: 1.5),
        actionTextColor: const Color(0xFFFFB3C2),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: popup,
        surfaceTintColor: Colors.transparent,
        elevation: 8,
        shadowColor: const Color(0x29000000),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(
          color: _pick(0xE61C1C1E, 0xF23C3C42),
          borderRadius: BorderRadius.circular(10),
        ),
        textStyle: _text(12, FontWeight.w400, color: Colors.white),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primaryColor,
        foregroundColor: textOnPrimary,
        elevation: 4,
        shape: CircleBorder(),
      ),
      dividerTheme: DividerThemeData(
        color: divider,
        thickness: 1,
        space: 1,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primaryColor,
        linearTrackColor: primarySoft,
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: primaryColor,
        inactiveTrackColor: primarySoft,
        thumbColor: primaryColor,
        overlayColor: primaryColor.withOpacity(0.12),
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
      ),
      // 开关：白色滑块，打开时轨道是主色
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return _pick(0x143C3C43, 0x1AFFFFFF);
          }
          // 打开时是 iOS 的系统绿
          if (states.contains(WidgetState.selected)) {
            return const Color(0xFF34C759);
          }
          return _pick(0x29787880, 0x52787880);
        }),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return primaryColor;
          return Colors.transparent;
        }),
        checkColor: WidgetStateProperty.all(textOnPrimary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
        ),
      ),
      tabBarTheme: TabBarTheme(
        labelColor: primaryColor,
        unselectedLabelColor: textSecondary,
        indicatorColor: primaryColor,
        labelStyle: _text(14, FontWeight.w600),
        unselectedLabelStyle: _text(14, FontWeight.w400),
      ),
      textTheme: TextTheme(
        headlineLarge: TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.bold,
          color: textPrimary,
          height: 1.5,
        ),
        headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w600,
          color: textPrimary,
          height: 1.5,
        ),
        headlineSmall: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          color: textPrimary,
          height: 1.5,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: textPrimary,
          height: 1.5,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: textPrimary,
          height: 1.5,
        ),
        titleSmall: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w500,
          color: textPrimary,
          height: 1.5,
        ),
        bodyLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: textPrimary,
          height: 1.5,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: textPrimary,
          height: 1.5,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w400,
          color: textSecondary,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: textOnPrimary,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: textPrimary,
          height: 1.5,
        ),
        labelSmall: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w400,
          color: textSecondary,
        ),
      ),
    );
  }
}
