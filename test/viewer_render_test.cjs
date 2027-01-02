const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const html = fs.readFileSync(path.join(__dirname, '../assets/web/vrm_viewer.html'), 'utf8');

/** 页面里“加载模型”那一段，放进一个可以摆布的环境里跑。 */
function loadingHarness() {
  const added = [], removed = [], disposed = [], messages = [];
  const pending = new Map();
  const context = vm.createContext({
    _roomActive: false, _roomSettled: () => Promise.resolve(),
    console: {warn() {}, log() {}, error() {}},
    _bodyRequest: 0, _fades: [], _clipCache: {}, highFive: {cancel() {}},
    currentVrm: null, _animationMixer: null, _currentAction: null,
    _isGreetingDone: true, _idleCount: 0, gestureLib: null,
    ANIMATIONS: {greeting: 'greeting.vrma'},
    setEmotion() {}, schedulePrebuild() {}, playIdleAnimation() {},
    sendToFlutter: message => messages.push(message),
    window: {},
    scene: {add: o => added.push(o.name), remove: o => removed.push(o.name)},
    VRMUtils: {deepDispose: o => disposed.push(o.name)},
    THREE: {
      LoopOnce: 1,
      AnimationMixer: class {
        stopAllAction() {}
        clipAction() {
          return {reset() {}, setLoop() {}, play() {}, setEffectiveTimeScale() {}, setEffectiveWeight() {}};
        }
        update() {}
        addEventListener() {}
        removeEventListener() {}
      },
    },
    // 每个模型的“下载”由测试决定什么时候完成
    fetch: url => new Promise(resolve => pending.set(url, () => resolve({ok: true, arrayBuffer: async () => url}))),
    loader: {
      parseAsync: async name => ({
        userData: {vrm: {scene: {name, rotation: {}}, update() {}}},
      }),
    },
    loadClip: async () => ({name: 'greeting'}),
    _tuneModel() {}, _hangTail() {}, _placeChair() {}, _roomActive: false,
    textureSqueezer: {squeezeMaterials: async () => {}}, _materialsOf: () => [],
  });
  vm.runInContext(
    html.slice(html.indexOf('async function loadModel('), html.indexOf('function _applyPose(')), context);
  context._warmUp = async () => {};
  const settle = async () => { for (let i = 0; i < 20; i++) await new Promise(r => setImmediate(r)); };
  return {context, added, removed, disposed, messages, finish: url => pending.get(url)(), settle};
}

test('连着换两个角色：先开始、后加载完的那个不进场景，场景里只有一个模型', async () => {
  const h = loadingHarness();
  const first = h.context.loadModel('/a.vrm');
  const second = h.context.loadModel('/b.vrm');
  // 后点的先加载完，先点的后加载完（原来两个都会加进场景）
  h.finish('/b.vrm');
  await h.settle();
  h.finish('/a.vrm');
  await Promise.all([first, second]);
  await h.settle();
  assert.deepEqual(h.added, ['/b.vrm']);
  assert.deepEqual(h.disposed, ['/a.vrm'], '作废的那个模型从显存里放掉');
  assert.deepEqual(h.messages, ['vrm_loaded']);
  assert.equal(vm.runInContext('currentVrm.scene.name', h.context), '/b.vrm');
});

test('换角色时旧模型从场景里拿掉，并释放显存', async () => {
  const h = loadingHarness();
  const first = h.context.loadModel('/a.vrm');
  h.finish('/a.vrm');
  await first;
  await h.settle();
  const second = h.context.loadModel('/b.vrm');
  assert.deepEqual(h.removed, ['/a.vrm']);
  assert.deepEqual(h.disposed, ['/a.vrm']);
  h.finish('/b.vrm');
  await second;
  await h.settle();
  assert.deepEqual(h.added, ['/a.vrm', '/b.vrm']);
  assert.deepEqual(h.messages, ['vrm_loaded', 'vrm_loaded']);
});

test('被顶掉的那次加载失败了不报错；当前这次失败才报', async () => {
  const h = loadingHarness();
  h.context.fetch = async url => {
    if (url === '/bad.vrm') throw new Error('boom');
    return {ok: true, arrayBuffer: async () => url};
  };
  const stale = h.context.loadModel('/bad.vrm');
  const current = h.context.loadModel('/ok.vrm');
  await Promise.all([stale, current]);
  await h.settle();
  assert.deepEqual(h.messages, ['vrm_loaded']);
  await h.context.loadModel('/bad.vrm');
  assert.deepEqual(h.messages, ['vrm_loaded', 'vrm_error:boom']);
});

