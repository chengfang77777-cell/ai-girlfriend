const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const Presence = require('../assets/web/js/presence.js');

const DEG = Math.PI / 180;
/** 0~1 之间固定往前走的“随机数”，结果可重复 */
function sequence(start = 0.37) {
  let x = start;
  return () => (x = (x * 9301 + 0.4927) % 1);
}
function run(posture, seconds, state, step = 1 / 60) {
  const frames = [];
  for (let i = 0; i < Math.round(seconds / step); i++) frames.push(posture.update(step, state));
  return frames;
}

test('听你说话：头歪向一边、上身微微前倾，隔几秒点一下头；不听了就回正', () => {
  const posture = Presence.createPosture({random: sequence()});
  const frames = run(posture, 12, {listening: true});
  const settled = frames[frames.length - 1];
  assert.ok(Math.abs(settled.roll) > 3 * DEG && Math.abs(settled.roll) < 5 * DEG, `roll ${settled.roll / DEG}`);
  assert.ok(settled.lean > 2 * DEG);
  // 点头：低头的幅度偶尔明显超过平时的那一点点收下巴
  const deepest = Math.min(...frames.map(f => f.pitch));
  assert.ok(deepest < -4 * DEG, `nod ${deepest / DEG}`);
  let nods = 0;
  for (let i = 1; i < frames.length; i++) {
    if (frames[i].pitch < -3.5 * DEG && frames[i - 1].pitch >= -3.5 * DEG) nods++;
  }
  assert.ok(nods >= 2 && nods <= 6, `12 秒点了 ${nods} 下`);
  const after = run(posture, 3, {});
  const rest = after[after.length - 1];
  for (const key of ['yaw', 'pitch', 'roll', 'lean']) assert.ok(Math.abs(rest[key]) < 0.2 * DEG, key);
});

test('想事情：回得快时不摆姿势，想得久才歪头抬眼', () => {
  const quick = Presence.createPosture({random: sequence()});
  const short = run(quick, 0.3, {thinking: true});
  assert.ok(short.every(f => Math.abs(f.roll) < 0.01 && Math.abs(f.pitch) < 0.01));
  const slow = Presence.createPosture({random: sequence()});
  const frames = run(slow, 2, {thinking: true});
  const last = frames[frames.length - 1];
  assert.ok(Math.abs(last.roll) > 3.5 * DEG);
  assert.ok(last.pitch > 2 * DEG, '抬眼往上想');
});

test('你在打字：只是微微凑近，不歪头不点头；陪学专注时什么都不做', () => {
  const posture = Presence.createPosture({random: sequence()});
  const frames = run(posture, 5, {attentive: true});
  const last = frames[frames.length - 1];
  assert.ok(last.lean > 0.8 * DEG && last.lean < 2 * DEG);
  assert.ok(frames.every(f => Math.abs(f.roll) < 1e-6 && Math.abs(f.pitch) < 1e-6));
  const quiet = run(Presence.createPosture({random: sequence()}), 5, {listening: true, quiet: true});
  assert.ok(quiet.every(f => Math.abs(f.roll) < 1e-6 && Math.abs(f.lean) < 1e-6));
});

test('被摸头：低头、眯眼、脸红，一秒半后回来；被戳脸：往另一边躲一下', () => {
  const posture = Presence.createPosture({random: sequence()});
  posture.touch('pat');
  assert.equal(posture.touching, 'pat');
  const pat = run(posture, 2, {});
  const mid = pat[Math.round(0.6 * 60)];
  assert.ok(mid.pitch < -4 * DEG, `低头 ${mid.pitch / DEG}`);
  assert.ok(mid.squint > 0.8 && mid.flush > 0.8);
  const end = pat[pat.length - 1];
  assert.equal(posture.touching, null);
  assert.ok(Math.abs(end.pitch) < 0.01 && end.squint === 0 && end.flush === 0);

  for (const side of [-1, 1]) {
    const p = Presence.createPosture({random: sequence()});
    p.touch('poke', side);
    const poke = run(p, 1.2, {});
    const dodge = poke[Math.round(0.2 * 60)];
    assert.ok(Math.sign(dodge.roll) === -side && Math.abs(dodge.roll) > 5 * DEG, `戳${side}边`);
    assert.ok(Math.sign(dodge.yaw) === -side);
    assert.ok(dodge.flush > 0 && dodge.flush < 1);
    assert.ok(Math.abs(poke[poke.length - 1].roll) < 0.01);
  }
  // 不认识的动作不算
  const other = Presence.createPosture();
  other.touch('hug');
  assert.equal(other.touching, null);
});

