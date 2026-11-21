import 'package:flutter/material.dart';

enum BackgroundMotion { gentle, still, system }

/// 背景配置类
class BackgroundConfig {
  final String id;
  final String name;
  final String description;
  final List<Color> gradientColors;
  final String? particleType; // 星星、花瓣、光晕等
  final Map<String, dynamic>? extra;

  /// 画面偏暗（夜空、黄昏）：浮在上面的玻璃要更实一些，深色文字才看得清
  final bool dark;

  const BackgroundConfig({
    required this.id,
    required this.name,
    required this.description,
    required this.gradientColors,
    this.particleType,
    this.extra,
    this.dark = false,
  });
}

/// 预设背景配置
class PresetBackgrounds {
  PresetBackgrounds._();

  // 梦幻星空
  static const dreamyStarry = BackgroundConfig(
    id: 'dreamy_starry',
    name: '梦幻星空',
    description: '靛蓝夜空、银河与一弯新月，偶尔有流星划过',
    gradientColors: [Color(0xFF0B1030), Color(0xFF3B2F73), Color(0xFFD08AA2)],
    particleType: 'stars',
    dark: true,
  );

  // 樱花飘落
  static const sakuraFalling = BackgroundConfig(
    id: 'sakura_falling',
    name: '樱花飘落',
    description: '春日晴空下的樱花枝与花树，花瓣随风飘落',
    gradientColors: [Color(0xFFA9D3F5), Color(0xFFF9E2EC), Color(0xFFB9DFA6)],
    particleType: 'sakura',
  );

  // 温馨房间
  static const cozyRoom = BackgroundConfig(
    id: 'cozy_room',
    name: '温馨房间',
    description: '傍晚的房间：窗外晚霞、落地灯和一串小灯',
    gradientColors: [Color(0xFFF9E9D4), Color(0xFFF1D3B3), Color(0xFFC99A70)],
    particleType: 'warm_glow',
  );

  // 渐变光晕
  static const gradientGlow = BackgroundConfig(
    id: 'gradient_glow',
    name: '渐变光晕',
    description: '柔和的彩色光晕缓缓流动，最简洁的一张',
    gradientColors: [Color(0xFFFFD9CF), Color(0xFFE6DCFF), Color(0xFFCDEBFA)],
    particleType: 'glow',
  );

  // 清新草地
  static const freshMeadow = BackgroundConfig(
    id: 'fresh_meadow',
    name: '清新草地',
    description: '蓝天白云下的夏日山坡，草叶随风轻摆',
    gradientColors: [Color(0xFF5FB0F0), Color(0xFFD3ECF8), Color(0xFF62BD5F)],
    particleType: 'fireflies',
  );

  // 夕阳黄昏
  static const sunsetDusk = BackgroundConfig(
    id: 'sunset_dusk',
    name: '夕阳黄昏',
    description: '海上落日，天空从靛紫过渡到金色，水面波光闪动',
    gradientColors: [Color(0xFF3A2F73), Color(0xFFF58B6C), Color(0xFF4A3A7E)],
    particleType: 'sunrays',
    dark: true,
  );

  // 冰雪世界
  static const iceWorld = BackgroundConfig(
    id: 'ice_world',
    name: '冰雪世界',
    description: '晴朗的雪山与雪原，细雪在不同深度飘落',
    gradientColors: [Color(0xFF8FB6E6), Color(0xFFE3EEFA), Color(0xFFFFFFFF)],
    particleType: 'snowflakes',
  );

  // 神秘夜空
  static const mysticNight = BackgroundConfig(
    id: 'mystic_night',
    name: '神秘夜空',
    description: '湖面上空的极光缓缓舞动，岸边有点点萤火',
    gradientColors: [Color(0xFF040A1E), Color(0xFF1FA98A), Color(0xFF071C2B)],
    particleType: 'nebula',
    dark: true,
  );

  /// 所有预设背景
  static const List<BackgroundConfig> all = [
    dreamyStarry,
    sakuraFalling,
    cozyRoom,
    gradientGlow,
    freshMeadow,
    sunsetDusk,
    iceWorld,
    mysticNight,
  ];

  /// 根据ID获取背景
  static BackgroundConfig? getById(String id) {
    try {
      return all.firstWhere((bg) => bg.id == id);
    } catch (_) {
      return null;
    }
  }

  /// 角色默认背景映射
  static const Map<String, String> characterDefaults = {
    '温柔学姐': 'sakura_falling', // 樱花 - 温柔
    '活泼青梅': 'fresh_meadow', // 草地 - 活泼
    '傲娇同桌': 'gradient_glow', // 渐变 - 现代
    '知性御姐': 'dreamy_starry', // 星空 - 优雅
    '治愈邻家': 'cozy_room', // 房间 - 温馨
    '拉姆': 'ice_world', // 冰雪 - 冷酷
    '蕾姆': 'sunset_dusk', // 夕阳 - 温暖
  };

  /// 获取角色的默认背景
  static BackgroundConfig getCharacterDefault(String characterName) {
    final bgId = characterDefaults[characterName] ?? 'dreamy_starry';
    return getById(bgId) ?? dreamyStarry;
  }
}