/** 页面主循环里“画不画这一帧”的那一段。 */
function renderHarness(extra = {}) {
  let renders = 0;
  const listeners = {};
  const context = vm.createContext({
    setTimeout: () => 0, clearTimeout() {}, console, roomScene: null, _roomLoading: null, _roomWant: null, sendToFlutter() {},
    _roomActive: false, _roomSettled: () => Promise.resolve(),
    performance: {now: () => 0},
    requestAnimationFrame() {},
    clock: {getDelta: () => 0.016},
    controls: {update() {}},
    window: {addEventListener(type, fn) { (listeners[type] ||= []).push(fn); }},
    ANIMATIONS: {idle: 'idle.vrma'}, _currentAnimName: 'wave.vrma', _fades: [], _listening: false, _thinkingUntil: 0, _frozen: null,
    currentVrm: null,
    renderer: {render() { renders++; }, getContext: () => ({finish() {}})},
    scene: {}, camera: {},
    updateSceneLight() {}, _keepCameraInRoom() {}, _tellRoom() {}, _serveHighFive() {}, _holdStudioPose() {}, ...extra,
  });
  const start = html.indexOf('// BEGIN REST');
  const end = html.indexOf('\nanimate();', start);
  assert.ok(start > 0 && end > start);
  vm.runInContext(html.slice(start, end), context);
  /** 按 hz 的刷新率叫页面 seconds 秒，返回这段时间画了多少帧。 */
  const run = (hz, seconds, from = 0) => {
    const before = renders;
    const step = 1000 / hz;
    for (let t = from; t < from + seconds * 1000 - 1e-6; t += step) context.animate(t);
    return renders - before;
  };
  return {context, run, listeners, stats: () => context.window.renderStats()};
}

test('她安静待着、什么都没动时也是每秒 60 张', () => {
  for (const hz of [60, 120, 144, 200, 239]) {
    const h = renderHarness();
    h.context._currentAnimName = 'idle.vrma';
    h.run(hz, 5);
    assert.ok(h.run(hz, 2, 5000) / 2 >= 47, `${hz} Hz`);
  }
});

test('打游戏时压到低帧率；诊断时可以不封顶', () => {
  const h = renderHarness();
  h.context._currentAnimName = 'idle.vrma';
  h.context.window.setRenderCap(25);
  h.run(200, 2);
  assert.ok(h.run(200, 2, 2000) / 2 <= 26);
  h.context.window.setRenderCap(0);
  assert.equal(h.run(200, 1, 4000), 200);
});

test('窗口被整个盖住：一张都不画，露出来马上接着画，不放掉贴图', () => {
  const h = renderHarness();
  h.run(200, 1);
  h.context.window.setRenderCovered(true);
  assert.equal(h.run(200, 3, 1000), 0);
  assert.equal(h.stats().rested, false);
  h.context.window.setRenderCovered(false);
  assert.ok(h.run(200, 1, 4000) >= 49);
});

test('不管屏幕多少赫兹，一秒只画 50~60 帧', () => {
  for (const [hz, min, max] of [[60, 59, 61], [120, 59, 61], [144, 47, 49], [200, 49, 51], [239, 59, 61]]) {
    const h = renderHarness();
    const drawn = h.run(hz, 2) / 2;
    assert.ok(drawn >= min && drawn <= max, `${hz} Hz 下每秒画了 ${drawn} 帧`);
    assert.equal(h.stats().raf, Math.round(hz * 2), '页面照常每次刷新被叫一次');
  }
});

test('两帧之间的间隔均匀，不是忽长忽短', () => {
  const h = renderHarness();
  const stamps = [];
  h.context.renderer.render = () => stamps.push(h.context.__now);
  for (let t = 0; t < 2000; t += 5) { h.context.__now = t; h.context.animate(t); }
  const gaps = new Set(stamps.slice(1).map((t, i) => t - stamps[i]));
  assert.deepEqual([...gaps], [20]);
});

test('看不见她的时候不画画面，只每秒走十来次进度；回来马上接着画', () => {
  const h = renderHarness();
  h.run(200, 1);
  h.context.window.setRenderActive(false);
  const hiddenDrawn = h.run(200, 3, 1000);
  assert.equal(hiddenDrawn, 0);
  const steps = h.stats().hiddenSteps;
  assert.ok(steps >= 28 && steps <= 31, `3 秒里走了 ${steps} 次进度`);
  h.context.window.setRenderActive(true);
  assert.ok(h.run(200, 1, 4000) >= 49);
});

