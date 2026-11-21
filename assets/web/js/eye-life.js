// 让她的眼睛像活的：不规则地眨眼、视线小幅游移、偶尔看向别处、想事情时移开视线、
// 鼠标在她旁边动时看过去。
//
// 纯逻辑，不碰 three.js：每帧给出眨眼程度、视线偏角和头该跟过去多少，由页面套到模型上。
// 浏览器和 Node 测试用同一份实现。
(function(root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.EyeLife = api;
})(typeof window !== 'undefined' ? window : globalThis, function() {
  'use strict';

  const DEG = Math.PI / 180;
  const clamp = (value, min, max) => Math.max(min, Math.min(max, value));
  const smooth = x => x * x * (3 - 2 * x);

  // 都是可以调的手感参数。时间单位秒，角度单位度。
  const DEFAULTS = Object.freeze({
    blinkGap: [2.2, 6.0],          // 平时两次眨眼之间隔多久
    blinkGapSpeaking: [1.8, 4.5],  // 说话时眨得勤一点
    blinkGapQuiet: [3.0, 7.0],     // 陪学专注时眨得少一点
    blinkLength: [0.14, 0.2],      // 一次眨眼多长
    doubleBlinkChance: 0.18,       // 连眨两下的概率
    doubleBlinkGap: [0.08, 0.2],
    microGap: [0.6, 2.4],          // 视线小幅游移：多久换一个落点
    microRange: [1.6, 1.0],        // 游移的范围（左右、上下）
    glanceGap: [6, 14],            // 多久看向别处一次
    glanceGapSpeaking: [9, 18],
    glanceHold: [0.6, 1.6],        // 看别处看多久
    glanceHoldSpeaking: [0.35, 0.8],
    glanceYaw: [7, 15],
    glancePitch: [-4, 5],
    thinkYaw: [9, 15],             // 想事情时往斜上方看
    thinkPitch: [5, 9],
    pointerRange: [16, 10],        // 跟鼠标时最多偏多少（左右、上下）
    pointerHold: 2.5,              // 鼠标停下这么久之后看回镜头
    eyeSeconds: 0.045,             // 眼睛跳到新落点的快慢（扫视很快）
    headSeconds: 0.4,              // 头跟过去的快慢
    headShare: [0.4, 0.35],        // 头分担视线偏角的比例（左右、上下）
    headLimit: [7, 4],             // 头最多转多少
  });

  function create(options = {}) {
    const random = options.random || Math.random;
    const config = {...DEFAULTS, ...(options.config || {})};
    const between = range => range[0] + (range[1] - range[0]) * random();

    // ---- 眨眼 ----
    let blinkIn = between([1, 3]); // 离下一次眨眼还有多久
    let blinkT = -1;               // 正在眨的这一下走到哪了；-1 = 没在眨
    let blinkLen = 0.18;
    let secondOfPair = false;      // 下一次是连眨的第二下

    function startBlink() {
      blinkT = 0;
      blinkLen = between(config.blinkLength);
    }

    function scheduleBlink(state) {
      if (!secondOfPair && random() < config.doubleBlinkChance) {
        secondOfPair = true;
        blinkIn = between(config.doubleBlinkGap);
      } else {
        secondOfPair = false;
        blinkIn = between(state.quiet
          ? config.blinkGapQuiet
          : state.speaking ? config.blinkGapSpeaking : config.blinkGap);
      }
    }

    // 闭得快、睁得慢
    function blinkValue() {
      if (blinkT < 0) return 0;
      const k = blinkT / blinkLen;
      const close = 0.38;
      return k < close ? smooth(k / close) : 1 - smooth((k - close) / (1 - close));
    }

    // 视线大幅度换地方时，人常常顺带眨一下
    function maybeBlink(chance) {
      if (blinkT < 0 && random() < chance) startBlink();
    }

    // ---- 视线 ----
    // 偏角（弧度）：x 往屏幕右为正，y 往上为正；(0, 0) 是看着镜头。
    const eye = {x: 0, y: 0};
    const head = {x: 0, y: 0};
    let micro = {x: 0, y: 0};
    let microIn = between(config.microGap);
    let glance = null;
    let glanceIn = between(config.glanceGap);
    let think = null;
    let pointer = null;
    let followPointer = options.followPointer !== false;

    return {
      config,

      /// 鼠标移到了相对她的脸的这个方向：nx、ny 在 -1..1 之间，往右、往上为正。
      pointerAt(nx, ny) {
        if (!followPointer || !Number.isFinite(nx) || !Number.isFinite(ny)) return;
        pointer = {
          x: clamp(nx, -1, 1) * config.pointerRange[0] * DEG,
          y: clamp(ny, -1, 1) * config.pointerRange[1] * DEG,
          age: 0,
        };
      },

      setFollowPointer(value) {
        followPointer = !!value;
        if (!followPointer) pointer = null;
      },

      /// 推进 dt 秒。state：speaking 她在说话，thinking 她在想怎么回你，quiet 陪学专注中。
      /// 返回 blink（0..1）、x / y（眼睛的视线偏角）、headYaw / headPitch（头跟过去的角度）。
      update(dt, state = {}) {
        dt = Number.isFinite(dt) ? clamp(dt, 0, 0.1) : 0;

        if (blinkT >= 0) {
          blinkT += dt;
          if (blinkT >= blinkLen) {
            blinkT = -1;
            scheduleBlink(state);
          }
        } else {
          blinkIn -= dt;
          if (blinkIn <= 0) startBlink();
        }

        if (pointer) {
          pointer.age += dt;
          if (pointer.age > config.pointerHold) pointer = null;
        }

        if (state.thinking) {
          if (!think) {
            const side = random() < 0.5 ? -1 : 1;
            think = {
              x: side * between(config.thinkYaw) * DEG,
              y: between(config.thinkPitch) * DEG,
            };
            maybeBlink(0.6);
          }
        } else if (think) {
          // 想好了，看回来
          think = null;
          maybeBlink(0.6);
        }

        microIn -= dt;
        if (microIn <= 0) {
          micro = {
            x: (random() * 2 - 1) * config.microRange[0] * DEG,
            y: (random() * 2 - 1) * config.microRange[1] * DEG,
          };
          microIn = between(config.microGap);
        }

        if (glance) {
          glance.left -= dt;
          if (glance.left <= 0) {
            glance = null;
            glanceIn = between(
              state.speaking ? config.glanceGapSpeaking : config.glanceGap);
            maybeBlink(0.4);
          }
        } else if (!state.quiet && !state.thinking && !pointer) {
          glanceIn -= dt;
          if (glanceIn <= 0) {
            const side = random() < 0.5 ? -1 : 1;
            glance = {
              x: side * between(config.glanceYaw) * DEG,
              y: between(config.glancePitch) * DEG,
              left: between(
                state.speaking ? config.glanceHoldSpeaking : config.glanceHold),
            };
            maybeBlink(0.5);
          }
        }

        // 谁说了算：鼠标 > 想事情 > 看向别处；都没有就看镜头，带一点游移
        const base = pointer || think || glance || {x: 0, y: 0};
        const targetX = base.x + (pointer ? 0 : micro.x);
        const targetY = base.y + (pointer ? 0 : micro.y);
        const eyeK = 1 - Math.exp(-dt / config.eyeSeconds);
        eye.x += (targetX - eye.x) * eyeK;
        eye.y += (targetY - eye.y) * eyeK;

        const headK = 1 - Math.exp(-dt / config.headSeconds);
        const headX = clamp(base.x * config.headShare[0],
          -config.headLimit[0] * DEG, config.headLimit[0] * DEG);
        const headY = clamp(base.y * config.headShare[1],
          -config.headLimit[1] * DEG, config.headLimit[1] * DEG);
        head.x += (headX - head.x) * headK;
        head.y += (headY - head.y) * headK;

        return {blink: blinkValue(), x: eye.x, y: eye.y, headYaw: head.x, headPitch: head.y};
      },
    };
  }

  return {create, DEFAULTS, DEG};
});
