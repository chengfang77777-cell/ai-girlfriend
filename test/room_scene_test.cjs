// 她的 3D 房间：时段、小动作、道具取值，以及每间房的文件齐不齐、动作和道具对不对得上。
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('fs');
const path = require('path');
const RoomScene = require('../assets/web/js/room-scene.js');
const RoomWeather = require('../assets/web/js/room-weather.js');
const RoomDecor = require('../assets/web/js/room-decor.js');
const SceneLight = require('../assets/web/js/scene-light.js');
// 只有温念做了坐姿版的，别的房间照旧用站着的那份（页面的 _seated 会看有没有）
const OPTIONAL = new Set(['sit_think', 'sit_yawn']);
const html = fs.readFileSync(path.join(__dirname, '../assets/web/vrm_viewer.html'), 'utf8');
const scenes = path.join(__dirname, '../assets/scenes');
const rooms = fs.readdirSync(scenes);

test('时段和 Flutter 那边的 RoomLight 一一对应，每个时段都有一套打在她身上的光', () => {
  const dart = fs.readFileSync(path.join(__dirname, '../lib/core/rooms.dart'), 'utf8');
  const names = [...dart.slice(dart.indexOf('enum RoomLight'), dart.indexOf('const RoomLight(')).matchAll(/^\s+(\w+)\('/gm)].map(m => m[1]);
  assert.deepEqual(names, [...RoomScene.MODES]);
  assert.deepEqual(Object.keys(SceneLight.ROOM_PRESETS), RoomScene.MODES.map(m => 'room_' + m));
  assert.equal(RoomScene.resolveMode('noon'), 'day');
  const light = SceneLight.create({theme: 'room_night'});
  assert.equal(light.id, 'room_night');
});

test('挑小动作：不连着做同一个，只挑这个时段会做的', () => {
  for (const mode of RoomScene.MODES) {
    let last = null;
    for (let i = 0; i < 200; i++) {
      const pick = RoomScene.pickHabit(mode, last);
      assert.notEqual(pick, last);
      assert.ok(pick.replace('.vrma', '') in RoomScene.HABITS[mode], `${mode} 挑到了 ${pick}`);
      last = pick;
    }
  }
  assert.equal(RoomScene.pickHabit('day', null, () => false), null);
  assert.equal(RoomScene.pickHabit('day', null, null, () => 0.999999), 'sit_stretch.vrma');
  for (let i = 0; i < 50; i++) { const gap = RoomScene.habitGap(); assert.ok(gap >= 7 && gap <= 19); }
});

test('逐帧数据取值：中间插值，越界停在两头', () => {
  assert.equal(RoomScene.sampleRow([0, 10], 0.25), 2.5);
  assert.deepEqual(RoomScene.sampleRow([[0, 0], [2, 4]], 0.5), [1, 2]);
  assert.deepEqual(RoomScene.sampleRow([[0, 0], [2, 4]], 9), [2, 4]);
  assert.equal(RoomScene.sampleRow([], 1), null);
});

test('会变的快慢不能直接乘总时长：否则开得越久，一摸猫尾巴就抽', () => {
  const src = fs.readFileSync(path.join(__dirname, '../assets/web/js/room-scene.js'), 'utf8');
  for (const m of src.matchAll(/uTime \* (\([^)]*\)|\w+)/g)) assert.ok(!/uPet|uTwitch/.test(m[1]), m[0]);
  assert.match(src, /sin\(uWag\)/);
  assert.match(src, /uWag\.value = \(shared\.uWag\.value \+ dt \* /);
});

for (const id of rooms) {
  const dir = path.join(scenes, id), read = f => JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'));

  test(`${id}：四个时段的贴图都齐，灯光色都有`, () => {
    const info = read('scene.json');
    for (const mode of RoomScene.MODES) {
      for (const group of [...(info.groups || RoomScene.GROUPS), 'sky']) {
        assert.ok(fs.existsSync(path.join(dir, `${group}_${mode}.webp`)), `缺 ${group}_${mode}.webp`);
      }
      for (const key of ['bulb', 'lampbulb', 'oven', 'sheer', 'glow', 'lampGlow', 'dust', 'shaft', 'steam', 'lit', 'shade', 'dir']) {
        assert.ok(info.looks[mode][key], `${mode} 缺 ${key}`);
      }
    }
    for (const view of ['closeup', 'half', 'full']) assert.equal(info.view[view].pos.length, 3);
    assert.equal(fs.readFileSync(path.join(dir, 'room.glb')).toString('latin1', 0, 4), 'glTF');
  });

  test(`${id}：用到的坐姿动作都在，道具从桌上开始、回到桌上结束`, () => {
    const motion = read('motion.json');
    const habits = read('scene.json').habits || RoomScene.HABITS;
    assert.deepEqual(Object.keys(habits), [...RoomScene.MODES]);
    const used = new Set(['sit_idle', 'sit_wave', ...Object.values(habits).flatMap(Object.keys),
      ...[...html.matchAll(/'(sit_\w+)\.vrma'/g)].map(m => m[1]).filter(name => !OPTIONAL.has(name) || motion.clips[name])]);
    for (const name of used) {
      assert.ok(motion.clips[name], `motion.json 里没有 ${name}`);
      const file = fs.readFileSync(path.join(dir, name + '.vrma'));
      const json = JSON.parse(file.subarray(20, 20 + file.readUInt32LE(12)).toString('utf8'));
      const bones = json.extensions.VRMC_vrm_animation.humanoid.humanBones;
      for (const bone of ['hips', 'spine', 'head', 'leftHand', 'rightHand', 'leftUpperLeg', 'rightIndexDistal']) assert.ok(bones[bone], `${name} 缺 ${bone}`);
      const times = json.accessors.filter(a => a.type === 'SCALAR').map(a => a.max[0]);
      assert.ok(Math.abs(Math.max(...times) - motion.clips[name].duration) < 0.05, `${name} 的时长对不上`);
    }
    const near = (a, b, what) => a.forEach((v, i) => assert.ok(Math.abs(v - b[i]) < 2e-3, `${what} 第 ${i} 个数差了 ${v - b[i]}`));
    for (const [name, clip] of Object.entries(motion.clips)) {
      if (clip.cup) { near(clip.cup[0].slice(0, 3), motion.cup, name + ' 开始时的杯子'); near(clip.cup.at(-1).slice(0, 3), motion.cup, name + ' 结束时的杯子'); }
      if (clip.pen) { near(clip.pen[0], motion.pen, name + ' 开始时的笔'); near(clip.pen.at(-1), motion.pen, name + ' 结束时的笔'); }
    }
    // 换成统一的道具数据以后也一样：从原位开始、回到原位，中间不瞬移，也不掉到桌子下面
    const scene = read('scene.json');
    for (const [prop, track] of Object.entries(RoomScene.propTracks(motion))) for (const [name, rows] of Object.entries(track.clips)) {
      const pose = r => { const s = Math.sign(r[3] * track.rest[3] + r[4] * track.rest[4] + r[5] * track.rest[5] + r[6] * track.rest[6]) || 1; return [...r.slice(0, 3), ...r.slice(3, 7).map(v => v * s), ...r.slice(7)]; };
      for (const [end, what] of [[rows[0], '开始'], [rows.at(-1), '结束']]) near(pose(end), track.rest, `${name} ${what}时的 ${prop}`);
      for (let i = 1; i < rows.length; i++) {
        if ((rows[i][7] ?? 1) < .02 || (rows[i - 1][7] ?? 1) < .02) continue;    // 缩成一个点藏着的时候（水流、花瓣）挪位置看不见
        const step = Math.hypot(...[0, 1, 2].map(k => rows[i][k] - rows[i - 1][k])) * motion.fps;
        assert.ok(step < 3, `${name} 第 ${i} 帧 ${prop} 一下子移动太快：${step.toFixed(1)} 米/秒`);
      }
      assert.ok(Math.min(...rows.map(r => r[1])) > scene.desk - .003, `${name} 里 ${prop} 掉到桌面下`);
      assert.equal(rows.length, Math.round(motion.clips[name].duration * motion.fps) + 1);
    }
  });
}

test('点东西、天气、节日：页面接上了，每间房都写了过节的东西摆哪、点得到的动作都有', () => {
  assert.match(html, /<script src="js\/room-weather\.js"><\/script>[\s\S]*<script src="js\/room-decor\.js"><\/script>[\s\S]*<script src="js\/room-scene\.js"><\/script>/);
  assert.match(html, /window\.setRoomOutside = \(weather, festival\)/);
  assert.match(html, /if \(thing && \(!thing\.back \|\| !where\.kind\)\) askHerTo\(thing\)/);
  for (const id of rooms) {
    const info = JSON.parse(fs.readFileSync(path.join(scenes, id, 'scene.json'), 'utf8')), motion = JSON.parse(fs.readFileSync(path.join(scenes, id, 'motion.json'), 'utf8'));
    assert.equal(info.decor.desk.length, 2, id); assert.equal(info.decor.floor.length, 3, id);
    assert.ok(motion.clips.sit_window, id);
    for (const [name, clip, lo, hi] of info.touch || []) { assert.ok(motion.clips[clip], `${id} ${name}`); assert.ok(lo.every((v, i) => v < hi[i]), `${id} ${name}`); }
  }
  assert.equal(RoomWeather.resolve('hail'), 'clear'); assert.equal(RoomWeather.resolve('toString'), 'clear');
  assert.equal(RoomDecor.resolve('halloween'), ''); assert.equal(RoomDecor.resolve('spring'), 'spring');
  for (const mode of RoomScene.MODES) assert.ok(RoomWeather.HOURS[mode], mode);
});

test('页面接上了：进房间换坐姿动作、不画 2D 背景；桌宠和拍头像时没有房间', () => {
  assert.match(html, /<script src="js\/room-scene\.js"><\/script>/);
  assert.match(html, /const SEATED = \{idle: 'sit_idle\.vrma', greeting: 'sit_wave\.vrma'\}/);
  assert.match(html, /!window\._petFrame && !_roomActive\) window\.companionBackground\?\.frame/);
  assert.match(html, /if \(_roomActive \|\| _roomGoal\) void _enterRoom\(false\)\.then\(\(\) => \{ if \(_petView\) _framePet\(\); \}\)/);
  assert.match(html, /if \(roomScene\?\.ready\) void _enterRoom\(true\)/);
  assert.match(html, /groundShadow\.visible = !_roomActive/);
  // 模型要等房间好了再进场，不然会先站着打招呼、再突然坐下
  assert.equal(html.match(/await _roomSettled\(\);/g).length, 2);
});

test('页面用到的每个脚本都登记打包、也会同步到页面目录（漏一个整页就起不来）', () => {
  const pubspec = fs.readFileSync(path.join(__dirname, '../pubspec.yaml'), 'utf8');
  const display = fs.readFileSync(path.join(__dirname, '../lib/presentation/widgets/avatar_display.dart'), 'utf8');
  const used = new Set([...html.matchAll(/["'](?:\.?\/)?js\/([\w.-]+\.js)["']/g)].map(m => m[1]));
  assert.ok(used.has('room-scene.js') && used.size > 8);
  for (const name of used) {
    assert.ok(pubspec.includes(`- assets/web/js/${name}`), `pubspec.yaml 里没有 ${name}`);
    assert.ok(display.includes(`'${name}'`), `avatar_display.dart 不会同步 ${name}`);
  }
});

test('快速进进出出：最后停在最后一次要求的样子，加载到一半改主意也一样', async () => {
  const cut = (from, to) => { const i = html.indexOf(from), j = html.indexOf(to, i); assert.ok(i > 0 && j > i, from); return html.slice(i, j); };
  const code = cut('let _roomGoal = false', '// 从一间房直接换到另一间') + 'let _roomVeil = false; const _unveilRoom = () => { _roomVeil = false; };' + cut('let _roomWant = null;', 'window.roomStatus =');
  const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
  const make = () => new Function('wait', `
    const window = {}, sent = [], sendToFlutter = m => sent.push(m), sceneLight = {setTheme() {}}, _roomTheme = () => '';

    let _roomActive = false, _roomRequest = 0, _roomLoading = null, _petView = null;
    const roomScene = {id: null, mode: null, visible: false, get ready() { return !!this.id; },
      async open(id, base, mode) { await wait(4); if (id === 'broken') throw new Error('HTTP 404'); this.id = id; this.mode = mode; return true; },
      close() { this.id = null; }, async setMode(mode) { this.mode = mode; }};
    ${code}
    async function _moveRoom(on) { const token = ++_roomRequest; await wait(3); if (token !== _roomRequest) return _roomMove; _roomActive = on; }
    return {window, sent, veil: () => _roomVeil, state: () => [_roomActive, roomScene.id, roomScene.id && roomScene.mode]};`)(wait);
  const quiet = console.error; console.error = () => {};
  try {
    for (const gap of [0, 1, 2, 4, 5, 8]) {
      const page = make();
      page.window.setRoom('suwan', 'day'); await wait(gap);
      page.window.setRoom(null); await wait(gap);
      page.window.setRoom('suwan', 'late'); await wait(gap);
      page.window.setRoom(null); await wait(gap);
      page.window.setRoom('suwan', 'night'); await wait(gap);
      page.window.setRoomMode('dusk');
      await wait(60);
      assert.deepEqual(page.state(), [true, 'suwan', 'dusk'], `间隔 ${gap} 毫秒`);
      // 换角色：从一间直接换到另一间，中间反悔再换回来也不会一直黑着
      page.window.setRoom('xiaoman', 'day'); await wait(gap);
      page.window.setRoom('xianing', 'day');
      await wait(60);
      assert.deepEqual([...page.state(), page.veil()], [true, 'xianing', 'day', false], `间隔 ${gap} 毫秒，换房间`);
      page.window.setRoom('suwan', 'day'); await wait(gap);
      page.window.setRoom(null);
      await wait(60);
      assert.deepEqual(page.state(), [false, null, null], `间隔 ${gap} 毫秒，离开`);
    }
    // 房间文件坏了：留在 2D 背景里，并且告诉外面
    const page = make();
    assert.equal(await page.window.setRoom('broken', 'day'), false);
    assert.equal(page.state()[0], false);
    assert.ok(page.sent.some(m => m.startsWith('room_error:')));
  } finally { console.error = quiet; }
});

test('桌宠和大窗口来回快切：最后是桌宠就一定没有房间，最后是大窗口就一定回到房间', async () => {
  const cut = (from, to) => { const i = html.indexOf(from), j = html.indexOf(to, i); assert.ok(i > 0 && j > i, from); return html.slice(i, j); };
  const code = cut('let _roomGoal = false', '// 从一间房直接换到另一间') + cut('window.setPetView = on', '// Send ready message');
  const wait = ms => new Promise(resolve => setTimeout(resolve, ms));
  const make = () => new Function('wait', `
    const v = {clone: () => v, copy() {}}, window = {}, document = {getElementById: () => ({style: {}})}, camera = {position: v}, controls = {target: v, update() {}};
    let _petBoxText = ''; const _framePet = () => {}, _reportPetBox = () => {}, roomScene = {ready: true};
    let _roomActive = true, _roomRequest = 0, _petView = null;
    ${code}
    _roomGoal = true;
    async function _moveRoom(on) { const token = ++_roomRequest; await wait(3); if (token !== _roomRequest) return _roomMove; _roomActive = on; }
    return {pet: window.setPetView, room: () => _roomActive};`)(wait);
  for (const gap of [0, 1, 2, 4, 8]) {
    const page = make();
    for (const on of [true, false, true]) { page.pet(on); await wait(gap); }
    await wait(30);
    assert.equal(page.room(), false, `间隔 ${gap} 毫秒，停在桌宠`);
    for (const on of [false, true, false]) { page.pet(on); await wait(gap); }
    await wait(30);
    assert.equal(page.room(), true, `间隔 ${gap} 毫秒，停在大窗口`);
  }
});

test('动作数据和房间对得上：猫、杯子、笔都在桌上，手里的东西平滑移动不瞬移', () => {
  const dir = path.join(scenes, 'suwan');
  const scene = JSON.parse(fs.readFileSync(path.join(dir, 'scene.json'), 'utf8')), motion = JSON.parse(fs.readFileSync(path.join(dir, 'motion.json'), 'utf8'));
  assert.equal(scene.cat.length, 4, '猫除了位置还有朝向');
  motion.cat.forEach((v, i) => assert.ok(Math.abs(v - scene.cat[i]) < .002, '摸的位置就是猫在的位置'));
  assert.ok(motion.builtin && motion.props.cup[1] - scene.desk > 0 && motion.props.cup[1] - scene.desk < .01 && motion.props.pen[1] - scene.desk > 0 && motion.props.pen[1] - scene.desk < .02);
  for (const [name, clip] of Object.entries(motion.clips)) for (const key of ['cup', 'pen']) {
    const rows = clip.props?.[key]; if (!rows) continue;
    for (const end of [rows[0], rows.at(-1)]) assert.ok(Math.hypot(...[0, 1, 2].map(i => end[i] - motion.props[key][i])) < .002, `${name} 结束时 ${key} 放回原处`);
    for (let i = 1; i < rows.length; i++) assert.ok(Math.hypot(...[0, 1, 2].map(a => rows[i][a] - rows[i - 1][a])) < .05, `${name} 第 ${i} 帧 ${key} 瞬移`);
  }
});

test('镜头出不了房间：每间房都写了边界，平移、拉远到墙外算“看到外面”', () => {
  const corners = (eye, target, wide = .95, high = .55) => [[-1, -1], [1, -1], [-1, 1], [1, 1]].map(([x, y]) => [eye[0] + (target[0] - eye[0]) + x * wide, target[1] + y * high, target[2]]);
  for (const room of rooms) {
    const {bounds, view} = JSON.parse(fs.readFileSync(path.join(scenes, room, 'scene.json'), 'utf8'));
    assert.equal(bounds?.length, 4, room);
    const [left, right, top, front] = bounds, {pos, target} = view.half;
    const sees = (eye, wide) => RoomScene.seesOutside(eye, corners(eye, target, wide), bounds);
    assert.equal(sees(pos), false, `${room} 平时的取景就在屋里`);
    assert.equal(sees([left - .3, pos[1], 1]), true, `${room} 左墙外面`);
    assert.equal(sees([right + .3, pos[1], 1]), true, `${room} 右墙外面`);
    assert.equal(sees([0, top + .2, 1]), true, `${room} 天花板上面`);
    assert.equal(sees([0, -.1, 1]), true, `${room} 地板下面`);
    assert.equal(sees([0, 1.2, front + 6], 4), true, `${room} 退得太远，画面两边露出墙外`);
  }
  assert.match(html, /_keepCameraInRoom\(\);/);
});

test('房间里的镜头：只跟着远近变高低，永远在桌面以上往下看，左右挪不影响高度', () => {
  const vm = require('node:vm'), part = html.slice(html.indexOf('// BEGIN ROOM_CAMERA'), html.indexOf('// END ROOM_CAMERA'));
  for (const room of rooms) {
    const info = JSON.parse(fs.readFileSync(path.join(scenes, room, 'scene.json'), 'utf8'));
    const context = vm.createContext({roomScene: {info}}); vm.runInContext(part + ';this.view = _roomView; this.home = ROOM_HOME;', context);
    let last = null;
    for (let d = .5; d < 5; d += .05) {
      const {pos, target} = context.view(d, .3), far = Math.hypot(pos[0] - target[0], pos[1] - target[1], pos[2] - target[2]);
      assert.equal(pos[0], .3); assert.equal(target[0], .3);
      assert.ok(pos[1] > target[1], `${room} 往下看`);
      assert.ok(pos[1] > info.desk + .3, `${room} 镜头比桌面高`);
      assert.ok(Math.abs(far - Math.min(context.home, Math.max(.85, d))) < 1e-6, '离她多远就是多远，缩放不会漂');
      if (last !== null) assert.ok(Math.abs(pos[1] - last) < .01, '高度平滑'); last = pos[1];
    }
  }
  assert.match(html, /enableRotate: false/);
  assert.match(html, /mouseButtons\.LEFT = THREE\.MOUSE\.PAN/);
});

test('同一个动作没做完又叫她做一遍：做完照样回到待机，不会停在最后的姿势上', async () => {
  const listeners = [], actions = new Map();
  const context = require('node:vm').createContext({
    currentVrm: {scene: {}}, _bodyRequest: 0, _pendingBodyAnimationLoads: 0, _animationMixer: null, _currentAction: null, _currentAnimName: null,
    _isAnimationPlaying: false, _earlyReturn: null, CROSSFADE: .3, RETURN_IDLE_FADE: .3, GESTURE_RETURN_FADE: .3, ANIMATIONS: {idle: 'sit_idle.vrma'},
    console: {log() {}, error() {}}, _startFade() {}, loadClip: async name => ({name, duration: 5}),
    THREE: {LoopRepeat: 1, LoopOnce: 2, AnimationMixer: class {
      clipAction(clip) {
        if (!actions.has(clip.name)) actions.set(clip.name, {resets: 0, getClip: () => clip, setLoop() {}, reset() { this.resets++; }, setEffectiveWeight() {}, getEffectiveWeight: () => 1, play() {}});
        return actions.get(clip.name);
      }
      addEventListener(_, f) { listeners.push(f); }
      removeEventListener(_, f) { listeners.splice(listeners.indexOf(f), 1); }
    }},
  });
  require('node:vm').runInContext(html.slice(html.indexOf('async function playAnimation('), html.indexOf('function stopAnimation()')), context);
  const done = [], finish = () => [...listeners].forEach(f => f({action: actions.get('sit_pet.vrma')}));
  await context.playAnimation('sit_pet.vrma', false, () => done.push('第一次'));
  await context.playAnimation('sit_pet.vrma', false, () => done.push('第二次'));
  assert.equal(actions.get('sit_pet.vrma').resets, 1, '没做完就接着做，不从头跳');
  finish(); finish();
  assert.deepEqual(done, ['第二次']);
  // 刚做完、还没回到待机又叫一次：重新做
  await context.playAnimation('sit_pet.vrma', false, () => done.push('第三次'));
  assert.equal(actions.get('sit_pet.vrma').resets, 2);
  finish();
  assert.deepEqual(done, ['第二次', '第三次']);
});

test('换角色时清掉上一个人的动作：不会以为自己还在摸别人的猫', () => {
  const page = fs.readFileSync(path.join(__dirname, '../assets/web/vrm_viewer.html'), 'utf8');
  const install = page.slice(page.indexOf('async function _installModel'));
  assert.match(install.slice(0, 200), /_currentAnimName = null/);
  assert.match(install, /_currentAction = null; _currentAnimName = null;\s+_isGreetingDone = false;/);
});

test('吃东西、喝东西、打哈欠嘴会动；她说话时嘴归口型管', () => {
  const dir = path.join(__dirname, '../assets/scenes/wennian');
  const {clips} = JSON.parse(fs.readFileSync(path.join(dir, 'motion.json'), 'utf8'));
  assert.ok(Math.max(...clips.sit_cookie.open) > .8 && Math.max(...clips.sit_yawn.open) > .8 && Math.max(...clips.sit_sip.purse) > .3);
  assert.ok(Math.max(...clips.sit_yawn.close) > .9, '打哈欠要闭眼');
  for (const name of ['sit_cookie', 'sit_yawn', 'sit_sip']) for (const key of ['open', 'purse']) for (const at of [0, -1]) assert.ok((clips[name][key]?.at(at) || 0) < .02, name + ' 头尾嘴要闭上');
  // 咬一口少一块；拿起来之前保持上次的样子（-1）
  assert.deepEqual([...new Set(clips.sit_cookie.bite)], [-1, 0, 1, 2]);
  assert.match(html, /const before = _roomMouth\[name\];\s+let now = talking \? 0/);
  assert.match(html, /roomScene\.has\(seated\)/);
});

test('托腮时手肘撑在桌上：中途你说话，她顺着放手的动作收回来，不直接淡走', () => {
  const {clips} = JSON.parse(fs.readFileSync(path.join(__dirname, '../assets/scenes/wennian/motion.json'), 'utf8'));
  for (const name of ['sit_chin', 'sit_doze', 'sit_think']) { const [from, to] = clips[name].lean; assert.ok(from > 1 && to > from && to < clips[name].duration - 1.5); }
  assert.match(html, /else if \(!_takeElbowsOff\(\)\) void playIdleAnimation\(\);/);
});

test('书页弯着翻：纸不伸长、不穿过桌面，翻满一半再接着翻下一页', () => {
  const w = .108;
  // 用真动作里记下来的样子查：翻了几成、弯多少、斜多少
  const rows = JSON.parse(fs.readFileSync(path.join(__dirname, '../assets/scenes/xianing/motion.json'), 'utf8')).clips.sit_read.props.page;
  const shape = a => [RoomScene.pageTurned(a[5], a[6]), a[7] - 1, a[9] - 1];
  for (const [p, bend, skew] of rows.map(shape)) for (const v of [-.5, 0, .5]) {
    let length = 0, last = RoomScene.pageCurve(p, 0, w, bend, skew, v);
    for (let i = 1; i <= 40; i++) { const at = RoomScene.pageCurve(p, i / 40, w, bend, skew, v); length += Math.hypot(at[0] - last[0], at[1] - last[1]); last = at; assert.ok(at[1] > -.004, `翻到 ${p.toFixed(2)} 时纸低于书面 ${at[1]}`); }
    assert.ok(Math.abs(length - w) < .012, `翻到 ${p.toFixed(2)} 时纸长 ${length}`);
  }
  assert.ok(RoomScene.pageCurve(0, 1, w)[0] < -.1 && RoomScene.pageCurve(1, 1, w)[0] > .1);
  const turned = a => RoomScene.pageTurned(-Math.sin(a / 2), Math.cos(a / 2));
  assert.ok(Math.abs(turned(Math.PI * .3) - .3) < 1e-6 && Math.abs(turned(Math.PI * 1.3) - .3) < 1e-6);
});

test('夏柠翻书一气呵成：纸翻起来以后中途不停，两次翻法不一样', () => {
  const m = JSON.parse(fs.readFileSync(path.join(__dirname, '../assets/scenes/xianing/motion.json'), 'utf8')), rows = m.clips.sit_read.props.page;
  const p = rows.map(a => RoomScene.pageTurned(a[5], a[6])), turns = [];
  for (let i = 1; i < p.length; i++) { if (p[i] > .1 && p[i - 1] <= .1) turns.push([]); if (p[i] > .1 && p[i] < .9) turns.at(-1).push(p[i] - p[i - 1]); }
  assert.equal(turns.length, 2);
  for (const t of turns) assert.ok(Math.min(...t) * m.fps > .4, `翻到一半几乎停住：${(Math.min(...t) * m.fps).toFixed(2)}`);
  assert.notEqual(turns[0].length, turns[1].length);
});

test('温念不举双手欢呼：聊天和拍照都换成合手开心，别人照旧', () => {
  const html = fs.readFileSync(path.join(__dirname, '../assets/web/vrm_viewer.html'), 'utf8');
  const code = html.match(/const QUIET_ACTIONS[\s\S]*?const _inCharacter.*\n/)[0];
  const pick = (who, name) => new Function('window', `${code} return _inCharacter(${JSON.stringify(name)});`)({_characterName: who});
  assert.equal(pick('治愈邻家', 'cheer'), 'happy'); assert.equal(pick('治愈邻家', 'nod'), 'nod'); assert.equal(pick('活泼青梅', 'cheer'), 'cheer');
  assert.equal(html.match(/ACTION_MAP\[_inCharacter\(/g).length, 2);
});
