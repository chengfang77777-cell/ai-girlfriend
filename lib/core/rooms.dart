import '../data/custom_vrm_store.dart';
import '../models/character.dart';

/// 房间里的光线。名字和页面 `js/room-scene.js` 的时段、`assets/scenes/<房间>/` 里贴图的后缀一致。
enum RoomLight {
  day('白天'),
  dusk('傍晚'),
  night('夜晚'),
  late('深夜');

  const RoomLight(this.label);
  final String label;

  /// 屋里暗：浮在上面的玻璃要更实一些，字才看得清
  bool get dark => this != RoomLight.day;
}

/// 窗外的天气。名字和页面 `js/room-weather.js` 的 KINDS 一致。
enum RoomWeather {
  clear('晴天'),
  cloudy('多云'),
  overcast('阴天'),
  fog('起雾'),
  drizzle('小雨'),
  rain('下雨'),
  storm('雷雨'),
  snow('下雪');

  const RoomWeather(this.label);
  final String label;
}

/// 过节时房间的布置。名字和页面 `js/room-decor.js` 的 SETS 一致。
enum RoomFestival {
  /// 圣诞：12 月 18～30 日
  christmas,

  /// 跨年、元旦：圣诞的布置还在，夜里窗外放烟花
  newyear,

  /// 春节：腊月二十七左右到正月十四
  spring,

  /// 元宵节
  lantern,

  /// 情人节、七夕、你们在一起的日子
  love,
  dragonboat,
  midautumn,

  /// 你的生日
  birthday,
}

/// 每个角色自己的 3D 房间（Blender 里建好、烘好光影，见 tool/room_author）。
///
/// 房间里的桌椅高度、手搭在桌上的位置都是照她原来的模型做的，
/// 换成自己导入的形象就用不了，仍然用 2D 背景。
class Rooms {
  Rooms._();

  /// 设置里代表“她的房间”的背景 id
  static const backgroundId = 'room';

  static const _byCharacter = <String, ({String id, String name, String model})>{
    '温柔学姐': (id: 'suwan', name: '苏晚的宿舍', model: 'senpai.vrm'),
    '活泼青梅': (id: 'xiaoman', name: '林小满的宿舍', model: 'genki.vrm'),
    '傲娇同桌': (id: 'xianing', name: '图书馆的靠窗座位', model: 'tsundere.vrm'),
    '知性御姐': (id: 'zhiyi', name: '沈知意的公寓', model: 'oneesan.vrm'),
    '治愈邻家': (id: 'wennian', name: '温念的小屋', model: 'iyashi.vrm'),
    '拉姆': (id: 'ram', name: '宅邸会客厅', model: 'ram.vrm'),
    '蕾姆': (id: 'rem', name: '宅邸厨房', model: 'rem.vrm'),
  };

  static ({String id, String name, String model})? of(Character? character) {
    final room = _byCharacter[character?.name];
    if (character == null || room == null) return null;
    // 和形象加载用同一套规则认模型（预设角色里存的是老的目录名，会落到自带模型上）
    final model = CustomVrmStore.resolveServePath(character.avatarModelPath,
        character.name, {character.name: room.model});
    return model == room.model ? room : null;
  }

  // 每个月大致的日出、日落（从 0 点算起的分钟，按国内中部的城市取）
  static const _sunrise = [440, 420, 385, 345, 315, 305, 315, 335, 360, 385, 415, 435];
  static const _sunset = [1040, 1070, 1095, 1120, 1145, 1165, 1165, 1135, 1095, 1055, 1025, 1020];

  /// 现在屋里该是什么光：天亮着是白天，日落前后是傍晚，天黑了点灯，
  /// 到了她睡觉的点就只留一点小灯。
  static RoomLight lightAt(DateTime now, {required bool asleep}) {
    final minutes = now.hour * 60 + now.minute;
    final sunrise = _sunrise[now.month - 1], sunset = _sunset[now.month - 1];
    if (minutes >= sunrise && minutes < sunset - 55) return RoomLight.day;
    if (minutes >= sunset - 55 && minutes < sunset + 25) return RoomLight.dusk;
    return asleep ? RoomLight.late : RoomLight.night;
  }
}
