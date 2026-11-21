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
  });
  vm.runInContext(
    html.slice(html.indexOf('async function loadModel('), html.indexOf('function _applyPose(')), context);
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
function renderHarness() {
  let renders = 0;
  const context = vm.createContext({
    performance: {now: () => 0},
    requestAnimationFrame() {},
    clock: {getDelta: () => 0.016},
    controls: {update() {}},
    window: {},
    currentVrm: null,
    renderer: {render() { renders++; }},
    scene: {}, camera: {},
    updateSceneLight() {},
  });
  const start = html.indexOf('const MIN_FRAME_MS');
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
  return {context, run, stats: () => context.window.renderStats()};
}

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
