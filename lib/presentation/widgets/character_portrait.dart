import 'package:flutter/material.dart';

import '../../core/theme.dart';
import '../../models/character.dart';
import '../../models/character_names.dart';

/// 她的头像：用她自己的 3D 模型拍的半身像（tool/render_portraits.py 生成）。
/// 认不出模型时退回名字的第一个字。
class CharacterPortrait extends StatelessWidget {
  const CharacterPortrait({
    super.key,
    required this.model,
    this.fallback = '',
    this.size,
    this.radius,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.topCenter,
  });

  /// 按角色取头像；[size] 不给时撑满父级。
  factory CharacterPortrait.of(Character character,
          {Key? key, double? size, double? radius}) =>
      CharacterPortrait(
          key: key,
          model: modelOf(character),
          fallback: CharacterNames.nameOf(character),
          size: size,
          radius: radius);

  /// 有头像的模型
  static const Set<String> models = {
    'senpai',
    'genki',
    'tsundere',
    'oneesan',
    'iyashi',
    'ram',
    'rem',
  };

  /// 预设角色的模型是按备注名对应的（和 avatar_display.dart 里的对照表一致）。
  static const Map<String, String> _presetModels = {
    '温柔学姐': 'senpai',
    '活泼青梅': 'genki',
    '傲娇同桌': 'tsundere',
    '知性御姐': 'oneesan',
    '治愈邻家': 'iyashi',
    '拉姆': 'ram',
    '蕾姆': 'rem',
  };

  static String? modelOf(Character character) {
    final file = character.avatarModelPath.split('/').last;
    final fromPath =
        file.endsWith('.vrm') ? file.substring(0, file.length - 4) : null;
    if (models.contains(fromPath)) return fromPath;
    return _presetModels[character.name];
  }

  final String? model;
  final String fallback;
  final double? size;

  /// 圆角；不给时是圆形
  final double? radius;
  final BoxFit fit;
  final Alignment alignment;

  /// 每个模型一种底色，取自她的发色、衣服，人和底分得开又不抢眼。
  static const Map<String, (Color, Color)> _tints = {
    'senpai': (Color(0xFFDDE3EC), Color(0xFFB9C4D4)),
    'genki': (Color(0xFFFBE3DC), Color(0xFFF0BFB4)),
    'tsundere': (Color(0xFFE2DAF2), Color(0xFFB7A6DB)),
    'oneesan': (Color(0xFFDCE4F1), Color(0xFFA9B9D6)),
    'iyashi': (Color(0xFFF3E9DA), Color(0xFFDCC7A6)),
    'ram': (Color(0xFFFBDDE6), Color(0xFFF0A9BF)),
    'rem': (Color(0xFFDBEBFA), Color(0xFFA3C8EC)),
  };

  @override
  Widget build(BuildContext context) {
    final known = models.contains(model) ? model : null;
    final tint = _tints[known];
    final colors = tint == null
        ? [AppTheme.primarySoft, AppTheme.primaryLight]
        : AppTheme.isDark
            ? [
                Color.lerp(tint.$1, const Color(0xFF1C1C20), .45)!,
                Color.lerp(tint.$2, const Color(0xFF1C1C20), .55)!
              ]
            : [tint.$1, tint.$2];
    final letter = LayoutBuilder(
        builder: (context, box) => Center(
            child: Text(fallback.isEmpty ? '?' : fallback.characters.first,
                style: TextStyle(
                    fontSize: (box.biggest.shortestSide * .42).clamp(12, 72),
                    fontWeight: FontWeight.w600,
                    color: AppTheme.primaryDark))));
    final body = DecoratedBox(
      decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors)),
      child: known == null
          ? letter
          : Image.asset('assets/images/portraits/$known.webp',
              fit: fit,
              alignment: alignment,
              filterQuality: FilterQuality.medium,
              excludeFromSemantics: true,
              // 图缺了也不露出错误框
              errorBuilder: (_, __, ___) => letter),
    );
    final box = SizedBox(width: size, height: size, child: body);
    return radius == null
        ? ClipOval(child: box)
        : ClipRRect(borderRadius: BorderRadius.circular(radius!), child: box);
  }
}
