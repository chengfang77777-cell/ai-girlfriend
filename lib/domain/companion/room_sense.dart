import '../../core/rooms.dart';
import '../../models/character.dart';

/// 她对自己所在房间的感觉：在哪、手边有什么、窗外什么样、此刻手上在做什么。
///
/// 以形象页面报上来的为准（`room:<房间>|<时段>|<动作>|<窗外天气>|<节日>`，见 vrm_viewer.html 的 _tellRoom）：
/// 画面里真的是这间房、真的在做这件事才算。选了 2D 背景、换了自己导入的形象、
/// 房间没加载出来、缩成桌宠时，页面报的是空的，她就不会说起一只看不见的猫。
class RoomSense {
  String _room = '';
  String _light = '';
  String _weather = '';
  String _festival = '';
  String _clip = '';
  String _lastClip = '';
  DateTime? _lastEnded;

  /// 做完一件事以后，这么久之内还算“刚刚”
  static const _justNow = Duration(seconds: 40);

  /// 收下页面的一条消息。
  void report(String message, DateTime now) {
    final parts = message.split('|');
    final room = parts.first;
    final clip = parts.length > 2 ? parts[2] : '';
    if (_deeds.containsKey(_clip) && clip != _clip) {
      _lastClip = _clip;
      _lastEnded = now;
    }
    if (room != _room) _lastClip = '';
    _room = room;
    _light = parts.length > 1 ? parts[1] : '';
    _clip = room.isEmpty ? '' : clip;
    _weather = parts.length > 3 ? parts[3] : '';
    _festival = parts.length > 4 ? parts[4] : '';
  }

  /// 她现在画面里就在自己房间
  bool isIn(Character? character) =>
      _room.isNotEmpty && Rooms.of(character)?.id == _room;

  /// 她此刻待的地方；画面里不在自己房间时为空
  String? placeOf(Character? character) =>
      isIn(character) ? _rooms[_room]?.place : null;

  /// 写进“此刻的情况”的一段；不在房间里时为空。
  String describe(Character character, DateTime now) {
    final room = _rooms[_room];
    if (room == null || !isIn(character)) return '';
    final deed = _deeds[_clip];
    final ended = _lastEnded;
    final before = deed == null &&
            ended != null &&
            now.difference(ended) < _justNow
        ? _deeds[_lastClip]
        : null;
    final buffer = StringBuffer('=== 你身边（我在画面里看得见你和这些东西）===\n')
      ..writeln('你坐在${room.place}。')
      ..writeln('桌上：${room.desk}。')
      ..writeln('身后和旁边：${room.around}。')
      ..writeln('窗外：${room.window}；$_outside');
    final festival = _festivals[_festival];
    if (festival != null) buffer.writeln('$festival是你自己布置的。');
    if (deed != null) {
      buffer.writeln('你这会儿正在$deed。');
    } else if (before != null) {
      buffer.writeln('你刚刚在$before，现在停下来看着我。');
    } else {
      buffer.writeln('你这会儿坐在桌前，看着我这边。');
    }
    buffer
      ..writeln('这些都是真的在你手边的，我说“旁边那只”“桌上那个”“你在干嘛”，指的就是它们；'
          '我问起要说得对，自己也可以偶尔顺手提一句，不用每次都提，更不要一样样报。'
          '没列出来的东西就当没有，别编。')
      ..write('在这里 action 还可以用：'
          '${[for (final a in room.actions) '$a ${_actionNames[a]}'].join(' / ')}。'
          '说到、或者我让你做这些事时用它，你真的会做出来。');
    return buffer.toString();
  }

  /// 窗外的光线和天气
  String get _outside {
    final weather = _weathers[_weather];
    final light = _lights[_light] ?? _lights['day']!;
    if (weather == null) return light;
    // 阴天、下雨下雪时没有太阳
    return switch (_light) {
      'dusk' => '现在是傍晚，天色暗下来了。$weather',
      'day' || '' => '现在是白天，没有太阳。$weather',
      _ => '$light$weather',
    };
  }

  // 晴天、多云不用特意说
  static const _weathers = {
    'overcast': '天阴着，灰蒙蒙的。',
    'fog': '外面起了雾，远处看不清。',
    'drizzle': '外面下着小雨，玻璃上挂着水珠。',
    'rain': '外面在下雨，雨水顺着玻璃往下淌。',
    'storm': '外面在下雷雨，时不时打闪。',
    'snow': '外面在下雪，窗沿上积了一层白的。',
  };