/** 假的定时器和房间：能看见什么时候放掉、什么时候装回来。 */
function restHarness() {
  const timers = new Map(), log = [];
  let id = 0, ready;
  const tick = async ms => { for (const [k, t] of [...timers]) if (t.ms <= ms) { timers.delete(k); t.fn(); } await new Promise(r => setImmediate(r)); };
  const thing = name => ({isTexture: true, dispose: () => log.push('放 ' + name)});
  const shared = thing('贴图');
  const vrm = {update() {}, expressionManager: null, scene: {traverse(fn) {
    fn({}); fn({geometry: {dispose: () => log.push('放 网格')}, material: [{map: shared}, {uniforms: {map: {value: shared}, none: {value: null}}}]});
  }}};
  const room = {asleep: false, sleep() { this.asleep = true; log.push('房间睡'); },
    wake() { return new Promise((ok, no) => { ready = {ok: () => { this.asleep = false; log.push('房间醒'); ok(true); }, no}; }); }};
  const h = renderHarness({
    setTimeout: (fn, ms) => { timers.set(++id, {fn, ms}); return id; }, clearTimeout: k => timers.delete(k),
    currentVrm: vrm, roomScene: room, console: {warn() {}, error() {}}, sendToFlutter: m => log.push(m),
  });
  return {...h, log, tick, room, wakeDone: () => ready, show: on => h.context.window.setRenderActive(on)};
}

test('藏久了才放掉房间和她的贴图；回来时先装好再画', async () => {
  const h = restHarness();
  h.show(false); h.show(true); await h.tick(1e9);
  assert.deepEqual(h.log, [], '马上又回来：什么都不放');
  h.show(false); h.show(false); await h.tick(20000);
  assert.deepEqual(h.log, ['房间睡', '放 网格', '放 贴图'], '共用的贴图只放一次');
  assert.equal(h.stats().rested, true);
  const back = h.show(true);
  assert.equal(h.stats().active, false, '贴图没装好之前不画，画面停在最后一帧');
  h.wakeDone().ok(); await back;
  assert.equal(h.stats().active, true);
  assert.equal(h.stats().rested, false);
});

test('正在换人换房间时先不放；装的工夫又藏起来，过一会儿再放一次', async () => {
  const h = restHarness();
  h.context._roomLoading = Promise.resolve();
  h.show(false); await h.tick(20000);
  assert.equal(h.stats().rested, false);
  h.context._roomLoading = null; await h.tick(3000);
  assert.equal(h.stats().rested, true);
  const back = h.show(true); h.show(false);
  h.wakeDone().ok(); await back;
  assert.equal(h.stats().active, false);
  await h.tick(20000);
  assert.equal(h.stats().rested, true);
});

test('房间贴图装不回来：把房间重开一遍，照样接着画', async () => {
  const h = restHarness(), asked = [];
  h.context._roomWant = {id: 'suwan', mode: 'day'};
  h.context.window.setRoom = async (id, mode) => { asked.push([id, mode]); };
  h.show(false); await h.tick(20000);
  const back = h.show(true);
  h.wakeDone().no(new Error('没了')); await back;
  assert.deepEqual(JSON.parse(JSON.stringify(asked)), [[null, null], ['suwan', 'day']]);
  assert.equal(h.stats().active, true);
});

test('诊断用的帧率上限：0 是不封顶', () => {
  const h = renderHarness();
  h.context.window.setRenderCap(0);
  assert.equal(h.run(200, 1), 200);
  h.context.window.setRenderCap(60);
  assert.ok(Math.abs(h.run(240, 1, 1000) - 60) <= 1);
});

test('帧间隔比背景自己的上限大：背景每一帧都跟着画，不会隔一帧才画', () => {
  const gap = Number(html.match(/const MIN_FRAME_MS = ([\d.]+);/)[1]);
  const background = fs.readFileSync(
    path.join(__dirname, '../assets/web/js/companion-background.js'), 'utf8');
  assert.match(background, /stamp-lastPaint<1000\/60-\.5/);
  assert.ok(gap > 1000 / 60 - 0.5, `${gap} 毫秒`);
  assert.ok(gap <= 1000 / 60, '60 Hz 的屏幕上不能掉到 30 帧');
});

test('卡通材质不做电影式色调映射，灯光亮面接近贴图本色', () => {
  assert.match(html, /renderer\.toneMapping=THREE\.NoToneMapping/);
  assert.doesNotMatch(html, /ACESFilmicToneMapping/);
  const lighting = html.match(/const LIGHTING=\{ambient:([\d.]+),key:([\d.]+),rim:([\d.]+)\}/);
  assert.ok(lighting);
  const [ambient, key, rim] = lighting.slice(1).map(Number);
  // 原来是 2.5 / 2.0 / 1.5，亮面是本色的两倍多
  assert.ok(ambient <= 1.2 && key <= 3.2 && rim <= 1, `${ambient} / ${key} / ${rim}`);
});

test('坏掉的随机姿势代码拿掉了：页面里不再有引用未定义变量的入口', () => {
  for (const name of ['randomPose', '_buildPoseLibrary', '_applyRandomPoseImmediate', '_allPoses', '_poseFromQ']) {
    assert.ok(!html.includes(name), name);
  }
});

