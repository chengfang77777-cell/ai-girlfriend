// 让她“在场”的几件小事，都是纯逻辑，不碰 three.js，浏览器和 Node 测试用同一份：
//   * 姿态：听你说话时侧耳、点头，想事情时歪头，被摸头、被戳脸时的小反应——都是叠在待机动作上的
//     几度头颈转动，由页面套到模型上；
//   * 待机时插哪个小动作：按时段挑（早上伸懒腰、深夜打哈欠揉眼睛），不连着重复；
//   * 鼠标点在她头上哪里算摸头、哪里算戳脸，来回蹭几下也算摸头。
(function(root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.Presence = api;
})(typeof window !== 'undefined' ? window : globalThis, function() {
  'use strict';

  const DEG = Math.PI / 180;
  const clamp = (value, min, max) => Math.max(min, Math.min(max, value));
  const smooth = x => { x = clamp(x, 0, 1); return x * x * (3 - 2 * x); };

  // 手感参数。时间单位秒，角度单位度。
  const DEFAULTS = Object.freeze({
    settleSeconds: 0.35,        // 姿态换过去的快慢
    listenRoll: 4,              // 听你说话：头往一边歪
    listenPitch: -1.5,          // 下巴微收
    listenLean: 2.5,            // 上身往前凑一点
    nodGap: [2.2, 4.6],         // 听的时候隔多久点一下头
    nodDepth: [3.5, 6],         // 点头的幅度
    nodLength: 0.5,
    attentiveLean: 1.2,         // 你在打字：只是微微凑近，不点头
    thinkDelay: 0.45,           // 你发完消息这么久之后才摆出“在想”的样子（回得快就不摆）
    thinkRoll: 5,
    thinkPitch: 3,
    patLength: 1.6,             // 被摸头：低头、轻轻蹭两下
    patDip: 6,
    patSway: 3,
    pokeLength: 0.95,           // 被戳脸：头往另一边躲一下
    pokeRoll: 7,
    pokeYaw: 4,
  });

  /**
   * 姿态。update(dt, state) 返回叠加在待机动作上的角度（弧度）和两个 0~1 的量：
   *   yaw   往屏幕右转为正；pitch 抬头为正；roll 往她自己的左肩歪为正；lean 上身前倾为正；
   *   squint 眯眼（被摸头时舒服地眯起来）；flush 脸红。
   * state：listening 你正在对她说话，attentive 你正在打字，thinking 她在想怎么回你，
   *        quiet 陪学专注中（什么都不做）。
   */
  function createPosture(options = {}) {
    const random = options.random || Math.random;
    const config = {...DEFAULTS, ...(options.config || {})};
    const between = range => range[0] + (range[1] - range[0]) * random();

    const now = {yaw: 0, pitch: 0, roll: 0, lean: 0};
    let side = 1;               // 这一次歪头歪向哪边
    let mode = 'rest';          // rest | listening | attentive | thinking
    let thinkingFor = 0;
    let nodIn = between(config.nodGap), nodT = -1, nodDepth = 0;
    let touch = null;           // {kind, side, t}

    return {
      config,

      /** 被碰了一下。kind：'pat' 摸头 / 'poke' 戳脸；side：戳的是屏幕上的哪一边（-1 左，1 右）。 */
      touch(kind, touchSide = 1) {
        if (kind !== 'pat' && kind !== 'poke') return;
        touch = {kind, side: touchSide < 0 ? -1 : 1, t: 0};
      },

      get touching() { return touch ? touch.kind : null; },

      update(dt, state = {}) {
        dt = Number.isFinite(dt) ? clamp(dt, 0, 0.1) : 0;
        thinkingFor = state.thinking ? thinkingFor + dt : 0;
        const next = state.quiet ? 'rest'
          : state.listening ? 'listening'
          : state.thinking && thinkingFor >= config.thinkDelay ? 'thinking'
          : state.attentive ? 'attentive' : 'rest';
        if (next !== mode) {
          // 每次重新摆姿态时随机挑一边，免得永远往同一边歪
          if (next === 'listening' || next === 'thinking') side = random() < 0.5 ? -1 : 1;
          if (next === 'listening') { nodIn = between(config.nodGap) * 0.6; nodT = -1; }
          mode = next;
        }

        const target = {yaw: 0, pitch: 0, roll: 0, lean: 0};
        if (mode === 'listening') {
          target.roll = side * config.listenRoll * DEG;
          target.pitch = config.listenPitch * DEG;
          target.lean = config.listenLean * DEG;
        } else if (mode === 'attentive') {
          target.lean = config.attentiveLean * DEG;
        } else if (mode === 'thinking') {
          target.roll = side * config.thinkRoll * DEG;
          target.pitch = config.thinkPitch * DEG;
        }
        const k = 1 - Math.exp(-dt / config.settleSeconds);
        for (const key of Object.keys(now)) now[key] += (target[key] - now[key]) * k;

        // 听的时候时不时点一下头
        let nod = 0;
        if (mode === 'listening') {
          if (nodT >= 0) {
            nodT += dt;
            if (nodT >= config.nodLength) { nodT = -1; nodIn = between(config.nodGap); }
          } else {
            nodIn -= dt;
            if (nodIn <= 0) { nodT = 0; nodDepth = between(config.nodDepth) * DEG; }
          }
          if (nodT >= 0) nod = -nodDepth * Math.sin(Math.PI * nodT / config.nodLength) ** 2;
        } else {
          nodT = -1;
        }

        const out = {yaw: now.yaw, pitch: now.pitch + nod, roll: now.roll, lean: now.lean, squint: 0, flush: 0};
        if (touch) {
          touch.t += dt;
          if (touch.kind === 'pat') {
            const p = touch.t / config.patLength;
            if (p >= 1) touch = null;
            else {
              // 0.25 秒低下去，停一会儿，最后 0.5 秒抬回来；中间轻轻左右蹭
              const env = smooth(touch.t / 0.25) * (1 - smooth((touch.t - (config.patLength - 0.5)) / 0.5));
              out.pitch -= config.patDip * DEG * env;
              out.roll += config.patSway * DEG * env * Math.sin(touch.t * Math.PI * 2 * 1.6);
              out.squint = env;
              out.flush = env;
            }
          } else {
            const p = touch.t / config.pokeLength;
            if (p >= 1) touch = null;
            else {
              // 一下子躲开（0.09 秒），再慢慢回来
              const env = smooth(touch.t / 0.09) * (1 - smooth((touch.t - 0.3) / (config.pokeLength - 0.3)));
              out.roll += -touch.side * config.pokeRoll * DEG * env;
              out.yaw += -touch.side * config.pokeYaw * DEG * env;
              out.squint = touch.t < 0.28 ? Math.sin(Math.PI * touch.t / 0.28) : 0;
              out.flush = env * 0.6;
            }
          }
        }
        return out;
      },
    };
  }

  // ---- 待机时插哪个小动作 ----
  // 'g:' 开头的是 gesture-library.js 里的真人动作，其余是动作文件。数字是权重。
  // （代码现算的伸懒腰、揉眼睛、别头发、歪头、犯困已经删掉，只用真人动作和动作文件）
  const IDLE_POOLS = Object.freeze({
    morning: [['g:yawn', 3], ['happy idle.vrma', 2], ['Head Shake idle.vrma', 1], ['g:think', 1]],
    day: [['happy idle.vrma', 3], ['g:think', 2], ['Head Shake idle.vrma', 2]],
    evening: [['happy idle.vrma', 2], ['g:think', 2], ['Head Shake idle.vrma', 2], ['g:yawn', 1]],
    night: [['g:yawn', 4], ['Head Shake idle.vrma', 1], ['g:think', 1]],
  });
  // 心情低落时（mood ≤ 这个值）不挑开心的待机，换成低落的那个
  const LOW_MOOD = -0.3;

  function periodOf(hour) {
    if (hour >= 5 && hour < 10) return 'morning';
    if (hour >= 10 && hour < 18) return 'day';
    if (hour >= 18 && hour < 23) return 'evening';
    return 'night';
  }

  /**
   * 按现在几点挑一个待机小动作，不和上一次的一样。available(name) 返回 false 的不挑。
   * mood 是她此刻的心情（-1 很低落 ~ 1 很开心）：低落时开心的待机换成低落的，开心时开心的多一些。
   */
  function pickIdleVariant(hour, last, random = Math.random, available = () => true, mood = 0) {
    const pool = IDLE_POOLS[periodOf(hour)]
      .map(([name, weight]) => name !== 'happy idle.vrma' ? [name, weight]
        : mood <= LOW_MOOD ? ['sad idle.vrma', weight]
          : [name, mood >= 0.4 ? weight * 1.5 : weight])
      .filter(([name]) => name !== last && available(name));
    if (!pool.length) return null;
    let roll = random() * pool.reduce((sum, [, weight]) => sum + weight, 0);
    for (const [name, weight] of pool) {
      roll -= weight;
      if (roll < 0) return name;
    }
    return pool[pool.length - 1][0];
  }

  /** 两个待机小动作之间隔多久（秒）：不再是每隔十秒准时来一个。 */
  function idleGapSeconds(random = Math.random) {
    return 9 + random() * 14;
  }

  // ---- 摸头、戳脸 ----
  /**
   * 屏幕上的一个点落在她头上的哪里。face 是三个屏幕坐标（像素，y 向下）：
   * top 头顶，eye 两眼中间，chin 下巴尖。眼睛以上（额头、头发）算摸头，眼睛到下巴算戳脸。
   * 返回 {kind: 'pat' | 'poke' | null, side: -1 | 1}，side 是点在脸中线的屏幕左边还是右边。
   */
  function classifyTouch(point, face) {
    const none = {kind: null, side: 1};
    if (!point || !face || !face.top || !face.eye || !face.chin) return none;
    const ux = face.top.x - face.chin.x, uy = face.top.y - face.chin.y;
    const headH = Math.hypot(ux, uy);
    if (!(headH > 4)) return none;
    const nx = ux / headH, ny = uy / headH;      // 沿着头往上的方向
    const dx = point.x - face.eye.x, dy = point.y - face.eye.y;
    const up = dx * nx + dy * ny;                // 比眼睛高多少
    const across = dy * nx - dx * ny;            // 偏到一边多少（屏幕右为正）
    const eyeToTop = (face.top.x - face.eye.x) * nx + (face.top.y - face.eye.y) * ny;
    const eyeToChin = headH - eyeToTop;
    const side = across < 0 ? -1 : 1;
    if (up >= eyeToTop * 0.3 && up <= eyeToTop + headH * 0.22 && Math.abs(across) <= headH * 0.62) {
      return {kind: 'pat', side};
    }
    if (up < eyeToTop * 0.3 && up >= -eyeToChin * 1.05 && Math.abs(across) <= headH * 0.5) {
      return {kind: 'poke', side};
    }
    return none;
  }

  /**
   * 鼠标不按键、在她头顶来回蹭：横向换了三次方向、总共蹭过的距离超过一个头高，就算摸头。
   * move(x, inZone, headH, t) 每次鼠标移动时调用，认出来的那一下返回 true。
   */
  function createRubDetector(options = {}) {
    const window = options.window || 1.6;      // 多少秒以内蹭完
    const cooldown = options.cooldown || 2.5;  // 认出一次之后多久不再认
    let points = [], lastHit = -Infinity;
    return {
      move(x, inZone, headH, t) {
        if (!inZone || !(headH > 0)) { points = []; return false; }
        if (t - lastHit < cooldown) return false;
        points.push({x, t});
        while (points.length && t - points[0].t > window) points.shift();
        let travel = 0, turns = 0, direction = 0;
        for (let i = 1; i < points.length; i++) {
          const step = points[i].x - points[i - 1].x;
          if (Math.abs(step) < 0.5) continue;
          travel += Math.abs(step);
          const d = step > 0 ? 1 : -1;
          if (direction && d !== direction) turns++;
          direction = d;
        }
        if (turns >= 3 && travel >= headH * 1.0) {
          points = [];
          lastHit = t;
          return true;
        }
        return false;
      },
      reset() { points = []; },
    };
  }

  return {createPosture, pickIdleVariant, idleGapSeconds, periodOf, classifyTouch, createRubDetector,
    DEFAULTS, IDLE_POOLS, DEG};
});