  // 和页面 js/room-decor.js 里摆的东西一致
  static const _festivals = {
    'christmas': '屋里布置成了圣诞节的样子：窗上挂着花环、彩球和一串小彩灯，桌上一棵小圣诞树，'
        '旁边立着一棵大圣诞树，树底下放着礼物盒。',
    'newyear': '屋里还留着圣诞树和窗边的彩灯、彩球，准备跨年，天黑以后窗外会放烟花。',
    'spring': '屋里布置成了过年的样子：窗边挂着两只红灯笼，玻璃上贴着福字，桌上一盘橘子和一个红包，'
        '天黑以后窗外会放烟花。',
    'lantern': '屋里是元宵节的布置：窗边挂着红灯笼和小彩灯，桌上一碗汤圆，晚上窗外能看见满月。',
    'love': '窗边挂着一串串爱心和小彩灯，桌上插着一瓶红玫瑰。',
    'dragonboat': '桌上摆着一盘粽子。',
    'midautumn': '屋里是中秋的布置：窗边挂着几只圆灯笼，桌上一盘月饼，晚上窗外能看见满月。',
    'birthday': '今天是我的生日，窗边挂着彩旗和彩灯，旁边飘着一束气球，桌上有个插着蜡烛的蛋糕，都'
        '是给我准备的，',
  };

  /// 你点了房间里的东西、她去做了这段动作：写给模型听的起因。认不出来的动作返回 null。
  static String? askedTo(String clip) {
    final deed = _asked[clip];
    return deed == null ? null : '我刚刚$deed。你顺口跟我说一句就好，说的要和这件事有关。';
  }

  static const _asked = {
    'sit_pet': '指了指你手边的猫，你就伸手去摸它了',
    'sit_window': '指了指窗户，你就转过头去看外面了',
    'sit_sip': '指了指你的杯子，你就端起来喝了一口，刚放下',
    'sit_swirl': '指了指你的酒杯，你就拿起来晃了晃',
    'sit_write': '指了指你的笔，你就拿起来写了几个字',
    'sit_read': '指了指你手边的书，你就翻了起来',
    'sit_game': '指了指你的手机，你就捧起来打游戏了',
    'sit_shuttle': '指了指你的羽毛球，你就抛着玩起来了',
    'sit_cookie': '指了指盘子里的小饼干，你就拿了一块吃掉了',
    'sit_water': '指了指你的多肉，你就拿水壶给它们浇水了',
    'sit_wind': '指了指点心架，你就用风魔法卷起糖纸玩了',
    'sit_knead': '指了指面团，你就揉起来了',
    'sit_stir': '指了指大碗，你就拿打蛋器搅起来了',
  };

  static const _lights = {
    'day': '现在屋里是白天的光。',
    'dusk': '现在是傍晚，夕阳照进来。',
    'night': '外面天黑了，屋里开着灯。',
    'late': '很晚了，屋里只留了一盏小灯。',
  };

  /// 房间里才有的动作（页面 ACTION_MAP 里 room 开头那几项）和说给模型听的意思。
  static const _actionNames = {
    'pet_cat': '伸手摸摸猫',
    'look_out': '扭头看窗外',
    'stretch_arms': '伸个懒腰',
    'write_down': '拿起笔写几个字',
    'read_book': '翻翻手边的书',
    'swirl_wine': '晃晃酒杯',
    'water_plants': '拿水壶给多肉浇水',
    'play_shuttle': '抛着羽毛球玩',
    'play_phone': '捧起手机打游戏',
    'wind_magic': '用一点风魔法卷起糖纸',
    'knead_dough': '揉面团',
    'stir_bowl': '搅面糊',
  };

  static Set<String> get actionNames => _actionNames.keys.toSet();

  /// 页面上的坐姿动作 → 她在做什么。点头、挥手这类跟着说话走的不算。
  static const _deeds = {
    'sit_pet': '摸猫',
    'sit_window': '看窗外发呆',
    'sit_sip': '喝东西',
    'sit_chin': '托着下巴',
    'sit_stretch': '伸懒腰',
    'sit_write': '写字',
    'sit_read': '看书',
    'sit_game': '打手机游戏',
    'sit_shuttle': '抛羽毛球玩',
    'sit_swirl': '晃着酒杯',
    'sit_cookie': '吃小饼干',
    'sit_water': '给多肉浇水',
    'sit_nails': '看自己的指甲',
    'sit_wind': '用风魔法卷糖纸玩',
    'sit_knead': '揉面团',
    'sit_stir': '搅面糊',
    'sit_dream': '捧着脸出神',
    'sit_doze': '撑着脸打瞌睡',
    'sit_think': '托着下巴想事情',
    'sit_yawn': '打哈欠',
  };