test('部件各带一套骨架的模型合成一套，没设重力的长发补上重力，其余不动', () => {
  const combined = [];
  const context = vm.createContext({VRMUtils: {combineSkeletons: o => combined.push(o)}, tuckSkin() {}, guardHair() {}, markDeskParts() {}, limitBend: (joint, degrees) => limited.push([joint, degrees])}), limited = [];
  const start = html.indexOf('function _tuneModel(');
  vm.runInContext(html.slice(start, html.indexOf('\n}', start) + 2), context);
  const model = (count, joints) => {
    const meshes = Array.from({length: count}, () => ({isSkinnedMesh: true, skeleton: {}}));
    return {scene: {traverse: f => meshes.forEach(f)}, springBoneManager: {joints}};
  };
  const joint = (name, gravityPower) => ({bone: {name, position: {y: .15}}, settings: {gravityPower}});
  const loose = joint('HairJoint-1', 0), kept = joint('HairJoint-2', .5), bust = joint('J_Sec_L_Bust1', 0);
  // 一根辫子：几节骨头串起来，够长才加重力
  const strand = (name, steps, z = 0, prefix = 'J_Sec_Hair', top = .15) => {
    const bones = Array.from({length: steps + 1}, (_, i) => ({name: `${prefix}${i + 1}_${name}`, position: {length: () => .1, y: i ? -.1 : top, z}, children: []}));
    bones[0].parent = {name: 'J_Bip_C_Head'};
    bones.forEach((b, i) => { if (i) { b.parent = bones[i - 1]; bones[i - 1].children.push(b); } });
    return bones.map(bone => ({bone, settings: {gravityPower: 0, stiffness: .5}}));
  };
  const tail = strand('10', 4), fringe = strand('01', 1), sideburn = strand('07', 1, 0, 'J_Sec_Hair', .08);
  const back = strand('02', 4, .06, 'HairJoint'), lock = strand('03', 4, -.08, 'HairJoint');
  const normal = model(3, [loose, kept, bust, ...tail, ...fringe, ...sideburn, ...back, ...lock]), heavy = model(155);
  context._tuneModel(normal); context._tuneModel(heavy);
  assert.deepEqual(combined, [heavy.scene]);
  assert.equal(loose.settings.gravityPower, 0, '短的不动');
  assert.equal(kept.settings.gravityPower, .5);
  assert.equal(bust.settings.gravityPower, 0);
  assert.ok(tail.every(j => j.settings.gravityPower === .5), '长发垂下来');
  assert.ok(fringe.every(j => j.settings.gravityPower === 0), '刘海不动');
  assert.deepEqual(limited, lock.map(j => [j, 16]), '脸前的长发不会被手顶得横过脸');
  assert.ok(sideburn.every(j => j.settings.gravityPower === .5), '垂过下巴的鬓发也往下垂');
  assert.ok(back.every(j => j.settings.gravityPower === .5), '脑后的长发垂下来');
  assert.ok(lock.every(j => j.settings.gravityPower > 0 && j.settings.gravityPower < .1), '脸前的长发不滑到眼睛前面');
});

test('坐下时裙子换成坐着的形状，离开房间还原', () => {
  class Turn { constructor(v = 0) { this.v = v; } setFromAxisAngle(axis, angle) { this.v = angle * (axis.x + axis.z); return this; } copy(q) { this.v = q.v; return this; } multiply(q) { this.v += q.v; return this; } clone() { return new Turn(this.v); } }
  class Axis { set(x, y, z) { Object.assign(this, {x, y, z}); return this; } }
  const context = vm.createContext({THREE: {Quaternion: Turn, Vector3: Axis}});
  const start = html.indexOf('function _sitSkirt(');
  vm.runInContext(html.slice(start, html.indexOf('\n}', start) + 2), context);
  let resets = 0;
  const bone = (name, parent) => ({name, parent, quaternion: new Turn(.1), userData: {}, updateMatrix() {}});
  const leg = bone('J_Bip_L_UpperLeg'), front = bone('J_Sec_L_SkirtFront1_01', bone('J_Sec_L_SkirtFront0_01', leg)), hem = bone('J_Sec_L_SkirtFront2_01', front), side = bone('J_Sec_R_SkirtSide1_01', leg), hair = bone('J_Sec_Hair1_01', leg);
  const vrm = {scene: {updateMatrixWorld() {}}, springBoneManager: {joints: new Set([front, hem, side, hair].map(b => ({bone: b, setInitState: () => resets++})))}};
  const deg = b => Math.round((b.quaternion.v - .1) * 180 / Math.PI);
  context._sitSkirt(vrm, [[30, 20], [10], [40]]);
  assert.deepEqual([front, hem, side, hair].map(deg), [-30, -20, -10, 0], '前片往腿上收，头发不管');
  context._sitSkirt(vrm, [[30, 20], [10], [40]]);
  assert.deepEqual([front, hem, side].map(deg), [-30, -20, -10], '再来一次不会越转越多');
  context._sitSkirt(vrm, null);
  assert.deepEqual([front, hem, side].map(deg), [0, 0, 0]);
  assert.equal(resets, 9);
});