test('待机小动作按时段挑，不连着做同一个，没有的动作不挑', () => {
  assert.equal(Presence.periodOf(7), 'morning');
  assert.equal(Presence.periodOf(14), 'day');
  assert.equal(Presence.periodOf(20), 'evening');
  assert.equal(Presence.periodOf(1), 'night');
  const random = sequence(0.11);
  const pick = (hour, last) => Presence.pickIdleVariant(hour, last, random);
  const night = new Set(), morning = new Set();
  for (let i = 0; i < 200; i++) { night.add(pick(2, null)); morning.add(pick(7, null)); }
  assert.ok(night.has('g:yawn'));
  assert.ok(!night.has('happy idle.vrma'), '深夜不会突然很开心');
  assert.ok(morning.has('g:yawn') && morning.has('happy idle.vrma'));
  for (let i = 0; i < 100; i++) assert.notEqual(pick(14, 'g:think'), 'g:think');
  const onlyFiles = Presence.pickIdleVariant(14, null, random, name => !name.startsWith('g:'));
  assert.ok(!onlyFiles.startsWith('g:'));
  assert.equal(Presence.pickIdleVariant(2, null, random, () => false), null);
  // 代码现算的动作已经删掉：池子里只剩真人动作和动作文件
  const gesture = /^g:(yawn|think)$/;
  for (const pool of Object.values(Presence.IDLE_POOLS)) {
    for (const [name] of pool) assert.ok(gesture.test(name) || name.endsWith('.vrma'), name);
  }
  // 心情低落时不挑开心的待机，换成低落的那个
  const low = new Set(), high = new Set();
  for (let i = 0; i < 200; i++) {
    low.add(Presence.pickIdleVariant(14, null, random, undefined, -0.6));
    high.add(Presence.pickIdleVariant(14, null, random, undefined, 0.6));
  }
  assert.ok(!low.has('happy idle.vrma') && low.has('sad idle.vrma'));
  assert.ok(high.has('happy idle.vrma') && !high.has('sad idle.vrma'));
  // 间隔不再是固定的十秒
  const gaps = new Set(Array.from({length: 20}, () => Math.round(Presence.idleGapSeconds(random))));
  assert.ok(gaps.size > 5);
  for (const gap of gaps) assert.ok(gap >= 9 && gap <= 23);
});

test('点在哪里算摸头、哪里算戳脸', () => {
  // 正对屏幕的脸：头顶 y=100，两眼 y=180，下巴 y=240，中线 x=500
  const face = {top: {x: 500, y: 100}, eye: {x: 500, y: 180}, chin: {x: 500, y: 240}};
  const at = (x, y) => Presence.classifyTouch({x, y}, face);
  assert.equal(at(500, 105).kind, 'pat');
  assert.equal(at(540, 140).kind, 'pat');
  assert.equal(at(470, 205).kind, 'poke');
  assert.equal(at(470, 205).side, -1);
  assert.equal(at(530, 215).side, 1);
  assert.equal(at(500, 300).kind, null, '脖子以下不算');
  assert.equal(at(700, 150).kind, null, '离头太远不算');
  assert.equal(at(500, 40).kind, null, '头顶上方太远不算');
  // 歪着的头也按头的方向算：往右歪 30 度
  const tilted = {top: {x: 570, y: 112}, eye: {x: 530, y: 181}, chin: {x: 500, y: 233}};
  assert.equal(Presence.classifyTouch({x: 565, y: 120}, tilted).kind, 'pat');
  assert.equal(Presence.classifyTouch({x: 505, y: 215}, tilted).kind, 'poke');
  // 背对镜头、还没加载好
  assert.equal(Presence.classifyTouch({x: 500, y: 105}, null).kind, null);
});

