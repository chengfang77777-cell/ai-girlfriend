// 她身上的光跟着背景走：夜空下偏冷、黄昏时身后有一圈暖色的光、房间里是灯的暖黄。
// 原来不管什么背景都是同一套白光，她像是贴在背景上的。
//
// 纯数据和插值，不碰 three.js：每帧给出环境光、主光、背光和轮廓光此刻的颜色、强度、方向，
// 由页面套到灯和材质上。换背景时用 1.2 秒过渡过去。浏览器和 Node 测试用同一份。
(function(root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.SceneLight = api;
})(typeof window !== 'undefined' ? window : globalThis, function() {
  'use strict';

  // 每张背景一套光。颜色是 0xRRGGBB；方向是光源相对她的位置（x 右、y 上、z 朝镜头）。
  //   ambient 环境光；key 主光（正面偏上）；rim 背光（从身后打过来）；
  //   edge 轮廓光：沿着她的轮廓的一圈薄薄的亮边，颜色取背景里最亮的那块。
  // 强度以“亮面接近贴图本色”为准（白光时 ambient 0.9 / key 2.2 / rim 0.6），
  // 有色光只把它往冷或往暖带一点；夜景整体压暗一成左右。
  const PRESETS = Object.freeze({
    gradient_glow: {
      ambient: [0xffffff, 0.90], key: [0xffffff, 2.20, [1, 2, 3]],
      rim: [0xffd1dc, 0.60, [-1, 1, -1]], edge: [0xffe0ea, 0.20],
    },
    sakura_falling: {
      ambient: [0xfff3f5, 0.92], key: [0xfff6ea, 2.15, [1, 2, 3]],
      rim: [0xffc0d4, 0.75, [-1, 1, -1]], edge: [0xffd2e0, 0.28],
    },
    fresh_meadow: {
      ambient: [0xf3fbff, 0.92], key: [0xfffbe6, 2.20, [0.8, 2.2, 2.6]],
      rim: [0xd6f5c4, 0.60, [-1, 1, -1]], edge: [0xf2ffdc, 0.24],
    },
    ice_world: {
      ambient: [0xf0f7ff, 0.93], key: [0xf6fbff, 2.20, [0.9, 2.1, 3]],
      rim: [0xc8e0ff, 0.75, [-1, 1, -1]], edge: [0xe2f0ff, 0.32],
    },
    cozy_room: {
      ambient: [0xffe8d0, 0.84], key: [0xffe2bc, 2.10, [-0.9, 1.6, 2.7]],
      rim: [0xffb46e, 0.85, [1, 0.9, -1.2]], edge: [0xffc488, 0.32],
    },
    sunset_dusk: {
      ambient: [0xe9d2e4, 0.80], key: [0xffd4b2, 2.00, [0.6, 1.3, 3]],
      rim: [0xff9860, 1.15, [-0.5, 0.8, -1.5]], edge: [0xffa468, 0.46],
    },
    dreamy_starry: {
      ambient: [0xd2d8ff, 0.80], key: [0xe8ebff, 1.95, [0.8, 2, 3]],
      rim: [0xffb2d0, 0.75, [-1, 1, -1]], edge: [0xbcc8ff, 0.36],
    },
    mystic_night: {
      ambient: [0xcbe8e8, 0.78], key: [0xe4f5ff, 1.95, [0.8, 2, 3]],
      rim: [0x80ffca, 0.80, [-1, 1.2, -1]], edge: [0x98ffcc, 0.40],
    },
  });
  // 3D 房间里她身上的光，和贴图里烘好的光同一个方向、同一种颜色：
  // 白天窗在她身后偏左，傍晚夕阳从窗口斜进来、台灯刚开，夜里靠台灯，深夜只剩灯串和月光。
  const ROOM_PRESETS = Object.freeze({
    room_day: {
      ambient: [0xfff4e8, 0.90], key: [0xfff6ea, 1.72, [-0.7, 1.7, 2.8]],
      rim: [0xfff0d0, 0.75, [-1.1, 1.0, -1.8]], edge: [0xfff2d8, 0.20],
    },
    room_dusk: {
      ambient: [0xf0cdb8, 0.80], key: [0xffd9b4, 1.80, [-1.5, 1.1, 2.4]],
      rim: [0xffb482, 0.75, [-1.1, 0.8, -1.7]], edge: [0xffbc8c, 0.24],
    },
    room_night: {
      ambient: [0xc9b0b4, 0.62], key: [0xffd2a0, 1.75, [-2.0, 0.9, 2.0]],
      rim: [0x8fa4e8, 0.80, [-0.9, 1.2, -1.5]], edge: [0xffc890, 0.18],
    },
    room_late: {
      ambient: [0xb3a6bc, 0.64], key: [0xeed2bc, 1.12, [1.4, 1.5, 2.0]],
      rim: [0x9db6ff, 0.95, [-1.0, 1.2, -1.6]], edge: [0xa8bcff, 0.24],
    },
  });
  const linear = c => c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
  /**
   * 材质颜色要乘多少，才能抵掉一部分环境光的影响。
   * hue 抵掉几成颜色（0 不管，1 完全还原成白光下的颜色），lum 抵掉几成明暗。
   */
  function balance(v, hue, lum) {
    // 三盏灯真正落到亮面上的份量，是量页面上的皮肤像素拟合出来的；白光那套加起来正好是 1
    const got = ['r', 'g', 'b'].map(c => 0.32 * linear(v.ambient[c]) * v.ambient.intensity + 0.27 * linear(v.key[c]) * v.key.intensity + 0.20 * linear(v.rim[c]) * v.rim.intensity);
    const mean = got[0] * 0.2126 + got[1] * 0.7152 + got[2] * 0.0722, white = 1;
    return got.map(c => Math.pow(mean / Math.max(c, 1e-3), hue) * Math.pow(white / Math.max(mean, 1e-3), lum));
  }

  const DEFAULT_ID = 'gradient_glow';
  const TRANSITION = 1.2;

  const channel = (hex, shift) => ((hex >> shift) & 255) / 255;

  /** 把一套预设摊成一串数，方便整体插值。 */
  function flatten(preset) {
    const out = [];
    for (const [hex, intensity] of [preset.ambient, preset.key, preset.rim, preset.edge]) {
      out.push(channel(hex, 16), channel(hex, 8), channel(hex, 0), intensity);
    }
    out.push(...preset.key[2], ...preset.rim[2]);
    return out;
  }

  function shape(v) {
    const light = i => ({r: v[i], g: v[i + 1], b: v[i + 2], intensity: v[i + 3]});
    return {
      ambient: light(0),
      key: {...light(4), x: v[16], y: v[17], z: v[18]},
      rim: {...light(8), x: v[19], y: v[20], z: v[21]},
      edge: {r: v[12], g: v[13], b: v[14], strength: v[15]},
    };
  }

  const ALL = {...PRESETS, ...ROOM_PRESETS};
  const resolve = id => Object.prototype.hasOwnProperty.call(ALL, id) ? id : DEFAULT_ID;

  /**
   * 某间房自己的光（窗在右边、壁炉在左边……）：在同一时段的通用房间光上改，返回预设名。
   * extra 来自 scene.json，颜色写成 '#rrggbb'；没有要改的就用通用那套。
   */
  function defineRoom(room, mode, extra) {
    const common = 'room_' + mode;
    if (!extra || !ALL[common]) return common;
    const id = common + '_' + room, preset = {...ALL[common]};
    for (const [key, [color, ...rest]] of Object.entries(extra)) preset[key] = [typeof color === 'string' ? parseInt(color.slice(1), 16) : color, ...rest];
    ALL[id] = preset;
    return id;
  }

  function create(options = {}) {
    let id = resolve(options.theme);
    let from = flatten(ALL[id]), to = from, current = from.slice();
    let elapsed = TRANSITION;
    return {
      get id() { return id; },
      /** 换背景。immediate 为 true 时不过渡（页面刚打开时）。 */
      setTheme(value, immediate = false) {
        const next = resolve(value);
        if (next === id && elapsed >= TRANSITION) return id;
        id = next;
        from = current.slice();
        to = flatten(ALL[id]);
        elapsed = immediate ? TRANSITION : 0;
        if (immediate) current = to.slice();
        return id;
      },
      /** 还在过渡中（页面据此决定要不要每帧往灯上写） */
      get settling() { return elapsed < TRANSITION; },
      update(dt) {
        if (elapsed < TRANSITION) {
          elapsed = Math.min(TRANSITION, elapsed + (Number.isFinite(dt) ? Math.max(0, dt) : 0));
          let k = elapsed / TRANSITION;
          k = k * k * (3 - 2 * k);
          for (let i = 0; i < current.length; i++) current[i] = from[i] + (to[i] - from[i]) * k;
        }
        return shape(current);
      },
    };
  }

  return {create, balance, defineRoom, PRESETS, ROOM_PRESETS, DEFAULT_ID, TRANSITION};
});