test('衣服盖着的皮肤往里收，露在外面的、靠近袖口的不动', () => {
  const context = vm.createContext({});
  vm.runInContext(html.slice(html.indexOf('// BEGIN SKIN_TUCK'), html.indexOf('// END SKIN_TUCK')), context);
  const attr = (rows, size) => ({rows, getX: i => rows[i][0], getY: i => rows[i][1], getZ: i => rows[i][2], getComponent: (i, k) => rows[i][k] ?? 0, setXYZ(i, ...v) { rows[i] = v; }});
  const mesh = (name, points, faces, bone = 0) => ({isSkinnedMesh: true, material: {name}, skeleton: {bones: [{name: 'J_Bip_L_LowerArm'}, {name: 'J_Bip_C_Head'}]}, geometry: {index: {array: faces.flat()}, attributes: {
    position: attr(points), normal: attr(points.map(() => [0, 1, 0])), skinIndex: attr(points.map(() => [bone])), skinWeight: attr(points.map(() => [1]))}}});
  // 沿 x 伸出去的一条皮肤，每隔 1 厘米一个点；袖子只盖到 x = .1
  const row = () => Array.from({length: 21}, (_, i) => [i * .01, 0, 0]), faces = Array.from({length: 19}, (_, i) => [i, i + 1, i + 2]);
  const arm = mesh('N00_000_00_Body_00_SKIN', row(), faces), head = mesh('N00_000_00_Body_00_SKIN', row(), faces, 1);
  const sleeve = mesh('N00_002_01_Tops_01_CLOTH', [[-.1, .002, -.1], [.1, .002, -.1], [.1, .002, .1], [-.1, .002, .1]], [[0, 1, 2], [0, 2, 3]]);
  const model = (...m) => ({scene: {traverse: f => m.forEach(f)}});
  const moved = context.tuckSkin(model(arm, head, sleeve)), y = arm.geometry.attributes.position.rows.map(p => p[1]);
  assert.ok(moved > 0);
  assert.ok(Math.abs(y[0] + .009) < 1e-9, '袖子深处收满');
  assert.ok(y[7] < 0 && y[7] > y[4], '越靠近袖口收得越少');
  assert.ok(y.slice(11).every(v => v === 0) && y[10] === 0, '露在外面的、袖口边上的不动');
  assert.ok(head.geometry.attributes.position.rows.every(p => p[1] === 0), '脖子和头不动');
  assert.equal(context.tuckSkin(model(mesh('N00_000_00_Body_00_SKIN', row(), faces))), 0, '没有衣服就什么都不做');
});

test('桌面只托住胳膊和上身，袖子底下的皮肤跟着布走，肘窝不描边', () => {
  const attr = rows => ({count: rows.length, getComponent: (i, k) => rows[i][k] ?? 0, getZ: i => rows[i][2]});
  const context = vm.createContext({Float32Array, WeakMap, Map, THREE: {BufferAttribute: class { constructor(array, size) { Object.assign(this, {array, size}); } }}});
  const tuck = html.slice(html.indexOf('const underCloth'), html.indexOf('\n', html.indexOf('const underCloth')));
  vm.runInContext(tuck.replace('const ', 'var ') + html.slice(html.indexOf('// BEGIN DESK_PARTS'), html.indexOf('// END DESK_PARTS')), context);
  const names = ['J_Bip_L_UpperArm', 'J_Bip_L_LowerArm', 'J_Bip_L_Index1', 'J_Bip_C_Chest', 'J_Bip_L_UpperLeg'], position = {};
  const mesh = {isSkinnedMesh: true, skeleton: {bones: names.map(name => ({name}))}, geometry: {attributes: {position,
    normal: attr([[0, 0, -1], [0, 0, 1], [0, 0, 0], [0, 0, 0], [0, 0, 0]]), skinIndex: attr([[0, 1], [0, 1], [2], [3], [4]]), skinWeight: attr([[.5, .5], [.5, .5], [1], [1], [1]])},
    setAttribute(name, value) { this.attributes[name] = value; }}};
  context.underCloth.set(position, new Map([[1, 1]]));
  context.markDeskParts({scene: {traverse: f => f(mesh)}});
  const {array, size} = mesh.geometry.attributes.deskPart, row = i => [...array.slice(i * 4, i * 4 + 4)];
  assert.equal(size, 4);
  assert.deepEqual([0, 1, 2, 3, 4].map(row), [[1, 1, 0, 0], [0, 1, 0, 1], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 0]], '肘窝、肘尖、手指、胸口、大腿');
});