  // 照着 Blender 里建的房间写的（tool/room_author/<房间>.py）；左右按她自己的左右手说。
  static const _rooms = <String,
      ({String place, String desk, String around, String window, List<String> actions})>{
    'suwan': (
      place: '自己宿舍的木桌前',
      desk: '左手边趴着一只橘猫，在合上的笔记本电脑上睡觉（就是宿舍楼下你常喂的那只，跟着你上来了）；'
          '面前是改到一半的论文和一支笔，右手边一杯热咖啡，还有手机、笔筒、绿色台灯',
      around: '上床下桌的木架子和满满的书架，小柜子上有微波炉、热水壶，墙上贴着照片和山景海报',
      window: '楼群和树',
      actions: ['pet_cat', 'write_down', 'look_out', 'stretch_arms'],
    ),
    'xiaoman': (
      place: '自己宿舍的书桌前',
      desk: '右手边一杯珍珠奶茶和一只羽毛球，面前横着手机，左手边一碗麻辣烫，还有头戴耳机和画着红笔的作业',
      around: '墙上的软木板贴满照片、课程表和便利贴，挂着两支羽毛球拍；架子上有奖杯、仙人掌、一堆零食和泡面，角落有个懒人沙发',
      window: '学校的体育馆和教学楼，窗台上摆着几个小玩偶',
      actions: ['play_shuttle', 'play_phone', 'look_out', 'stretch_arms'],
    ),
    'xianing': (
      place: '图书馆靠窗的老位置',
      desk: '面前摊着笔记本和笔，左手边一本翻开的书，右手边一杯抹茶拿铁和一小块抹茶蛋糕，还有便利贴、荧光笔、一摞参考书和绿罩台灯',
      around: '一整面深色的书架，架子上有个地球仪；旁边空着的椅子上放着书包',
      window: '红砖的教学楼和一片金黄的银杏',
      actions: ['read_book', 'write_down', 'look_out', 'stretch_arms'],
    ),
    'zhiyi': (
      place: '自己公寓落地窗前的长桌边',
      desk: '左手边趴着你养的英短猫年糕，它在垫子上睡着；面前是改到第七版的方案和一支钢笔，右手边一杯红酒，还有眼镜、设计杂志、色卡、香薰蜡烛和一瓶开了的红酒',
      around: '年糕的猫爬架、蓝色单人沙发和小圆几、一面书架，墙上挂着展览海报',
      window: '整片城市高楼和江面',
      actions: ['pet_cat', 'swirl_wine', 'write_down', 'look_out', 'stretch_arms'],
    ),
    'wennian': (
      place: '自己小屋铺着红格子桌布的餐桌前',
      desk: '面前一盘自己烤的小饼干，右手边一杯小熊马克杯装的热牛奶、几只折纸鹤和一盏小房子形状的夜灯（橙红屋顶，窗户会亮），左手边一个小水壶和一托盘多肉、仙人掌，还有绘本和彩笔',
      around: '粉绿相间的小厨房，有粉色烤箱和厨师机；墙上挂着幼儿园小朋友画的画、小红花榜，椅子后面坐着一只大玩具熊',
      window: '邻居家的红屋顶和小山，窗台上排着一溜多肉',
      actions: ['water_plants', 'look_out', 'stretch_arms'],
    ),
    'ram': (
      place: '罗兹瓦尔宅邸会客厅的圆桌前，坐在红丝绒高背椅上',
      desk: '面前一杯红茶，左手边一碟蒸土豆和一套茶壶，右手边三层点心架，摆着马卡龙和小蛋糕',
      around: '烧着火的壁炉，上面有座钟、烛台和花瓶，墙上挂着你和蕾姆的合像',
      window: '宅邸的花园、喷泉和远处的树林',
      actions: ['wind_magic', 'look_out', 'stretch_arms'],
    ),
    'rem': (
      place: '罗兹瓦尔宅邸厨房的料理台边',
      desk: '面前一团正在揉的面团，右手边一只大碗和打蛋器，左手边一杯热茶，角落里摆着针线篮和一个绣着蓝花的绣绷',
      around: '蓝白花砖墙，挂着一排铜锅和勺子；灶上炖着锅、烧着水壶，炉膛里有火',
      window: '树林，窗台上种着几盆香草',
      actions: ['knead_dough', 'stir_bowl', 'look_out', 'stretch_arms'],
    ),
  };
}