test('在头顶来回蹭几下算摸头，随便划过去不算，认出一次后歇一会儿', () => {
  const rub = Presence.createRubDetector();
  let t = 0;
  const swipe = (xs, inZone = true) => xs.some(x => rub.move(x, inZone, 140, (t += 0.03)));
  assert.equal(swipe([400, 420, 440, 460, 480, 500, 520]), false, '一次划过去');
  rub.reset();
  assert.equal(swipe([480, 520, 560, 520, 480, 520, 560, 520], false), false, '不在头顶');
  rub.reset();
  assert.equal(swipe([480, 520, 560, 520, 480, 520, 560, 520]), true);
  assert.equal(swipe([480, 520, 560, 520, 480, 520, 560, 520]), false, '刚认出过，歇一会儿');
  t += 3;
  assert.equal(swipe([480, 520, 560, 520, 480, 520, 560, 520]), true);
});

test('页面接上了：待机小动作走 Presence，碰她时先有表情再告诉 Flutter，换背景时灯光跟着换', () => {
  const html = fs.readFileSync(path.join(__dirname, '../assets/web/vrm_viewer.html'), 'utf8');
  assert.match(html, /<script src="js\/presence\.js"><\/script>/);
  assert.match(html, /<script src="js\/scene-light\.js"><\/script>/);

  // 待机小动作
  const played = [];
  const idle = vm.createContext({
    window: {Presence}, ANIMATIONS: {idle: 'idle.vrma'}, ACTION_MAP: {yawn: {}, think: {}},
    _roomActive: false, _studyQuiet: false, highFive: null, _isInConversation: false, _studio: null, _currentAnimName: 'idle.vrma',
    _listening: false, _attentive: false, _thinkingUntil: 0, _lastVariant: null, _idleCycleTimer: null, _mood: 0,
    console: {log() {}}, setTimeout: () => 1, clearTimeout() {}, Math, Date,
    playAnimation: async name => { played.push(name); return true; }, playIdleAnimation() {}, _seated: name => name,
  });
  vm.runInContext(html.slice(html.indexOf('function clearIdleCycleTimer('), html.indexOf('// 动作名 -> 动画文件')), idle);
  vm.runInContext('insertIdleVariant()', idle);
  assert.equal(played.length, 1);
  idle._studio = {};
  vm.runInContext('insertIdleVariant()', idle);
  assert.equal(played.length, 1, '拍照时不插小动作');
  idle._studio = null;
  idle._listening = true;
  vm.runInContext('insertIdleVariant()', idle);
  assert.equal(played.length, 1, '你在说话时不插小动作');

  // 摸头、戳脸
  const sent = [], moods = [], touched = [];
  const touch = vm.createContext({
    window: {}, performance: {now: () => 1000}, _studyQuiet: false, _isGreetingDone: true, highFive: null,
    currentVrm: {}, posture: {touch: (kind, side) => touched.push([kind, side])},
    setEmotion: mood => moods.push(mood), sendToFlutter: message => sent.push(message),
  });
  vm.runInContext(html.slice(html.indexOf('let _touchTimes = [];'), html.indexOf('window.touchHer = touchHer;')), touch);
  assert.equal(vm.runInContext("touchHer('pat', 1)", touch), true);
  vm.runInContext("touchHer('poke', -1)", touch);
  assert.deepEqual(moods, ['shy', 'surprised']);
  assert.deepEqual(touched, [['pat', 1], ['poke', -1]]);
  assert.deepEqual(sent, ['touch:pat:1', 'touch:poke:2']);
  touch._studyQuiet = true;
  assert.equal(vm.runInContext("touchHer('pat', 1)", touch), false, '陪学专注时不打扰');

  // 换背景
  const themes = [];
  const bg = vm.createContext({
    _roomActive: false, _backgroundTheme: null,
    window: {companionBackground: {setTheme: id => id}},
    sceneLight: {setTheme: id => themes.push(id)},
  });
  vm.runInContext(html.slice(html.indexOf('window.setBackground = id =>'), html.indexOf('// Error logging')), bg);
  vm.runInContext("window.setBackground('sunset_dusk')", bg);
  assert.deepEqual(themes, ['sunset_dusk']);
});
