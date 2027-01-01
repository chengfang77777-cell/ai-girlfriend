// 站着时的动作：主待机、待机小动作、道谢。不用动捕文件，按每个模型自己的身材逐帧算出来，自己导入的模型也适用。
//
// 原来用的动捕待机是男演员录的：两脚岔开、膝盖一直弯着、胳膊架在身体两侧。这里重新定了站法：
//   两脚并拢，重心轮流落在一条腿上，另一条腿放松；胯和肩膀往相反的方向斜一点；
//   胳膊贴着衣服自然垂下（裙摆、外套有多宽先量好），手肘微弯，手指放松。
// 脚钉在地上，腿用两节 IK 去够脚；胯怎么动，脚都不会滑。
//
// 坐标和 gesture-library.js 一样：L = 她的左边，U = 上，F = 正前方。角度单位是度，长度单位是米。
(function () {
  'use strict';

  const FPS = 30, D2R = Math.PI / 180;
  const FINGERS = ['Index', 'Middle', 'Ring', 'Little'], JOINTS = ['Proximal', 'Intermediate', 'Distal'];
  const clamp01 = x => Math.min(1, Math.max(0, x));
  /** 起止速度、加速度都是 0 的过渡 */
  const ease = x => { x = clamp01(x); return x * x * x * (10 + x * (-15 + 6 * x)); };
  /** keys = [[时间, 值], …]，相邻两个之间平滑过渡 */
  function track(t, keys) {
    if (t <= keys[0][0]) return keys[0][1];
    for (let i = 1; i < keys.length; i++) {
      const [b, vb] = keys[i], [a, va] = keys[i - 1];
      if (t <= b) return va + (vb - va) * ease((t - a) / (b - a));
    }
    return keys[keys.length - 1][1];
  }
  const bump = (t, a, b, c, d) => track(t, [[a, 0], [b, 1], [c, 1], [d, 0]]);
  /** 缓慢、不重复的小起伏（约 -1~1）。都是整圈数，循环时首尾接得上；0 秒时正好是 0，别的动作从那里接。 */
  function wave(t, D, seed, low = .1, high = .32) {
    let sum = 0;
    for (let i = 0; i < 3; i++) {
      const u = Math.sin((seed * 12.9898 + i * 78.233) * 43.7585), v = u - Math.floor(u);
      const turns = Math.max(1, Math.round((low + (high - low) * (i + v) / 3) * D));
      sum += (Math.sin(2 * Math.PI * (turns * t / D + v)) - Math.sin(2 * Math.PI * v)) / (i + 1.4);
    }
    return sum * .72;
  }

  // 每个人的站法：feet 两脚踝离正中多远（占髋宽的比例），toe 脚尖朝外几度（负数是内八），
  // step 放松的那只脚往前多少，sway 重心换得多大，elbow 垂着的手肘弯多少，tilt 头平时歪几度，side 先站哪条腿，
  // yaw 身子侧过去几度（脸还是朝着你），L / R 两只手平时放哪（见 POSES）
  const STYLES = {
    '': {feet: .55, toe: 9, step: .035, sway: 1, elbow: 20, tilt: 1, side: 1, yaw: 8, L: 'clasp', R: 'clasp'},
    温柔学姐: {feet: .52, toe: 10, step: .040, sway: .95, elbow: 20, tilt: 2, side: 1, yaw: 10, L: 'clasp', R: 'clasp'},
    活泼青梅: {feet: .58, toe: 4, step: .030, sway: 1.15, elbow: 22, tilt: -3, side: -1, yaw: -8, L: 'back', R: 'back'},
    傲娇同桌: {feet: .52, toe: 8, step: .035, sway: 1.15, elbow: 16, tilt: -1.5, side: -1, yaw: -12, L: 'side', R: 'hold'},
    知性御姐: {feet: .46, toe: 12, step: .055, sway: 1.2, elbow: 18, tilt: 2, side: 1, yaw: 12, L: 'side', R: 'hold'},
    治愈邻家: {feet: .60, toe: -4, step: .020, sway: .9, elbow: 22, tilt: 3, side: 1, yaw: 6, L: 'clasp', R: 'clasp'},
    拉姆: {feet: .50, toe: 7, step: .020, sway: .8, elbow: 18, tilt: -1.5, side: -1, yaw: -9, L: 'side', R: 'hold'},
    蕾姆: {feet: .50, toe: 7, step: .020, sway: .8, elbow: 18, tilt: 2, side: 1, yaw: 8, L: 'clasp', R: 'clasp'},
  };

  // 手的位置。三个数都是 [往自己这一侧的外面, 上, 前]，左右手自动镜像；距离单位是米（按身高缩放）。
  //   at 身上哪一点（gesture-library.js 量好的表面点），off 离它多远，grip 手上哪一点对过去；
  //   dir 手指朝哪，palm 掌心朝哪，pole 手肘朝哪；curl 手指握多紧（0 伸直 ~ 1 拳头），lift 肩膀跟着抬几度
  const POSES = {
    // 捂嘴打哈欠
    yawn: {at: 'mouth', off: [.014, .006, .030], grip: 'indexMid', dir: [-.82, .54, .02], palm: [-.05, -.10, -1], pole: [.55, -1, .15], curl: .20, lift: 5},
    // 掩着嘴笑
    giggle: {at: 'mouth', off: [.006, .010, .027], grip: 'indexMid', dir: [-.72, .66, -.05], palm: [-.1, -.25, -1], pole: [.5, -1, .1], curl: .34, lift: 4},
    // 手指抵着下巴
    chin: {at: 'chin', off: [.012, .006, .020], grip: 'indexMid', dir: [-.55, .80, -.12], palm: [-.45, -.15, -.9], pole: [.12, -1, .55], curl: .5, point: .35, lift: 2},
    // 托着另一只手的手肘
    support: {needs: true, curl: .22},
    // 摊手
    open: {at: 'belly', off: [.185, .10, .13], grip: 'wrist', dir: [.80, .10, .60], palm: [-.05, 1, .12], pole: [.35, -1, -.55], curl: .16},
    // 手心朝上往前一递（边说边比划、飞吻送出去）
    offer: {at: 'belly', off: [.15, .17, .19], grip: 'wrist', dir: [.42, .30, .85], palm: [-.35, .9, -.25], pole: [.45, -1, -.35], curl: .18},
    kiss: {at: 'mouth', off: [.004, .028, .020], grip: 'indexTip', dir: [-.42, .86, -.28], palm: [-.1, -.3, -1], pole: [.5, -1, .1], curl: .2, lift: 4},
    blow: {at: 'sternum', off: [.115, .055, .21], grip: 'wrist', dir: [.30, .42, .85], palm: [-.25, .85, -.45], pole: [.55, -1, 0], curl: .08, lift: 3},
    // 竖起食指
    index: {at: 'sternum', off: [.17, .075, .10], grip: 'wrist', dir: [-.05, 1, .10], palm: [-.25, -.08, 1], pole: [.45, -1, -.25], curl: 1, point: 0},
    // 双手收到胸口（吓一跳）
    startle: {at: 'sternum', off: [.050, -.020, .050], grip: 'palm', dir: [-.42, .90, .05], palm: [-.25, 0, -1], pole: [.6, -1, -.05], curl: .38, lift: 7},
    salute: {at: 'eye', off: [.030, .032, .016], grip: 'indexTip', dir: [-.80, .60, .02], palm: [-.25, -.45, .85], pole: [1, -.45, .1], curl: .05, lift: 8},
    // 挥手：wave 让前臂左右摆
    wave: {at: 'free', off: [.155, .125, .13], grip: 'wrist', dir: [.02, 1, .06], palm: [-.12, -.05, 1], pole: [.45, -1, -.15], curl: .08, lift: 6, wave: true},
    // 叉腰
    waist: {at: 'hip', off: [.022, .020, .015], grip: 'palm', dir: [-.25, -.55, .80], palm: [-1, .05, -.05], pole: [1, -.35, -.55], curl: .42},
    // 握拳举在胸前、举到肩上
    fist: {at: 'sternum', off: [.095, -.005, .095], grip: 'wrist', dir: [-.10, 1, .12], palm: [-.55, 0, -.85], pole: [.6, -1, -.1], curl: 1, lift: 4},
    fistUp: {at: 'free', off: [.085, .235, .105], grip: 'wrist', dir: [-.05, 1, .05], palm: [-.8, 0, .5], pole: [.85, -.6, .5], curl: 1, lift: 12},
    // 鼓掌：clap 让两手分开
    clap: {at: 'sternum', off: [.004, -.030, .125], grip: 'palm', dir: [-.05, .82, .55], palm: [-1, 0, .02], pole: [.8, -1, -.1], curl: .06, clap: true},
    heart: {at: 'sternum', off: [.030, -.035, .020], grip: 'palm', dir: [-.85, .50, .05], palm: [-.05, 0, -1], pole: [.6, -1, -.1], curl: .12},
    side: {}, clasp: {}, back: {}, hold: {needs: true, curl: .30},
  };

  // 每段动作：at(t) 给出这一刻身体各处要多少，没写的按待机来；L / R 是手的安排 [[时间, 放哪], …]，
  // 没写的手一直放在平时的位置（'base'）。
  //   weight 重心（1 = 左腿，-1 = 右腿）；lean 欠身；nod 低头；turn 转头；tilt 歪头；twist 上身转向；
  //   rise 踮脚；hop 跳起来多高；crouch 屈膝多少；shrug 耸肩；slump 肩膀往下塌；still 把重心收回正中；
  //   wave / clap 挥手、鼓掌摆到哪
  const once = (a, b, c, d, pose) => [[a, 'base'], [b, pose], [c, pose], [d, 'base']];
  const swing = (t, a, b, hz) => bump(t, a, a + .3, b - .3, b) * Math.sin(2 * Math.PI * hz * (t - a));
  const CLIPS = {
    idle: {dur: 24, loop: true, at: (t, D, s) => ({
      weight: s.side * track(t, [[0, 1], [8.2, 1], [10.4, -.7], [18.4, -.7], [20.8, 1], [D, 1]]),
      turn: track(t, [[3.4, 0], [4.1, 6], [6.0, 5], [6.8, -1], [12.6, -1], [13.4, -7], [15.2, -6], [16.1, 0], [D, 0]]),
      tilt: track(t, [[2.2, 0], [3.6, 2.5], [6.4, 2.5], [7.6, 0], [13.0, 0], [14.4, -2.5], [16.0, -2.5], [17.4, 0]]),
      nod: track(t, [[9.0, 0], [9.9, 3], [11.0, 0]]),
    })},
    // 双手叠在身前，安静站一会儿
    rest: {dur: 9.5, L: once(.3, 1.4, 7.9, 9.1, 'clasp'), R: once(.5, 1.6, 7.7, 8.9, 'clasp'), at: t => ({
      weight: track(t, [[2.2, 1], [4.0, .2], [6.4, .2], [8.2, 1]]),
      turn: track(t, [[2.4, 0], [3.1, -7], [5.0, -7], [5.8, 2], [7.0, 2], [7.8, 0]]), tilt: 3.5 * bump(t, 2.0, 3.0, 6.6, 7.8), nod: 2 * bump(t, 1.0, 1.8, 7.0, 8.2),
    })},
    // 开心：双手叠在身前，身子左右晃两下，轻轻踮脚
    happy: {dur: 5.2, L: once(.15, 1.0, 4.1, 5.0, 'clasp'), R: once(.3, 1.15, 3.95, 4.85, 'clasp'), at: t => {
      const on = bump(t, .5, 1.3, 3.9, 4.7), beat = Math.sin(2 * Math.PI * .62 * (t - .9));
      return {sway: .8 * on * beat, still: on, tilt: -7 * on * beat, turn: 3 * on * beat, rise: .6 * on * (.5 - .5 * Math.cos(4 * Math.PI * .62 * (t - .9))), nod: -2 * on, twist: 3 * on * beat};
    }, face: t => ({smile: bump(t, .5, 1.1, 4.0, 4.9)})},
    // 低落：低着头看旁边，肩膀塌下来，手叠在身前
    sad: {dur: 6.4, L: once(.3, 1.4, 5.0, 6.1, 'clasp'), R: once(.45, 1.6, 4.8, 5.9, 'clasp'), at: t => {
      const k = bump(t, .3, 1.7, 4.8, 6.1);
      return {nod: 15 * k, turn: track(t, [[1.6, 0], [2.8, 9], [4.4, 9], [5.6, 0]]), tilt: 3 * k, slump: k, lean: 2.5 * k};
    }, face: t => ({closed: .35 * bump(t, 1.2, 2.2, 4.4, 5.4)})},
    // 左右看看
    look: {dur: 5.6, at: t => ({
      turn: track(t, [[.3, 0], [1.1, 22], [2.1, 21], [3.1, -17], [4.1, -16], [5.1, 0]]), twist: track(t, [[.5, 0], [1.4, 6], [2.3, 6], [3.4, -5], [4.2, -5], [5.3, 0]]),
      nod: track(t, [[.3, 0], [.7, 3], [1.2, -2], [2.2, -1], [2.6, 4], [3.2, 0], [5.0, 0]]), tilt: track(t, [[.4, 0], [1.3, 3], [2.2, 3], [3.3, -3], [4.2, -3], [5.2, 0]]),
    })},
    // 道谢：双手叠到身前，欠身，起来以后歪头笑一下
    thanks: {dur: 4.3, L: once(.1, .85, 3.3, 4.15, 'clasp'), R: once(.2, 1.0, 3.15, 4.0, 'clasp'), at: t => ({
      lean: 21 * bump(t, .75, 1.45, 1.85, 2.65), nod: 9 * bump(t, .65, 1.3, 1.9, 2.7), still: .8 * bump(t, .1, .7, 3.4, 4.2), tilt: 7 * bump(t, 2.45, 2.95, 3.3, 3.95)}),
      face: t => ({closed: bump(t, 1.0, 1.35, 1.9, 2.2), smile: bump(t, 2.2, 2.7, 3.5, 4.2)})},
    // 鞠躬：比道谢深，起得慢
    bow: {dur: 4.2, L: once(.1, .85, 3.2, 4.05, 'clasp'), R: once(.2, 1.0, 3.05, 3.9, 'clasp'), at: t => ({
      lean: 34 * bump(t, .8, 1.6, 2.15, 3.1), nod: 10 * bump(t, .7, 1.45, 2.2, 3.1), still: bump(t, .1, .7, 3.3, 4.1)}), face: t => ({closed: bump(t, 1.0, 1.4, 2.3, 2.7)})},
    // 点头：先微微抬一下，再点两下，第二下轻
    nod: {dur: 1.9, at: t => ({nod: track(t, [[.15, 0], [.32, -2.5], [.60, 11], [.86, 1], [1.10, 7], [1.5, 0]]), lean: 2 * bump(t, .3, .6, 1.1, 1.6), tilt: 2 * bump(t, .2, .6, 1.2, 1.7)})},
    // 连连点头：身子跟着往前凑
    agree: {dur: 2.7, at: t => ({nod: track(t, [[.15, 0], [.30, -2], [.54, 10], [.76, 2], [.98, 9], [1.20, 2], [1.42, 7], [1.9, 0]]), lean: 4 * bump(t, .3, .8, 1.5, 2.3), tilt: 4 * bump(t, .4, .9, 1.7, 2.4)}),
      face: t => ({smile: bump(t, .4, .9, 1.8, 2.5)})},
    // 摇头：上身略往后收
    refuse: {dur: 2.4, at: t => ({turn: track(t, [[.15, 0], [.45, 15], [.80, -15], [1.13, 12], [1.44, -9], [1.9, 0]]), tilt: track(t, [[.15, 0], [.45, 2], [.80, -2], [1.13, 2], [1.9, 0]]), nod: 4 * bump(t, .2, .6, 1.4, 2.0), lean: -2 * bump(t, .2, .6, 1.5, 2.1)}),
      face: t => ({closed: .55 * bump(t, .3, .5, 1.3, 1.6)})},
    // 打哈欠：吸气时肩膀提起来、头往后仰，手捂上去；呼出来以后肩膀落下，眯着眼歪一下头
    yawn: {dur: 5.4, R: once(.35, 1.25, 3.35, 4.25, 'yawn'), at: t => ({
      nod: track(t, [[.3, 0], [.9, 3], [1.9, -9], [2.7, -8], [3.5, 5], [4.2, 4], [5.0, 0]]), shrug: track(t, [[.6, 0], [1.9, 1], [2.6, .9], [3.4, -.15], [4.2, 0]]), lean: track(t, [[.6, 0], [1.9, -3], [2.6, -3], [3.6, 2], [4.8, 0]]),
      tilt: track(t, [[.8, 0], [1.6, -4], [2.8, -4], [3.7, 4], [4.4, 4], [5.1, 0]]), turn: track(t, [[.6, 0], [1.5, -5], [3.0, -5], [4.0, 0]]), still: .5 * bump(t, .5, 1.5, 3.4, 4.8)}),
      face: t => ({open: track(t, [[.85, 0], [1.6, .55], [2.0, .85], [2.6, .8], [3.2, 0]]), closed: track(t, [[.9, 0], [1.5, .8], [1.8, 1], [3.1, 1], [3.6, .45], [4.0, .5], [4.6, 0]])})},
    // 想事情：手指抵着下巴，另一只手托着手肘，眼睛往斜上方看
    think: {dur: 5.8, L: once(.35, 1.2, 4.6, 5.45, 'support'), R: once(.2, 1.1, 4.5, 5.4, 'chin'), at: t => ({
      tilt: track(t, [[.4, 0], [1.3, -6], [2.8, -6], [3.4, -3], [4.4, -3], [5.3, 0]]), turn: track(t, [[.5, 0], [1.4, 9], [2.7, 9], [3.4, -2], [4.4, -2], [5.2, 0]]), nod: track(t, [[.5, 0], [1.4, -4], [2.7, -4], [3.4, 5], [4.4, 4], [5.2, 0]]), still: .4 * bump(t, .3, 1.3, 4.4, 5.5)})},
    // 摊手耸肩
    shrug: {dur: 2.9, L: once(.12, .72, 1.75, 2.55, 'open'), R: once(.15, .78, 1.75, 2.55, 'open'), at: t => ({
      shrug: track(t, [[.2, 0], [.80, 1], [1.5, .85], [2.2, 0]]), tilt: 9 * bump(t, .3, .9, 1.7, 2.5), nod: track(t, [[.2, 0], [.8, 3], [1.6, 2], [2.4, 0]]), still: .5 * bump(t, .2, .8, 1.8, 2.7)}), face: t => ({closed: .9 * bump(t, .55, .75, 1.15, 1.4)})},
    // 掩嘴笑：肩膀一耸一耸
    laugh: {dur: 4.0, R: once(.15, .85, 3.0, 3.8, 'giggle'), at: t => {
      const on = bump(t, .7, 1.1, 2.6, 3.1), beat = .5 - .5 * Math.cos(2 * Math.PI * 3.1 * (t - .7));
      return {shrug: .38 * on * beat, lean: track(t, [[.4, 0], [1.1, 6], [2.5, 5], [3.4, 0]]) + .9 * on * beat, nod: track(t, [[.4, 0], [1.1, 7], [2.4, 5], [3.4, 0]]) + 1.2 * on * beat, tilt: 6 * bump(t, .5, 1.2, 2.7, 3.6), turn: -5 * bump(t, .5, 1.2, 2.6, 3.5), still: .4 * bump(t, .3, 1, 2.8, 3.8)};
    }, face: t => ({closed: bump(t, .7, .95, 2.7, 3.0), smile: bump(t, .3, .8, 3.2, 3.9)})},
    // 飞吻：指尖碰一下嘴唇，再往前送出去
    blow_kiss: {dur: 3.8, R: [[.15, 'base'], [.95, 'kiss'], [1.35, 'kiss'], [1.95, 'blow'], [2.55, 'blow'], [3.55, 'base']], at: t => ({
      lean: track(t, [[.3, 0], [1.0, -1], [1.4, -1], [2.0, 6], [2.5, 5], [3.4, 0]]), tilt: track(t, [[.4, 0], [1.1, 4], [1.5, 4], [2.1, 8], [2.7, 8], [3.5, 0]]), nod: track(t, [[.4, 0], [1.1, 3], [1.9, -4], [2.6, -3], [3.4, 0]]), rise: .35 * bump(t, 1.4, 1.95, 2.3, 2.9)}),
      face: t => ({closed: bump(t, .8, 1.0, 1.35, 1.55), purse: .5 * bump(t, .8, 1.05, 1.9, 2.2), smile: bump(t, 1.9, 2.3, 3.0, 3.7)})},
    // 欢呼：握拳收到胸前，举起来蹦两下
    cheer: {dur: 3.6, L: [[.1, 'base'], [.62, 'fist'], [.72, 'fist'], [1.12, 'fistUp'], [2.45, 'fistUp'], [3.35, 'base']], R: [[.1, 'base'], [.62, 'fist'], [.72, 'fist'], [1.12, 'fistUp'], [2.45, 'fistUp'], [3.35, 'base']], at: t => {
      const jump = a => t > a && t < a + .42 ? 4 * ((t - a) / .42) * (1 - (t - a) / .42) : 0;
      return {still: bump(t, .1, .6, 2.6, 3.5), hop: .055 * jump(1.02) + .045 * jump(1.68), crouch: .045 * (bump(t, .55, .86, .90, 1.04) + bump(t, 1.40, 1.55, 1.57, 1.70) + .8 * bump(t, 2.06, 2.20, 2.24, 2.55)),
        nod: track(t, [[.3, 0], [.85, 5], [1.2, -5], [2.4, -4], [3.1, 0]]), lean: track(t, [[.4, 0], [.86, 5], [1.15, -3], [2.4, -2], [3.2, 0]]), tilt: 5 * bump(t, 1.7, 2.0, 2.5, 3.2)};
    }, face: t => ({smile: bump(t, .3, .8, 2.9, 3.5), closed: bump(t, 1.0, 1.15, 2.2, 2.45)})},
    // 竖起食指：对了，说到这个
    point: {dur: 3.2, R: once(.12, .75, 2.2, 3.0, 'index'), at: t => ({tilt: 6 * bump(t, .3, .9, 2.1, 2.9), nod: track(t, [[.3, 0], [.65, -3], [1.0, 4], [1.35, 0], [2.6, 0]]), lean: 4 * bump(t, .3, .9, 2.1, 2.9), beat: bump(t, .75, .95, 1.0, 1.3) + .7 * bump(t, 1.3, 1.5, 1.55, 1.85)}),
      face: t => ({smile: .7 * bump(t, .4, .9, 2.4, 3.1)})},
    // 吓一跳：肩膀一缩，双手收到胸口，身子往后一退，再慢慢松下来
    surprised: {dur: 2.9, L: once(.06, .52, 1.55, 2.65, 'startle'), R: once(.04, .48, 1.65, 2.75, 'startle'), at: t => ({
      shrug: track(t, [[.04, 0], [.32, 1], [.9, .7], [1.7, 0]]), lean: track(t, [[.04, 0], [.34, -7], [.9, -5], [1.9, 1], [2.6, 0]]), nod: track(t, [[.04, 0], [.34, -5], [.9, -3], [1.8, 5], [2.6, 0]]), rise: .4 * bump(t, .04, .30, .36, .75), tilt: 4 * bump(t, 1.2, 1.7, 2.0, 2.7), still: .8 * bump(t, .05, .4, 1.6, 2.7)}),
      face: t => ({open: .30 * bump(t, .05, .25, .7, 1.3), closed: bump(t, 1.55, 1.75, 1.95, 2.2)})},
    // 俏皮地敬个礼
    salute: {dur: 2.9, R: once(.12, .68, 1.75, 2.6, 'salute'), at: t => ({still: bump(t, .1, .6, 1.8, 2.7), tilt: track(t, [[.2, 0], [.7, -4], [1.2, -4], [1.6, -8], [1.9, -8], [2.7, 0]]), nod: track(t, [[.2, 0], [.7, -2], [1.25, -2], [1.5, 4], [1.9, 0]]), rise: .25 * bump(t, .3, .65, .75, 1.1)}),
      face: t => ({smile: bump(t, .3, .8, 2.2, 2.8)})},
    // 边说边比划：右手往外一递，左手跟上，再收回来
    explain: {dur: 5.4, R: [[.2, 'base'], [.95, 'offer'], [1.9, 'offer'], [2.7, 'open'], [3.7, 'open'], [4.7, 'base']], L: [[1.5, 'base'], [2.4, 'open'], [3.6, 'open'], [4.6, 'base']], at: t => ({
      nod: track(t, [[.4, 0], [1.0, 4], [1.5, 0], [2.5, 4], [3.0, 0], [3.6, 3], [4.4, 0]]), tilt: track(t, [[.4, 0], [1.2, 5], [2.1, 4], [2.8, -5], [3.8, -4], [4.8, 0]]), turn: track(t, [[.5, 0], [1.2, -5], [2.1, -4], [2.8, 4], [3.8, 3], [4.8, 0]]), lean: 3 * bump(t, .5, 1.2, 3.8, 4.9), beat: bump(t, 1.1, 1.35, 1.4, 1.75) + bump(t, 2.8, 3.05, 3.1, 3.45)})},
    // 挥手、打招呼
    wave_bye: {dur: 4.2, R: once(.12, .82, 3.0, 3.95, 'wave'), at: t => ({wave: swing(t, .75, 3.1, 1.9), tilt: 6 * bump(t, .4, 1.0, 2.9, 3.8), lean: 2 * bump(t, .4, 1, 2.8, 3.7)}), face: t => ({smile: bump(t, .3, .9, 3.2, 4.0)})},
    greeting: {dur: 3.9, R: once(.12, .82, 2.75, 3.65, 'wave'), at: t => ({wave: swing(t, .75, 2.8, 2.1), tilt: 7 * bump(t, .3, .9, 2.6, 3.5), nod: track(t, [[.3, 0], [.8, -2], [1.3, 4], [1.8, 0]]), lean: 3 * bump(t, .4, 1, 2.6, 3.5), rise: .3 * bump(t, .5, .85, 1.0, 1.5)}), face: t => ({smile: bump(t, .2, .7, 3.0, 3.8)})},
    // 生气：叉着腰，扭头哼一声
    angry: {dur: 4.6, L: once(.12, .85, 3.5, 4.35, 'waist'), R: once(.18, .92, 3.5, 4.35, 'waist'), at: t => ({
      still: .5 * bump(t, .2, .9, 3.6, 4.4), lean: track(t, [[.3, 0], [1.0, 5], [1.7, 5], [2.3, -2], [3.4, -1], [4.2, 0]]), nod: track(t, [[.3, 0], [1.0, 5], [1.7, 5], [2.3, -6], [3.3, -5], [4.2, 0]]), turn: track(t, [[1.65, 0], [2.25, 24], [3.3, 22], [4.1, 0]]), tilt: track(t, [[1.7, 0], [2.3, -4], [3.3, -4], [4.1, 0]]), shrug: .3 * bump(t, 1.8, 2.2, 2.5, 3.0)}),
      face: t => ({closed: bump(t, 1.85, 2.1, 3.0, 3.35)})},
    // 鼓掌
    clap: {dur: 3.4, L: once(.1, .68, 2.55, 3.25, 'clap'), R: once(.1, .68, 2.55, 3.25, 'clap'), at: t => ({
      clap: t < .68 ? 1 : t > 2.55 ? 1 : .5 + .5 * Math.cos(2 * Math.PI * 3 * (t - .68)) * 1, tilt: 6 * bump(t, .4, 1.0, 2.4, 3.1), lean: 2 * bump(t, .4, 1, 2.4, 3.1), nod: 2 * bump(t, .4, 1, 2.4, 3.1), rise: .2 * bump(t, .5, .9, 1.4, 2.0)}), face: t => ({smile: bump(t, .3, .8, 2.7, 3.3)})},
  };
  CLIPS.clapping = CLIPS.clap; CLIPS.shake_head = CLIPS.refuse; CLIPS.thankful = CLIPS.thanks;

  function create(THREE, kit) {
    const V = (x = 0, y = 0, z = 0) => new THREE.Vector3(x, y, z), Q = () => new THREE.Quaternion();
    const {analyze, armFrame, armParams, armTarget, mixArm, arrive, keepOut, idleBase, nudgeArm, nativePos, nativeQuat, setNativeQuat, savePose, restorePose} = kit;
    const turnBy = (axis, deg) => Q().setFromAxisAngle(axis, deg * D2R);
    /** 把静止时的一对方向（主方向、参考方向）转到新的一对方向 */
    function basisTurn(d0, r0, d1, r1) {
      const make = (d, r) => {
        const y = r.clone().addScaledVector(d, -r.dot(d)).normalize();
        return new THREE.Matrix4().makeBasis(d, y, V().crossVectors(d, y));
      };
      return Q().setFromRotationMatrix(make(d1.clone().normalize(), r1).multiply(make(d0.clone().normalize(), r0).transpose()));
    }
    /** 四元数绕 axis 转了多少度（-180~180） */
    const twistOf = (q, axis) => { const a = 2 * Math.atan2(V(q.x, q.y, q.z).dot(axis), q.w) / D2R; return ((a + 180) % 360 + 360) % 360 - 180; };

    const ROW = .02, BINS = 36;
    /**
     * 站直时身体（连裙子、外套）的外形：以胯为中心，每 2 厘米一层、每 10 度一格，记最外面有多远。
     * 裙摆是软的，手挨上去会陷进去一点，所以只算四成的蓬度。
     */
    function outline(info) {
      if (info.outline) return info.outline;
      const {L, U, F} = info.axes, hips = info.bonePos.hips, firm = new Map(), soft = new Map(), rel = V();
      for (const v of info.verts) {
        if (v.kind !== 'body' || /Shoulder|Arm|Hand|Thumb|Index|Middle|Ring|Little|Foot|Toes|head|neck/.test(v.bone)) continue;
        rel.subVectors(v.p, hips);
        const u = rel.dot(U); if (u < -.5 || u > .32) continue;
        const l = rel.dot(L), f = rel.dot(F), key = Math.floor(u / ROW) * 100 + Math.floor((Math.atan2(f, l) / (2 * Math.PI) + 1) * BINS) % BINS, map = v.soft ? soft : firm, r = Math.hypot(l, f);
        if (r > (map.get(key) || 0)) map.set(key, r);
      }
      const at = (l, u, f) => {
        const row = Math.floor(u / ROW), bin = Math.floor((Math.atan2(f, l) / (2 * Math.PI) + 1) * BINS);
        let a = 0, b = 0;
        for (let i = -1; i <= 1; i++) for (let j = -1; j <= 1; j++) {
          const key = (row + i) * 100 + (bin + j + BINS) % BINS;
          a = Math.max(a, firm.get(key) || 0); b = Math.max(b, soft.get(key) || 0);
        }
        return b > a ? (a ? a + (b - a) * .4 : b * .8) : a;
      };
      let front = 0;
      for (let u = -.13; u <= .05; u += ROW) for (const l of [-.05, 0, .05]) {
        const r = at(l, u, .1); front = Math.max(front, Math.sqrt(Math.max(0, r * r - l * l)));
      }
      return (info.outline = {at, front: front || .12});
    }

    const measureLeg = (rest, p) => {
      const S = rest[p + 'UpperLeg'], K = rest[p + 'LowerLeg'], A = rest[p + 'Foot'];
      return {p, a: K.distanceTo(S), b: A.distanceTo(K), d0: K.clone().sub(S), d1: A.clone().sub(K)};
    };
    /** 一条腿：胯在哪就从哪去够钉在地上的脚；膝盖往 toward 那边弯。够不着（跳起来）时脚跟着离地 */
    function reachFoot(vrm, x, F, foot, footQ, toward) {
      const node = n => vrm.humanoid.getNormalizedBoneNode(x.p + n), upper = node('UpperLeg'), lower = node('LowerLeg');
      const S = nativePos(vrm, upper), to = foot.clone().sub(S), d = Math.min(to.length(), (x.a + x.b) * .9995), dir = to.normalize();
      const pole = toward.clone(); pole.addScaledVector(dir, -pole.dot(dir)).normalize();
      const c = Math.min(1, Math.max(-1, (x.a * x.a + d * d - x.b * x.b) / (2 * x.a * d)));
      const knee = S.clone().addScaledVector(dir, x.a * c).addScaledVector(pole, x.a * Math.sqrt(1 - c * c)), end = S.clone().addScaledVector(dir, d);
      setNativeQuat(vrm, upper, basisTurn(x.d0, F, knee.clone().sub(S), pole));
      setNativeQuat(vrm, lower, basisTurn(x.d1, F, end.sub(knee), pole));
      setNativeQuat(vrm, node('Foot'), footQ);
    }

    /**
     * 站着做动捕动作时用：腿和脚换成她自己的站姿，胯只跟着动作相对开头动了多少来动。
     * 上半身的朝向不变（差的那点交给腰）。先摆好待机 0 秒的姿势再调用；返回的函数在摆好动作的每一帧以后调一次。
     */
    function planter(vrm) {
      const h = vrm.humanoid, node = n => h.getNormalizedBoneNode(n), info = analyze(vrm), {U, F} = info.axes, hips = node('hips'), spine = node('spine');
      if (!hips || !spine || !['LowerLeg', 'Foot'].every(n => node('left' + n) && node('right' + n))) return null;
      const rig = h.normalizedHumanBonesRoot || vrm.scene; rig.updateMatrixWorld(true);
      const base = {q: hips.quaternion.clone(), p: hips.position.clone()}, feet = ['left', 'right'].map(p => {
        const footQ = nativeQuat(vrm, node(p + 'Foot'));
        return {leg: measureLeg(info.bonePos, p), at: nativePos(vrm, node(p + 'Foot')), footQ, toward: F.clone().applyQuaternion(footQ), toes: node(p + 'Toes')?.quaternion.clone()};
      });
      let first = null;
      return () => {
        const q = hips.quaternion.clone(), p = hips.position.clone();
        first ||= {q: q.clone().invert(), p};
        hips.quaternion.copy(q).multiply(first.q).multiply(base.q);
        // 胯最多挪几厘米：脚不动，挪远了人就斜着像要倒，沉多了就成了下蹲
        const move = p.clone().sub(first.p), rise = move.dot(U), up = U.clone().multiplyScalar(rise), side = move.sub(up), far = side.length(), most = .04;
        if (far > 1e-6) side.multiplyScalar(most * Math.tanh(far / most) / far);
        hips.position.copy(base.p).add(side).addScaledVector(U, rise < 0 ? .04 * Math.tanh(rise / .04) : rise);
        spine.quaternion.premultiply(q).premultiply(hips.quaternion.clone().invert());
        rig.updateMatrixWorld(true);
        for (const x of feet) { reachFoot(vrm, x.leg, F, x.at, x.footQ, x.toward); if (x.toes) node(x.leg.p + 'Toes').quaternion.copy(x.toes); }
      };
    }

    async function buildClip(vrm, name, opts = {}) {
      const def = CLIPS[name], h = vrm?.humanoid;
      if (!def || !h) return null;
      const info = analyze(vrm), {L, U, F} = info.axes, style = {...STYLES[''], ...(STYLES[opts.style] || {})};
      const node = n => h.getNormalizedBoneNode(n), rig = h.normalizedHumanBonesRoot || vrm.scene, hips = node('hips');
      if (!['LowerLeg', 'Foot', 'LowerArm', 'Hand'].every(n => node('left' + n) && node('right' + n))) return null;
      const all = Object.keys(h.humanBones).filter(n => !/Eye|jaw/.test(n)).map(node).filter(Boolean);
      let saved = savePose(vrm);
      const rest = info.bonePos, shape = outline(info);
      const size = (rest.hips.dot(U) || .9) / .9, D = def.dur;
      h.resetNormalizedPose(); rig.updateMatrixWorld(true);
      const hipLocal = hips.position.clone(), hipParent = nativeQuat(vrm, hips.parent).invert();

      // 手指平时的样子：用原来待机动作里放松的手指；没有就自己弯一点
      const fingers = {};
      if (opts.fingers) {
        const mixer = new THREE.AnimationMixer(vrm.scene); mixer.clipAction(opts.fingers).play(); mixer.setTime(0);
        for (const p of ['left', 'right']) for (const f of ['Thumb', ...FINGERS]) for (const j of ['Metacarpal', ...JOINTS]) { const n = node(p + f + j); if (n) fingers[p + f + j] = n.quaternion.clone(); }
        mixer.stopAllAction(); mixer.uncacheRoot(vrm.scene);
      }
      h.resetNormalizedPose(); rig.updateMatrixWorld(true);

      const legs = {}, arms = {};
      for (const [side, p, g] of [['L', 'left', 1], ['R', 'right', -1]]) {
        const A = rest[p + 'Foot'], half = Math.abs(rest[p + 'UpperLeg'].clone().sub(rest.hips).dot(L));
        legs[side] = {...measureLeg(rest, p), g,
          stand: rest.hips.clone().addScaledVector(U, A.clone().sub(rest.hips).dot(U)).addScaledVector(F, A.clone().sub(rest.hips).dot(F)).addScaledVector(L, g * half * style.feet)};
        const fr = armFrame(vrm, info, side), mid = node(p + 'MiddleProximal');
        arms[side] = {p, g, fr, o: fr.o.clone(), a: fr.lower.position.length(), b: fr.hand.position.length(), palmLen: mid ? mid.position.length() : .08};
      }

      const leg = (side, foot, yaw, lift) => {
        reachFoot(vrm, legs[side], F, foot, turnBy(U, yaw).multiply(turnBy(L, lift)), F.clone().applyQuaternion(turnBy(U, yaw * .7 - legs[side].g * 5)));
        const toes = node(legs[side].p + 'Toes'); if (toes) toes.quaternion.copy(turnBy(L, -lift));
      };

      /** 一条胳膊：手腕到 wrist，手掌朝向 handQ，手肘往 pole 那边弯 */
      function arm(side, wrist, handQ, pole) {
        const x = arms[side], fr = x.fr, S = nativePos(vrm, fr.upper), to = wrist.clone().sub(S);
        const d = Math.min(Math.max(to.length(), Math.abs(x.a - x.b) + .002), (x.a + x.b) * .9992), dir = to.normalize();
        const out = pole.clone().addScaledVector(dir, -pole.dot(dir)).normalize();
        const c = Math.min(1, Math.max(-1, (x.a * x.a + d * d - x.b * x.b) / (2 * x.a * d)));
        const elbow = S.clone().addScaledVector(dir, x.a * c).addScaledVector(out, x.a * Math.sqrt(1 - c * c)), end = S.clone().addScaledVector(dir, d);
        const along = elbow.clone().sub(S).normalize(), fore = end.sub(elbow).normalize(), hinge = V().crossVectors(along, fore);
        if (hinge.lengthSq() < 1e-8) hinge.crossVectors(along, F);
        hinge.normalize();
        setNativeQuat(vrm, fr.upper, basisTurn(fr.vU, fr.hinge, along, hinge));
        // 手掌转过去的角度分一半给前臂，手腕才不会拧成麻花
        const lowerQ = basisTurn(fr.vL, fr.hinge, fore, hinge), roll = twistOf(lowerQ.clone().invert().multiply(handQ), fr.vL);
        setNativeQuat(vrm, fr.lower, lowerQ.multiply(turnBy(fr.vL, Math.max(-85, Math.min(85, roll * .6)))));
        setNativeQuat(vrm, fr.hand, handQ);
      }
      /** 手掌的朝向：手指指向 d，掌心朝 n */
      const handTo = (side, d, n) => basisTurn(arms[side].o, U.clone().negate(), d, n);

      /** 手指：curl 是握多紧，point 是食指单独多紧；平时放松的样子取自原来的待机动作 */
      function fingersOf(side, spec, t) {
        const p = arms[side].p, axis = V().crossVectors(arms[side].o, U.clone().negate()).normalize(), inward = V().crossVectors(F, arms[side].o).normalize(), out = {};
        const curl = spec.curl;
        for (const [i, f] of FINGERS.entries()) for (const [j, joint] of JOINTS.entries()) {
          const name = p + f + joint; if (!node(name)) continue;
          const c = f === 'Index' && spec.point !== undefined ? spec.point : curl;
          const q = c === undefined ? (fingers[name]?.clone() || turnBy(axis, [12, 18, 9][j] + i * 3)) : turnBy(axis, c * [72, 92, 58][j] + (c < .9 ? 3 + i * 2.5 * (1 - c) : 0));
          out[name] = q.multiply(turnBy(axis, 1.4 * wave(t, D, 31 + i + (side === 'L' ? 9 : 0)) * (1 - (curl || 0))));
        }
        const fist = curl > .8 ? 1 : 0;
        for (const [j, near, fold, bend] of [['Metacarpal', 24, 26, 12], ['Proximal', 12, 8, 22], ['Distal', 4, 0, 38]]) {
          const name = p + 'Thumb' + j; if (!node(name)) continue;
          out[name] = curl === undefined ? (fingers[name]?.clone() || Q()) : fist ? turnBy(inward, bend).multiply(turnBy(L, fold)) : turnBy(inward, near * (1 - .35 * curl));
        }
        return out;
      }

      /**
       * 垂着的手：自然垂在大腿外侧、稍微靠前，掌心朝着腿，手肘微弯朝后。裙摆、外套有多宽就让开多少。
       */
      function hanging(side, t) {
        const x = arms[side], g = x.g, S = nativePos(vrm, x.fr.upper);
        // 手跟着胯走，但只跟着歪三成
        const hp = nativePos(vrm, hips), hq = turnBy(U, bodyYaw).slerp(nativeQuat(vrm, hips), .3), S0 = S.clone().sub(hp).applyQuaternion(hq.clone().invert());
        const bearing = (14 + 1.5 * wave(t, D, 5 + g)) * D2R, l = g * Math.cos(bearing), f = Math.sin(bearing), hand = x.palmLen * 1.9;
        const flex = (style.elbow + 1.5 * wave(t, D, 8 + g)) * D2R, reach = Math.sqrt(x.a * x.a + x.b * x.b + 2 * x.a * x.b * Math.cos(flex));
        let u = S0.dot(U) - reach, out = .15;
        for (let i = 0; i < 6; i++) {
          out = shape.at(l, u, f) + .026;
          const dl = l * out - S0.dot(L), df = f * out - S0.dot(F);
          u = S0.dot(U) - Math.sqrt(Math.max(.01, reach * reach - dl * dl - df * df));
        }
        const tip = Math.max(out - .016, shape.at(l, u - hand, f) + .010, shape.at(l, u - hand * .6, f) + .010);
        const place = (r, h) => V().addScaledVector(L, l * r).addScaledVector(U, h).addScaledVector(F, f * r);
        const wrist = place(out, u), d = place(tip, u - hand).sub(wrist).addScaledVector(F, .018).normalize(), n = place(-1, 0).addScaledVector(F, -.12).normalize();
        return {wrist: wrist.applyQuaternion(hq).add(hp), handQ: hq.clone().multiply(handTo(side, d, n)), pole: V().addScaledVector(L, g * .30).addScaledVector(F, -1).applyQuaternion(hq)};
      }
      const depthAt = (u, f) => { let r = 0; for (const l of [-.06, 0, .06]) for (const du of [-.02, 0, .02]) { const x = shape.at(l, u + du, f); r = Math.max(r, Math.sqrt(Math.max(0, x * x - l * l))); } return r; };
      const behind = depthAt(-.03, -.1);

      /** 某个姿势下手腕在哪、手掌朝哪、手肘朝哪 */
      function poseOf(side, name, t, k) {
        const x = arms[side], g = x.g, spec = POSES[name], hq = nativeQuat(vrm, hips), hp = nativePos(vrm, hips);
        const vec = (a, q) => V().addScaledVector(L, g * a[0]).addScaledVector(U, a[1]).addScaledVector(F, a[2]).applyQuaternion(q);
        const at = (l, u, f) => vec([l, u, f], hq).add(hp), S = nativePos(vrm, x.fr.upper), far = (x.a + x.b) * .955;
        if (name === 'side') return hanging(side, t);
        if (name === 'clasp') {
          // 左手贴着身体，右手搭在上面，放在小腹前；胳膊够不着（欠身、胳膊短）就往上挪，手肘始终留着弯
          const near = shape.front + (side === 'L' ? .028 : .052), out = x.palmLen * (side === 'L' ? .62 : .86);
          let high = (side === 'L' ? -.03 : -.042) * size, wrist = at(out, high, near);
          while (wrist.distanceTo(S) > far && high < .2) wrist = at(out, high += .002, near);
          return {wrist, handQ: hq.clone().multiply(handTo(side, vec([-.80, -.60, side === 'L' ? .02 : -.02], Q()), vec([0, -.10, -1], Q()))), pole: vec([.85, -.45, -.55], hq), curl: .12};
        }
        if (name === 'back') {
          // 背着手：右手握着左手腕，贴在腰后
          const wrist = at(side === 'L' ? .030 : .070, side === 'L' ? -.040 : -.022, -(behind + (side === 'L' ? .030 : .052)));
          return {wrist, handQ: hq.clone().multiply(handTo(side, vec([-.86, -.50, side === 'L' ? .05 : .02], Q()), vec([0, .05, -1], Q()))), pole: vec([.55, -.45, -.7], hq), curl: .25};
        }
        if (name === 'hold') {
          // 前臂横在肚子前面，手扶着另一条胳膊的肘弯。肚子、衣服有多厚就往前让多少，手肘也跟着往前
          const o = arms[side === 'L' ? 'R' : 'L'], elbow = nativePos(vrm, o.fr.lower).sub(hp).applyQuaternion(hq.clone().invert());
          const l = Math.abs(elbow.dot(L)) - .062 * size, u = elbow.dot(U) - .012;
          let f = .1; for (let i = 0; i < 4; i++) { const r = shape.at(-g * l, u, f); f = Math.sqrt(Math.max(.0064, r * r - l * l)); }
          f = Math.max(f, depthAt(u, .1) - .012) + .040;
          const reach = vec([-1, 0, 0], Q()).multiplyScalar(.112 * size).addScaledVector(F, elbow.dot(F) + .058 - f).normalize();
          const palm = V().crossVectors(reach, U).multiplyScalar(g).normalize(); if (palm.dot(F) > 0) palm.negate();
          return {wrist: at(-l, u, f), handQ: hq.clone().multiply(handTo(side, reach.addScaledVector(U, .10), palm)), pole: vec([.9, -.75, .35], hq), curl: spec.curl};
        }
        if (name === 'support') {
          // 小臂横在肚子前面，掌心朝上托着另一只手的手肘；肚子、衣服有多厚就往前让多少
          const o = arms[side === 'L' ? 'R' : 'L'], elbow = nativePos(vrm, o.fr.lower).sub(hp).applyQuaternion(hq.clone().invert());
          const l = Math.max(.03, Math.abs(elbow.dot(L)) - .080 * size), u = elbow.dot(U) - .052 * size, f = Math.max(elbow.dot(F) + .010, depthAt(u, .1) + .034);
          const reach = vec([-1, .08, 0], Q()).multiplyScalar(.10 * size).addScaledVector(F, Math.max(-.05, elbow.dot(F) - f)).normalize();
          return {wrist: at(-l, u, f), handQ: hq.clone().multiply(handTo(side, reach, vec([0, 1, -.15], Q()))), pole: vec([.9, -.75, .35], hq), curl: spec.curl};
        }
        const off = spec.off.map(v => v * size), swingBy = spec.wave ? (k.wave || 0) : 0;
        if (spec.clap) off[0] += .055 * size * (k.clap || 0);
        if (k.beat && !spec.wave && !/mouth|chin/.test(spec.at)) off[1] -= .022 * size * k.beat;
        const {point, frameQ} = armTarget(vrm, info, side, {at: spec.at, off});
        // 举着的手跟着上身，但不跟着一起歪
        const handQ = frameQ.clone().multiply(handTo(side, vec(spec.dir, Q()).applyQuaternion(turnBy(F, -g * 20 * swingBy)), vec(spec.palm, Q())));
        if (swingBy) point.add(vec([.045 * size * swingBy, -.006 * Math.abs(swingBy), 0], frameQ));
        return {wrist: point.sub(info.hands[side][spec.grip].clone().applyQuaternion(handQ)), handQ, pole: vec(spec.pole, frameQ), curl: spec.curl, point: spec.point};
      }

      /** 摆好这一刻的全身 */
      const bodyYaw = style.yaw, bodyL = L.clone().applyQuaternion(turnBy(U, bodyYaw)), bodyF = F.clone().applyQuaternion(turnBy(U, bodyYaw));
      function stand(t, k) {
        const s = Math.max(-1, Math.min(1, k.weight)) * style.sway, breath = Math.sin(2 * Math.PI * (t / D) * Math.max(1, Math.round(D * .24)));
        const lean = k.lean || 0, slump = k.slump || 0, twist = k.twist || 0, hop = (k.hop || 0) * size;
        // 胯：往站着的那条腿上移，那一侧高一点；欠身时往后退，人不会往前栽
        const place = rest.hips.clone().addScaledVector(bodyL, (.028 * s + (k.drift || 0) * .003) * size).addScaledVector(bodyF, -.0022 * lean * size);
        const turn = turnBy(U, bodyYaw + twist * .35 - 3 * s).multiply(turnBy(F, 5.2 * s)).multiply(turnBy(L, 2 + lean * .62));
        hips.quaternion.copy(turn);
        const feet = {}, yaw = {}, heel = {};
        for (const side of ['L', 'R']) {
          const x = legs[side], loose = side === (style.side > 0 ? 'R' : 'L');
          yaw[side] = bodyYaw + x.g * (style.toe + (loose ? 6 : 0)); heel[side] = 16 * (k.rise || 0) + 500 * hop;
          feet[side] = x.stand.clone().sub(rest.hips).applyQuaternion(turnBy(U, bodyYaw)).add(rest.hips)
            .addScaledVector(bodyF, ((loose ? style.step : 0) - style.step / 2) * size).addScaledVector(bodyL, loose ? x.g * .006 : 0).addScaledVector(U, .034 * size * (k.rise || 0) + hop);
        }
        // 胯有多高：站着的那条腿差不多伸直
        let high = Infinity;
        for (const side of ['L', 'R']) {
          const x = legs[side], S = rest[x.p + 'UpperLeg'].clone().sub(rest.hips).applyQuaternion(turn).add(place), flat = S.clone().sub(feet[side]);
          const reach = (x.a + x.b) * .9985, across = Math.hypot(flat.dot(L), flat.dot(F));
          high = Math.min(high, feet[side].dot(U) + Math.sqrt(reach * reach - across * across) - S.dot(U));
        }
        place.addScaledVector(U, high - (k.crouch || 0) * size);
        hips.position.copy(hipLocal).add(place.sub(rest.hips).applyQuaternion(hipParent));
        rig.updateMatrixWorld(true);

        const bend = (n, pitch, yawDeg, roll) => { const b = node(n); if (b) b.quaternion.copy(turnBy(U, yawDeg)).multiply(turnBy(F, roll)).multiply(turnBy(L, pitch)); };
        // 腰、胸一节节往回找平：胯斜了，肩膀往反方向斜一点；身子侧着，肩膀往正面转回来一些
        const back = -bodyYaw * .12, shrug = k.shrug || 0;
        bend('spine', -3 + lean * .16 + slump * 4, twist * .3 + 1.4 * s + back, -3.7 * s);
        bend('chest', 0 + lean * .12 + slump * 3 + .5 * breath, twist * .25 + 1.1 * s + back, -2.8 * s);
        bend('upperChest', 1 + lean * .06 + slump * 2 + .4 * breath - 2 * Math.max(0, shrug), twist * .1 + back, -.8 * s);
        const nod = (k.nod || 0) - lean * .12, look = (k.turn || 0) - bodyYaw * .64, tilt = -((k.tilt || 0) + style.tilt * (1 - (k.still || 0)));
        bend('neck', 2 + nod * .4 - slump * 2, look * .4, tilt * .4 + .8 * s); bend('head', -1 + nod * .6, look * .6 - twist * .4, tilt * .6 + 1.3 * s);
        for (const side of ['L', 'R']) {
          const g = legs[side].g, b = node(legs[side].p + 'Shoulder'), up = armLift[side];
          if (b) b.quaternion.copy(turnBy(F, g * (-2.5 + .7 * breath - 5 * slump + 11 * shrug + up))).multiply(turnBy(U, -g * 2 * slump));
        }
        rig.updateMatrixWorld(true);
        for (const side of ['L', 'R']) leg(side, feet[side], yaw[side], heel[side]);
      }

      /** 这一刻某只手在哪两个姿势之间、走到几成 */
      const armLift = {L: 0, R: 0}, armNow = {};
      function armPlan(side, t) {
        const keys = (def[side] || [[0, 'base']]).map(([at, name]) => [at, name === 'base' ? style[side] : name]);
        let i = keys.length - 1; while (i > 0 && t < keys[i][0]) i--;
        const [a, from] = keys[i], next = keys[i + 1];
        const plan = !next || next[1] === from || t <= a ? {from, to: from, w: {lift: 0, turn: 0, hand: 0}} : {from, to: next[1], w: arrive(t, a, next[0])};
        // 背在身后的手拿到前面（或者放回去）先绕到体侧，不从身体里穿过去
        if (plan.from !== plan.to && [plan.from, plan.to].includes('back') && ![plan.from, plan.to].includes('side')) plan.via = [arrive(t, a, a + .62 * (next[0] - a)), arrive(t, a + .28 * (next[0] - a), next[0])];
        armLift[side] = (POSES[plan.from].lift || 0) * (1 - plan.w.lift) + (POSES[plan.to].lift || 0) * plan.w.lift;
        return (armNow[side] = plan);
      }
      function armsAt(t, k) {
        const late = side => POSES[armNow[side].from].needs || POSES[armNow[side].to].needs ? 1 : 0;
        for (const side of ['L', 'R'].sort((a, b) => late(a) - late(b))) {
          const {from, to, w} = armNow[side], fr = arms[side].fr;
          const solve = name => {
            const p = poseOf(side, name, t, k); arm(side, p.wrist, p.handQ, p.pole);
            return {arm: armParams(fr, {upper: fr.upper.quaternion.clone(), lower: fr.lower.quaternion.clone(), hand: fr.hand.quaternion.clone()}), fingers: fingersOf(side, p, t)};
          };
          const a = solve(from), b = from === to ? null : solve(to);
          const via = armNow[side].via;
          if (via) {
            mixArm(fr, a.arm, solve('side').arm, via[0], null);
            const half = armParams(fr, {upper: fr.upper.quaternion.clone(), lower: fr.lower.quaternion.clone(), hand: fr.hand.quaternion.clone()});
            mixArm(fr, half, b.arm, via[1], null);
          } else if (b) mixArm(fr, a.arm, b.arm, w, null);
          fr.upper.updateMatrixWorld(true);
          for (const name in a.fingers) { const n = node(name); n.quaternion.copy(a.fingers[name]); if (b) n.quaternion.slerp(b.fingers[name], w.hand); }
        }
      }

      const base = CLIPS.idle.at(0, CLIPS.idle.dur, style), count = Math.round(D * FPS) + 1, times = [], values = new Map(all.map(n => [n, []])), moves = [];
      let slice = performance.now();
      // 算一会儿就让出一次主线程，画面照常刷新。让出的这会儿她可能换了动作：最后要放回的是现在的姿势
      const breathe = async () => {
        if (!opts.yieldEvery || performance.now() - slice < opts.yieldEvery) return;
        restorePose(saved); rig.updateMatrixWorld(true);
        await new Promise(done => { const c = new MessageChannel(); c.port1.onmessage = () => done(); c.port2.postMessage(0); });
        saved = savePose(vrm); slice = performance.now();
      };
      const seq = [], going = [];
      for (let i = 0; i < count; i++) {
        await breathe();
        const t = i === count - 1 ? D : i / FPS, k = {weight: 1, ...def.at(t, D, style)};
        // 非循环的动作从待机 0 秒的样子出发、回到那里；still 是把重心收回正中，sway 是收回来以后再左右晃
        if (!def.loop) k.weight = base.weight * k.weight * (1 - (k.still || 0)) + (k.sway || 0);
        const live = def.loop ? 1 : .6;
        k.weight += .06 * live * wave(t, D, 3); k.turn = (k.turn || 0) + 1.6 * live * wave(t, D, 11); k.nod = (k.nod || 0) + .9 * live * wave(t, D, 17); k.tilt = (k.tilt || 0) + .8 * live * wave(t, D, 23); k.drift = live * wave(t, D, 27);
        armPlan('L', t); armPlan('R', t); stand(t, k); armsAt(t, k);
        times.push(t);
        seq.push({q: all.map(n => n.quaternion.clone()), p: hips.position.clone()});
        // 手在路上走到几成：中间是 1，两头是 0
        going.push(Object.fromEntries(['L', 'R'].map(side => [side, armNow[side].from === armNow[side].to ? 0 : Math.min(1, 6 * armNow[side].w.lift * (1 - armNow[side].w.lift))])));
      }
      // 手从一处挪到另一处，半路蹭进身体、脸的地方往外让开（停着的姿势本来就算好了，不动）
      const pushes = new Array(count).fill(null), frames = {L: arms.L.fr, R: arms.R.fr}, busy = i => going[i] && (going[i].L || going[i].R);
      for (let i = 0; i < count; i++) {
        if (!busy(i)) continue;
        let end = i; while (busy(end + 1)) end++;
        const part = await keepOut(vrm, info, all, hips, frames, seq.slice(i, end + 1), seq.slice(i, end + 1).map(() => ({L: null, R: null})), breathe);
        part.forEach((push, n) => { pushes[i + n] = push; }); i = end;
      }
      for (let i = 0; i < count; i++) {
        await breathe();
        all.forEach((n, m) => n.quaternion.copy(seq[i].q[m])); hips.position.copy(seq[i].p);
        if (pushes[i]?.L || pushes[i]?.R) {
          rig.updateMatrixWorld(true);
          for (const side of ['L', 'R']) { const push = pushes[i][side], w = going[i][side]; if (push && w) nudgeArm(vrm, frames[side], V(), nativePos(vrm, frames[side].hand).addScaledVector(push, w)); }
        }
        for (const n of all) values.get(n).push(n.quaternion.x, n.quaternion.y, n.quaternion.z, n.quaternion.w);
        moves.push(hips.position.x, hips.position.y, hips.position.z);
      }
      restorePose(saved); vrm.scene.updateMatrixWorld(true);
      const tracks = all.map(n => new THREE.QuaternionKeyframeTrack(n.name + '.quaternion', times.slice(), values.get(n)));
      tracks.push(new THREE.VectorKeyframeTrack(hips.name + '.position', times.slice(), moves));
      // 名字带 g:，页面按“首尾都是待机姿势”的动作来淡入淡出
      const clip = new THREE.AnimationClip((def.loop ? 's:' : 'g:s:') + name, D, tracks);
      // 击掌借这段招呼举手：原来的招呼片段 1.8 秒时手举稳，这里是 1.226 秒
      if (name === 'greeting') clip.userData = {shift: 1.226 - 1.8, start: .12};
      return clip;
    }
    /**
     * 坐着道谢：上身往前欠一点、低头，起来时歪头笑一下。手一直留在坐姿待机时的地方（桌面上、膝上），不抬不滑。
     * baseClip 是坐姿待机。
     */
    function buildSeatedThanks(vrm, baseClip) {
      const h = vrm?.humanoid; if (!h || !baseClip) return null;
      const info = analyze(vrm), {L, F} = info.axes, D = 3.2, node = n => h.getNormalizedBoneNode(n), rig = h.normalizedHumanBonesRoot || vrm.scene;
      const all = Object.keys(h.humanBones).filter(n => !/Eye|jaw/.test(n)).map(node).filter(Boolean), hips = node('hips'), saved = savePose(vrm);
      const base = idleBase(vrm, baseClip);
      restorePose(base); rig.updateMatrixWorld(true);
      const arms = ['L', 'R'].map(side => { const fr = armFrame(vrm, info, side); return {fr, at: nativePos(vrm, fr.hand), q: nativeQuat(vrm, fr.hand)}; });
      const times = [], values = new Map(all.map(n => [n, []])), moves = [], count = Math.round(D * FPS) + 1;
      for (let i = 0; i < count; i++) {
        const t = i === count - 1 ? D : i / FPS, bow = bump(t, .1, .95, 1.35, 2.2), tilt = bump(t, 1.95, 2.45, 2.65, 3.15);
        restorePose(base); rig.updateMatrixWorld(true);
        const bend = (n, pitch, roll = 0) => { const b = node(n); if (b) setNativeQuat(vrm, b, turnBy(F, roll).multiply(turnBy(L, pitch)).multiply(nativeQuat(vrm, b))); };
        bend('spine', 6 * bow); bend('chest', 5 * bow); bend('neck', 5 * bow, -2.5 * tilt); bend('head', 8 * bow, -4.5 * tilt);
        for (const x of arms) { nudgeArm(vrm, x.fr, V(), x.at); setNativeQuat(vrm, x.fr.hand, x.q); }
        times.push(t);
        for (const n of all) values.get(n).push(n.quaternion.x, n.quaternion.y, n.quaternion.z, n.quaternion.w);
        moves.push(hips.position.x, hips.position.y, hips.position.z);
      }
      restorePose(saved); vrm.scene.updateMatrixWorld(true);
      const tracks = all.map(n => new THREE.QuaternionKeyframeTrack(n.name + '.quaternion', times.slice(), values.get(n)));
      tracks.push(new THREE.VectorKeyframeTrack(hips.name + '.position', times.slice(), moves));
      return new THREE.AnimationClip('g:s:thanks', D, tracks);
    }
    return {buildClip, buildSeatedThanks, planter};
  }

  const has = name => Object.prototype.hasOwnProperty.call(CLIPS, name);
  window.StandMotion = {names: Object.keys(CLIPS), has,
    /** 这段动作这一刻的脸：closed 闭眼，open 张嘴，purse 噘嘴，smile 笑，都是 0~1 */
    face: (name, t) => (has(name) && CLIPS[name].face ? CLIPS[name].face(t) : null),
    styles: Object.keys(STYLES).filter(Boolean), create};
})();