test('穿长外套站着时，垂着的手撑到衣摆外面；短上衣和坐着时不动', async () => {
  const THREE = await import('../assets/web/js/three.module.js');
  const build = hem => {
    const root = new THREE.Group(), nodes = {}, add = (parent, name, x, y, z) => { const b = nodes[name] = new THREE.Bone(); b.name = name; b.position.set(x, y, z); parent.add(b); return b; };
    const hips = add(root, 'hips', 0, 1, 0);
    for (const [side, s] of [['left', 1], ['right', -1]]) {
      add(hips, side + 'UpperLeg', .08 * s, -.05, 0);
      add(add(add(hips, side + 'UpperArm', .12 * s, .35, 0), side + 'Hand', .02 * s, -.5, 0), side + 'MiddleProximal', 0, -.08, 0);
    }
    const bone = new THREE.Bone(); bone.name = 'J_Bip_C_Hips';
    const geometry = new THREE.BufferGeometry(), points = [];
    for (let y = 1.1; y > hem; y -= .02) for (const [x, z] of [[.2, 0], [-.2, 0], [0, .15], [0, -.15]]) points.push(x, y, z);
    const n = points.length / 3; geometry.setAttribute('position', new THREE.Float32BufferAttribute(points, 3));
    geometry.setAttribute('skinIndex', new THREE.Float32BufferAttribute(new Float32Array(n * 4), 4)); geometry.setAttribute('skinWeight', new THREE.Float32BufferAttribute(Float32Array.from({length: n * 4}, (_, i) => i % 4 ? 0 : 1), 4));
    const mesh = new THREE.Mesh(geometry, {name: 'Tops_01_CLOTH'}); mesh.isSkinnedMesh = true; mesh.skeleton = {bones: [bone], boneInverses: [new THREE.Matrix4().makeTranslation(0, -1, 0)]}; root.add(mesh); root.updateMatrixWorld(true);
    return {scene: root, nodes, humanoid: {getNormalizedBoneNode: k => nodes[k] || null}};
  };
  const run = (vrm, room) => {
    const context = vm.createContext({THREE, currentVrm: vrm, _roomActive: room, _currentAnimName: null});
    vm.runInContext(html.slice(html.indexOf('// BEGIN COAT_ARMS'), html.indexOf('// END COAT_ARMS')), context);
    const hand = k => { vrm.scene.updateMatrixWorld(true); return Math.abs(vrm.nodes[k + 'Hand'].getWorldPosition(new THREE.Vector3()).x); }, before = hand('left');
    context._applyCoatArms(); const after = [hand('left'), hand('right')];
    context._undoCoatArms(); assert.ok(Math.abs(hand('left') - before) < 1e-9, '撤掉以后回到原来的姿势');
    return {before, after};
  };
  const long = run(build(.6), false);
  assert.ok(long.before < .2 && long.after.every(x => x > .22 && x < .32), `两只手都到衣摆外面 ${long.after}`);
  for (const still of [run(build(.9), false), run(build(.6), true)]) assert.equal(still.after[0], still.before);
});

