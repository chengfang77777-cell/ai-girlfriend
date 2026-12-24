(function(root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.EmotionDriver = api;
})(typeof window !== 'undefined' ? window : globalThis, function() {
  'use strict';
  // Warm, layered partial blends: avoid harsh single-channel VRM distortion and give each mood distinct eye/brow nuance.
  // 笑一律用 relaxed（抿嘴笑）。模型的 happy 是闭着眼张大嘴的大笑，只推到三四成时嘴半张、眼神发空，看着很怪。
  const PROFILES = {
    neutral: {},
    happy: {relaxed: .72},
    shy: {relaxed: .42, shy: .24, blush: .20},
    angry: {angry: .35, relaxed: .04},
    sad: {sad: .36, relaxed: .07},
    surprised: {surprised: .35},
    refuse: {angry: .28, sad: .09},
    thankful: {relaxed: .60},
  };
  const ALIASES = {
    happy: ['happy', 'joy'], sad: ['sad', 'sorrow'], angry: ['angry'],
    relaxed: ['relaxed', 'fun'], surprised: ['surprised', 'surprise'],
    shy: ['shy'], blush: ['blush'],
  };
  const SPEAKING = {happy: .66, relaxed: .76, sad: .78, angry: .76,
    surprised: .66, shy: .74, blush: 1};
  // 脸红是画在脸颊上的（模型本身没有脸红的表情），不走上面这些表情通道：哪种心情红多少。
  const BLUSH = {shy: 1, thankful: .3};
  // 表情怎么随时间走（原来是一下短暂的反应，3.3 秒后不管还在不在说话都回到面无表情）：
  //   开头 1.5 秒是完整的一下，之后 1.8 秒收下来；
  //   她还在说这句话时，收到 HOLD 就停住，说完为止；
  //   说完（或者这句没有声音）之后留一层淡淡的底色 AFTERGLOW，过 GLOW_HOLD 秒再用 GLOW_FADE 秒收干净。
  // 收干净之后是完全的面无表情，不会留一个永远挂着的笑。
  const PULSE_HOLD = 1.5, PULSE_FADE = 1.8;
  const HOLD = .62, AFTERGLOW = .32, GLOW_HOLD = 6, GLOW_FADE = 3;
  // 没有声音的回复：按“这句话说了这么久”算
  const SILENT_SPEECH = 2;
  // 心情底色：她这阵子的心情（Flutter 按聊天算好，用 setMood 传过来）。脸上没有别的表情时留一点：
  // 被凶了还没消气是一点点不高兴，难过时有点低落，很开心时嘴角带一点笑；别的表情来了就让给它。
  const MOOD_FACE = {
    happy: {relaxed: .24},
    sad: {sad: .16},
    angry: {angry: .14},
  };
  const smooth = x => { x = Math.max(0, Math.min(1, x)); return x * x * (3 - 2 * x); };
  function normalize(value) {
    const name = String(value || '').trim().toLowerCase();
    return Object.prototype.hasOwnProperty.call(PROFILES, name) ? name : 'neutral';
  }
  function createDriver(options = {}) {
    const now = options.now;
    let clock = now ? now() : 0;
    let startedAt = clock;
    let mood = 'neutral', manager = null, channels = {}, weights = {};
    let pendingReply = null;
    // 这个心情下她上一次在说话的时刻；没说过是 null
    let spokeAt = null;
    let blush = 0;
    // 心情底色：每个表情通道的目标值
    let undertone = {};
    // 开头那一下满多久：击掌、拍照时要比平时久
    let pulseHold = PULSE_HOLD;
    function restart() { startedAt = clock; spokeAt = null; }
    return {
      /**
       * 她这阵子的心情。valence -1（很低落）~ 1（很开心），tone 是脸上带哪种：'happy' | 'sad' | 'angry'，
       * 空的就不带。|valence| 不到 0.2 时什么都不带，到 0.8 时带满。
       */
      setMood(valence, tone) {
        const v = Math.abs(Number(valence) || 0);
        const strength = smooth((v - .2) / .6);
        const face = MOOD_FACE[tone] || {};
        undertone = {};
        for (const [semantic, value] of Object.entries(face)) undertone[semantic] = value * strength;
      },
      /** 心情底色（测试用） */
      get undertone() { return {...undertone}; },
      /** hold：完整的表情保持几秒（拍照时是 Infinity），不给就是平常那一下 */
      setEmotion(value, replyId, hold) {
        if (now) clock = now();
        mood=normalize(value); pendingReply=replyId || null; pulseHold=hold > 0 ? hold : PULSE_HOLD; restart();
      },
      startSpeech(replyId) {
        // Synthesis can take tens of seconds. Renew once at real playback start,
        // never on buffering, replay, cancelled requests or a different reply.
        if (!replyId || replyId !== pendingReply) return false;
        if (now) clock = now();
        pendingReply=null; restart(); return true;
      },
      /** 脸颊上该有多红，0~1（页面拿去画脸红） */
      get blush() { return blush; },
      update(em, dt, speaking) {
        dt = Number.isFinite(dt) ? Math.max(0, Math.min(.1, dt)) : 0;
        clock = now ? now() : clock + dt;
        const age = Math.max(0, clock - startedAt);
        if (speaking) spokeAt = clock;
        // 开头那一下
        const pulse = 1 - smooth((age - pulseHold) / PULSE_FADE);
        // 说完之后过了多久（没出过声的按固定时长算）
        const quiet = clock - (spokeAt === null ? startedAt + SILENT_SPEECH : spokeAt);
        const glow = AFTERGLOW * (1 - smooth((quiet - GLOW_HOLD) / GLOW_FADE));
        const level = mood === 'neutral' ? 0 : Math.max(pulse, speaking ? HOLD : glow);
        // 完全收干净之后又过了多久（卡顿很久再回来时，直接归零而不是慢慢滑下去）
        const settledFor = mood === 'neutral' ? age - 1
          : speaking ? -1 : Math.min(age - (pulseHold + PULSE_FADE), quiet - (GLOW_HOLD + GLOW_FADE));

        const blushTarget = (BLUSH[mood] || 0) * level;
        blush += (blushTarget - blush) * (1 - Math.exp(-3 * dt));
        if (blushTarget === 0 && (blush < .004 || settledFor >= 1)) blush = 0;

        if (!em) return;
        if (manager !== em) {
          manager = em; channels = {}; weights = {};
          const names = Object.keys(em.expressionMap || {});
          for (const [semantic, aliases] of Object.entries(ALIASES)) {
            const actual = names.find(n => aliases.includes(n.toLowerCase()));
            if (actual) { channels[semantic] = actual; weights[actual] = 0; }
          }
        }
        const riseAlpha = 1 - Math.exp(-4.5 * dt);
        const fallRate = mood === 'neutral' ? 5.5 : 3.0;
        const fallAlpha = 1 - Math.exp(-fallRate * dt);
        // Subtle organic facial breathing keeps held/reacting expressions alive rather than static.
        const breath = mood !== 'neutral' && level > .15 ? 1 + .03 * Math.sin(age * 1.8) : 1;
        const profile = PROFILES[mood];
        for (const [semantic, actual] of Object.entries(channels)) {
          let target = profile[semantic] || 0;
          // Missing custom surprise: retain a subtle alert/concerned face.
          if (mood === 'surprised' && !channels.surprised && semantic === 'sad') target = .12;
          target *= level * breath * (speaking ? SPEAKING[semantic] : 1);
          // 心情底色：表情越满让得越多，表情收干净之后留下来
          const base = (undertone[semantic] || 0) * (1 - level) * (speaking ? SPEAKING[semantic] : 1);
          target = Math.max(target, base);
          const alpha = target > weights[actual] ? riseAlpha : fallAlpha;
          weights[actual] += (target - weights[actual]) * alpha;
          if (target === 0 && (weights[actual] < .0008 || settledFor >= 1)) weights[actual] = 0;
          // Own only mood channels. Never reset mouth, blink or gaze channels.
          // Keep internal weights so animation tracks cannot fight the blend.
          em.setValue(actual, weights[actual]);
        }
      },
    };
  }
  return {PROFILES, normalize, createDriver, HOLD, AFTERGLOW};
});