test('长发弯腰低头时留在背后，鬓角不陷进脸里', async () => {
  const THREE = await import('../assets/web/js/three.module.js');
  class Collider extends THREE.Object3D { constructor(shape) { super(); this.shape = shape; } }
  const context = vm.createContext({THREE, VRMSpringBoneCollider: Collider, limitBend: (j, d) => limited.push([j.bone.name, d]), Float32Array}), limited = [];
  vm.runInContext(html.slice(html.indexOf('// BEGIN HAIR_GUARD'), html.indexOf('// END HAIR_GUARD')) + ';this.HairLimit = HairLimit;', context);
  const add = (parent, name, x, y, z) => { const b = new THREE.Bone(); b.name = name; b.position.set(x, y, z); parent.add(b); return b; };
  const scene = new THREE.Group(), chest = add(scene, 'chest', 0, 1.2, 0), neck = add(chest, 'neck', 0, .12, 0), head = add(neck, 'head', 0, .08, 0), joints = [];
  const strand = (name, n, x, y, z, step) => { let b = add(head, 'J_Sec_Hair1_' + name, x, y, z); for (let i = 0; i < n; i++) { const child = add(b, `J_Sec_Hair${i + 2}_${name}`, 0, -step, 0); joints.push({bone: b, child, colliderGroups: [], update() {}}); b = child; } };
  strand('long', 4, 0, .1, .1, .1); strand('side', 1, .09, .06, -.04, .08); strand('bang', 1, 0, .1, -.1, .05);
  // 后背：z = .07 的一块板，中间空着一大段没有点
  const back = new THREE.BufferGeometry(); back.setAttribute('position', new THREE.Float32BufferAttribute([0, 1.4, .07, 0, .6, .07, .05, .6, .07], 3)); back.setIndex([0, 1, 2]);
  const body = new THREE.Mesh(back, {name: 'Body_00_SKIN'}); body.isSkinnedMesh = true; body.skeleton = {update() {}}; body.getVertexPosition = (i, v) => v.fromBufferAttribute(back.attributes.position, i); scene.add(body);
  let updates = 0;
  const vrm = {scene, springBoneManager: {joints, update: () => updates++}, humanoid: {getRawBoneNode: n => ({head, neck, chest})[n] || null}};
  assert.equal(context.guardHair(vrm, b => /Hair/.test(b?.name || '')), 5, '四节长发加一片鬓角');
  assert.deepEqual(limited, [['J_Sec_Hair1_side', 4]]);
  // 弯腰 40 度后，把发梢放到胸前：要被推回背后去
  chest.rotation.x = -40 * Math.PI / 180; scene.updateMatrixWorld(true); vrm.springBoneManager.update(.016);
  assert.equal(updates, 1);
  const {colliders: [c]} = joints[1].colliderGroups.at(-1), front = new THREE.Vector3(0, -.05, -.1).applyMatrix4(chest.matrixWorld), away = new THREE.Vector3();
  const gap = c.shape.calculateCollision(c.matrixWorld, front, .02, away);
  assert.ok(gap < -.04, '在身体前面算穿过去了');
  for (let i = 0; i < 40; i++) front.addScaledVector(away, -Math.min(0, c.shape.calculateCollision(c.matrixWorld, front, .02, away)));
  assert.ok(chest.worldToLocal(front.clone()).z > .07, '几帧之内推到后背外面');
  assert.ok(c.shape.calculateCollision(c.matrixWorld, new THREE.Vector3(0, -.05, .2).applyMatrix4(chest.matrixWorld), .02, away) > 0, '本来就在背后的不管');
});

test('桌椅的碰撞体按 updateWorldMatrix 摆好，桌面也挡头发', () => {
  const updates = [];
  class Shape { constructor(o) { Object.assign(this, o); } }
  const context = vm.createContext({
    THREE: {Vector3: class { constructor(x, y, z) { Object.assign(this, {x, y, z}); } }},
    VRMSpringBoneCollider: class { constructor(shape) { this.shape = shape; } }, VRMSpringBoneColliderShapeCapsule: Shape,
    _chairRoot: {clear() {}, add() {}, updateMatrixWorld() { updates.push('没用的'); }, updateWorldMatrix: (...a) => updates.push(a)},
    _chairGroup: {name: 'chair', colliders: []}, _chairFor: null, _sitSkirt() {},
    roomScene: {id: 'a', info: {desk: .7, deskEdge: .2, chair: {seat: .46, half: .2, front: .17, back: -.21, slope: .1, top: .9}}},
    currentVrm: {scene: {userData: {}}, springBoneManager: {joints: [{bone: {name: 'J_Sec_Hair1_01'}, colliderGroups: []}, {bone: {name: 'J_Sec_L_Bust1'}, colliderGroups: []}]}},
  });
  const start = html.indexOf('function _placeChair(');
  vm.runInContext(html.slice(start, html.indexOf('\n}', start) + 2), context);
  context._placeChair(true);
  const {colliders} = context._chairGroup, [hair, bust] = context.currentVrm.springBoneManager.joints;
  assert.deepEqual(updates.map(a => [...a]), [[true, true]], 'updateMatrixWorld 不会更新碰撞体自己的位置');
  assert.ok(colliders.some(c => Math.abs(c.shape.offset.y + c.shape.radius - .7) < 1e-9 && c.shape.offset.z > .3), '桌面有碰撞体');
  assert.equal(hair.colliderGroups.length, 1); assert.equal(bust.colliderGroups.length, 0);
  context._placeChair(false);
  assert.equal(hair.colliderGroups.length, 0);
});

test('手上的碰撞体每次摆动前都更新位置，五根手指都有', () => {
  const code = fs.readFileSync(path.join(__dirname, '../assets/web/js/gesture-library.js'), 'utf8'), calls = [];
  const vec = () => ({clone: vec, multiplyScalar: vec, set: vec, x: 0, y: 0, z: 0});
  const THREE = new Proxy({MathUtils: {degToRad: v => v}}, {get: (t, k) => t[k] || class { constructor() { return vec(); } }});
  const window = {}, context = vm.createContext({window, console}); vm.runInContext(code, context);
  const names = ['head'];
  for (const p of ['left', 'right']) for (const n of ['LowerArm', 'Hand', 'ThumbMetacarpal', 'ThumbProximal', 'ThumbDistal', ...['Index', 'Middle', 'Ring', 'Little'].flatMap(f => [f + 'Proximal', f + 'Intermediate', f + 'Distal'])]) names.push(p + n);
  const bones = Object.fromEntries(names.map(name => [name, {name, position: vec(), kids: [], add(c) { this.kids.push(c); }, updateWorldMatrix: (...a) => calls.push([name, ...a])}]));
  const hair = {bone: {parent: bones.head}, colliderGroups: []}, mgr = {joints: [hair], update: d => calls.push(['摆动', d])};
  const Shape = class {}, Collider = class {};
  const count = window.GestureLibrary.create(THREE).addHandColliders({springBoneManager: mgr, humanoid: {humanBones: bones, getRawBoneNode: n => bones[n]}},
    {VRMSpringBoneCollider: Collider, VRMSpringBoneColliderShapeSphere: Shape, VRMSpringBoneColliderShapeCapsule: Shape});
  assert.equal(count, 1);
  for (const f of ['ThumbMetacarpal', 'IndexProximal', 'RingIntermediate', 'LittleProximal']) assert.ok(bones['left' + f].kids.length, f);
  mgr.update(.03);
  assert.deepEqual(calls, [['leftLowerArm', true, true], ['rightLowerArm', true, true], ['摆动', .03]]);
});

test('摆动骨骼的弯曲有上限，没超过的不管', () => {
  class Turn { constructor(v) { this.v = v; } clone() { return new Turn(this.v); } angleTo(q) { return Math.abs(this.v - q.v); } slerp(q, k) { this.v += (q.v - this.v) * k; } }
  const context = vm.createContext({}), start = html.indexOf('function limitBend(');
  vm.runInContext(html.slice(start, html.indexOf('\n}', start) + 2), context);
  let swing = 0; const bone = {quaternion: new Turn(0), parent: {matrixWorld: 1}, matrixWorld: {multiplyMatrices() {}}, updateMatrix() {}};
  const joint = {bone, update() { bone.quaternion.v = swing; }};
  context.limitBend(joint, 18);
  swing = .1; joint.update(.03); assert.equal(bone.quaternion.v, .1);
  swing = 1; joint.update(.03); assert.ok(Math.abs(bone.quaternion.v - Math.PI / 10) < 1e-9);
});

test('进场前先在遮罩后面试画一帧：盖掉、等显卡干完，才报加载好', async () => {
  const h = loadingHarness(), log = [];
  const block = html.slice(html.indexOf('async function _warmUp('), html.indexOf('// 让加载好的模型进场'));
  let ready = false, signaled = false;
  const mesh = {isMesh: true, isSkinnedMesh: true, frustumCulled: true, boundingSphere: null, computeBoundingSphere() { this.boundingSphere = 'now'; }, material: {isMToonMaterial: true}}, inScene = new Set();
  Object.assign(h.context, {
    setTimeout, performance, camera: {}, layClothOnDesk: () => log.push('cloth'),
    scene: {add: o => { inScene.add(o); h.added.push(o.name); }, remove: o => inScene.delete(o)},
    renderer: {
      info: {programs: [{isReady: () => ready}]}, compile: () => log.push('compile'),
      render: () => { if (inScene.size) mesh.boundingSphere = 'standing'; log.push(inScene.size ? `draw her ${mesh.frustumCulled}` : 'cover'); },
      getContext: () => ({fenceSync: () => ({}), flush() {}, getSyncParameter: () => signaled ? 1 : 0, SIGNALED: 1, deleteSync: () => log.push('done')}),
    },
  });
  h.context.loader.parseAsync = async name => ({userData: {vrm: {scene: {name, rotation: {}, traverse: f => f(mesh)}, update() {}}}});
  vm.runInContext(block, h.context);
  const loading = h.context.loadModel('/a.vrm');
  h.finish('/a.vrm');
  await new Promise(r => setTimeout(r, 40));
  assert.deepEqual(log, ['cloth', 'compile'], '着色器没编译完不画');
  ready = true;
  await new Promise(r => setTimeout(r, 40));
  assert.deepEqual(log.slice(2), ['draw her false', 'cover'], '最后留在画面上的是没有她的那一帧');
  assert.equal(mesh.frustumCulled, false, '脸和身体不会被当成在画面外而不画');
  assert.deepEqual(h.messages, [], '显卡还没干完，不揭开遮罩');
  signaled = true;
  await loading;
  assert.equal(mesh.boundingSphere, 'now', '试画时站着记下的位置，进场时重记');
  assert.deepEqual(h.messages, ['vrm_loaded']);
});
