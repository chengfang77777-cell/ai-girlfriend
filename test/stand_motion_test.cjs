const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const read = file => fs.readFileSync(path.join(__dirname, '..', file), 'utf8');

/** 一个只有骨架和一圈裙摆的小人：T 姿势，面朝 +Z */
async function setup() {
  const THREE = await import('../assets/web/js/three.module.js');
  // Node 的 MessageChannel 不关就不让进程退出，这里换成立即回调的替身
  class Channel { constructor() { this.port1 = {}; this.port2 = {postMessage: () => setImmediate(() => this.port1.onmessage())}; } }
  const context = vm.createContext({window: {}, console, performance, setTimeout, MessageChannel: Channel, Math, Map, Set, WeakMap});
  for (const file of ['gesture-library', 'stand-motion']) vm.runInContext(read(`assets/web/js/${file}.js`), context);
  const {GestureLibrary, StandMotion} = context.window, scene = new THREE.Group(), nodes = {};
  const add = (name, parent, x, y, z) => { const b = nodes[name] = new THREE.Bone(); b.name = name; b.position.set(x, y, z); (nodes[parent] || scene).add(b); };
  add('hips', null, 0, .9, 0); add('spine', 'hips', 0, .08, 0); add('chest', 'spine', 0, .12, 0); add('upperChest', 'chest', 0, .1, 0); add('neck', 'upperChest', 0, .14, 0); add('head', 'neck', 0, .08, 0);
  for (const [p, s] of [['left', 1], ['right', -1]]) {
    add(p + 'UpperLeg', 'hips', .08 * s, -.04, 0); add(p + 'LowerLeg', p + 'UpperLeg', 0, -.38, .005); add(p + 'Foot', p + 'LowerLeg', 0, -.38, -.01); add(p + 'Toes', p + 'Foot', 0, -.07, .1);
    add(p + 'Shoulder', 'upperChest', .03 * s, .1, 0); add(p + 'UpperArm', p + 'Shoulder', .08 * s, 0, 0); add(p + 'LowerArm', p + 'UpperArm', .22 * s, 0, 0); add(p + 'Hand', p + 'LowerArm', .21 * s, 0, 0);
    ['Index', 'Middle', 'Ring', 'Little'].forEach((f, i) => { add(p + f + 'Proximal', p + 'Hand', .07 * s, 0, .03 - .02 * i); add(p + f + 'Intermediate', p + f + 'Proximal', .03 * s, 0, 0); add(p + f + 'Distal', p + f + 'Intermediate', .02 * s, 0, 0); });
    add(p + 'ThumbMetacarpal', p + 'Hand', .02 * s, 0, .02); add(p + 'ThumbProximal', p + 'ThumbMetacarpal', .02 * s, 0, .02); add(p + 'ThumbDistal', p + 'ThumbProximal', .02 * s, 0, .01);
  }
  scene.updateMatrixWorld(true);
  const points = [], skin = [], bones = Object.values(nodes), at = n => bones.indexOf(nodes[n]);
  const ring = (y, r, bone) => { for (let i = 0; i < 36; i++) { const a = i * Math.PI / 18; points.push(r * Math.cos(a), y, r * Math.sin(a)); skin.push(at(bone), 0, 0, 0); } };
  for (let y = .6; y < 1; y += .015) ring(y, .13 + (1 - y) * .15, 'hips');
  for (let y = 1; y < 1.3; y += .015) ring(y, .11, 'chest');
  for (let y = 1.4; y < 1.6; y += .015) ring(y, .09, 'head');
  for (const [p, s] of [['left', 1], ['right', -1]]) for (let x = .52; x < .7; x += .01) for (const dy of [-.01, .01]) { points.push(x * s, nodes[p + 'Hand'].getWorldPosition(new THREE.Vector3()).y + dy, 0); skin.push(at(p + 'Hand'), 0, 0, 0); }
  const geometry = new THREE.BufferGeometry(), n = points.length / 3;
  geometry.setAttribute('position', new THREE.Float32BufferAttribute(points, 3)); geometry.setAttribute('skinIndex', new THREE.Uint16BufferAttribute(skin, 4));
  geometry.setAttribute('skinWeight', new THREE.Float32BufferAttribute(Float32Array.from({length: n * 4}, (_, i) => i % 4 ? 0 : 1), 4)); geometry.computeVertexNormals();
  const mesh = new THREE.SkinnedMesh(geometry, new THREE.MeshBasicMaterial()); mesh.name = 'Body'; scene.add(mesh); mesh.bind(new THREE.Skeleton(bones));
  const rest = bones.map(b => b.position.clone());
  const vrm = {scene, humanoid: {humanBones: Object.fromEntries(Object.keys(nodes).map(k => [k, {node: nodes[k]}])), normalizedHumanBonesRoot: scene,
    getNormalizedBoneNode: k => nodes[k] || null, getRawBoneNode: k => nodes[k] || null, update() {}, resetNormalizedPose() { bones.forEach((b, i) => { b.quaternion.identity(); b.position.copy(rest[i]); }); }}};
  const lib = GestureLibrary.create(THREE), stand = StandMotion.create(THREE, lib.kit);
  const play = clip => {
    const tracks = clip.tracks.map(t => { const [bone, key] = t.name.split('.'); return [nodes[bone], key, t.createInterpolant()]; });
    return (t, ...names) => { for (const [b, key, i] of tracks) b[key].fromArray(i.evaluate(t)); scene.updateMatrixWorld(true); return names.map(k => nodes[k].getWorldPosition(new THREE.Vector3())); };
  };
  return {THREE, StandMotion, lib, stand, vrm, play};
}

test('每个站立动作：脚钉在地上（欢呼时原地起跳）、两脚并拢、膝盖不弯着，首尾接得上', async () => {
  const {StandMotion, stand, vrm, play} = await setup();
  for (const name of StandMotion.names) for (const style of ['', '知性御姐']) {
    const clip = await stand.buildClip(vrm, name, {style}), pose = play(clip);
    const [l0, r0] = pose(0, 'leftFoot', 'rightFoot');
    assert.ok(Math.abs(l0.x - r0.x) < .13, `${name} 两脚离得近 ${l0.x - r0.x}`);
    for (let t = 0; t <= clip.duration; t += .1) {
      const [l, r, hip, knee] = pose(t, 'leftFoot', 'rightFoot', 'leftUpperLeg', 'leftLowerLeg');
      assert.ok(Math.hypot(l.x - l0.x, l.z - l0.z) < .002 && Math.hypot(r.x - r0.x, r.z - r0.z) < .002, `${name} ${t.toFixed(1)} 秒脚滑了`);
      const [hip2, knee2, foot2] = pose(t, 'rightUpperLeg', 'rightLowerLeg', 'rightFoot'), len = (a, b, c) => a.distanceTo(c) / (a.distanceTo(b) + b.distanceTo(c));
      assert.ok(name === 'cheer' || Math.max(len(hip, knee, l), len(hip2, knee2, foot2)) > .985, `${name} ${t.toFixed(1)} 秒两条腿都弯着`);
    }
    for (const track of clip.tracks) {
      const size = track.getValueSize(), first = track.values.slice(0, size), last = track.values.slice(-size);
      const same = Math.min(Math.hypot(...first.map((v, i) => v - last[i])), size === 4 ? Math.hypot(...first.map((v, i) => v + last[i])) : Infinity);
      assert.ok(same < 1e-4, `${name} ${track.name} 首尾差 ${same}`);
    }
  }
});

test('道谢：双手叠在身前，欠身再直起来；手不进身体', async () => {
  const {stand, vrm, play} = await setup(), clip = await stand.buildClip(vrm, 'thanks'), pose = play(clip);
  const [h0] = pose(0, 'head'), [l, r, head, hips] = pose(1.65, 'leftHand', 'rightHand', 'head', 'hips');
  assert.ok(l.distanceTo(r) < .18 && l.x > r.x, '两只手叠在一起，没有交叉过头');
  assert.ok(Math.min(l.z, r.z) - hips.z > .12 && r.z > l.z, '都在身体前面，右手搭在外面');
  assert.ok(head.z - hips.z > h0.z + .08 && head.y < h0.y - .02, '欠身');
  assert.ok(pose(clip.duration, 'head')[0].distanceTo(h0) < 1e-3, '回到原来的站姿');
});

test('手放到该放的地方：打哈欠捂着嘴，想事情抵着下巴、另一只手托着手肘，叉腰、挥手、欢呼各就各位', async () => {
  const {THREE, lib, stand, vrm, play} = await setup(), kit = lib.kit, info = kit.analyze(vrm);
  for (const style of ['', '活泼青梅', '傲娇同桌']) {
    const at = async (name, t, ...bones) => play(await stand.buildClip(vrm, name, {style}))(t, ...bones);
    const off = anchor => kit.armTarget(vrm, info, 'R', {at: anchor, off: [0, 0, 0]}).point;
    const grip = part => kit.nativePos(vrm, vrm.humanoid.getNormalizedBoneNode('rightHand')).add(info.hands.R[part].clone().applyQuaternion(kit.nativeQuat(vrm, vrm.humanoid.getNormalizedBoneNode('rightHand'))));
    await at('yawn', 2); assert.ok(grip('indexMid').distanceTo(off('mouth')) < .05, `${style} 打哈欠捂嘴 ${grip('indexMid').distanceTo(off('mouth'))}`);
    await at('laugh', 1.6); assert.ok(grip('indexMid').distanceTo(off('mouth')) < .05, `${style} 掩嘴笑`);
    const [left, elbow] = await at('think', 2, 'leftHand', 'rightLowerArm'); assert.ok(grip('indexMid').distanceTo(off('chin')) < .05, `${style} 抵着下巴`); assert.ok(left.distanceTo(elbow) < .14, `${style} 托着手肘 ${left.distanceTo(elbow)}`);
    const [hand, head] = await at('greeting', 1.226, 'rightHand', 'head'); assert.ok(hand.x < head.x - .12 && hand.y > head.y - .16, `${style} 挥手`);
    const [l, r, top] = await at('cheer', 1.6, 'leftHand', 'rightHand', 'head'); assert.ok(l.y > top.y && r.y > top.y, `${style} 欢呼举过头`);
    const [a, b, hips] = await at('angry', 1.4, 'leftHand', 'rightHand', 'hips'); assert.ok(a.x - hips.x > .1 && hips.x - b.x > .1 && Math.abs(a.y - hips.y) < .14, `${style} 叉腰`);
  }
});

test('过渡时手不会突然跳一下', async () => {
  const {StandMotion, stand, vrm, play} = await setup();
  for (const name of StandMotion.names) for (const style of ['温柔学姐', '活泼青梅', '傲娇同桌']) {
    const clip = await stand.buildClip(vrm, name, {style}), pose = play(clip); let last = pose(0, 'leftHand', 'rightHand', 'head').map(p => p.clone());
    for (let t = 1 / 30; t <= clip.duration; t += 1 / 30) { const now = pose(t, 'leftHand', 'rightHand', 'head'); now.forEach((p, i) => assert.ok(p.distanceTo(last[i]) * 30 < 5, `${style} ${name} ${t.toFixed(2)} 秒 ${(p.distanceTo(last[i]) * 30).toFixed(1)} 米/秒`)); last = now; }
  }
});

test('脸跟着动作走：打哈欠张嘴闭眼，开始和结束时都是平常的脸', async () => {
  const {StandMotion, stand, vrm} = await setup(), yawn = StandMotion.face('yawn', 2);
  assert.ok(yawn.open > .7 && yawn.closed > .9); assert.equal(StandMotion.face('idle', 1), null); assert.equal(StandMotion.face('没有这个', 1), null);
  for (const name of StandMotion.names) {
    const {duration} = await stand.buildClip(vrm, name);
    for (const t of [0, duration]) for (const [key, v] of Object.entries(StandMotion.face(name, t) || {})) assert.ok(Math.abs(v) < .02, `${name} ${t} ${key} ${v}`);
    for (let t = 0; t < duration; t += .05) for (const v of Object.values(StandMotion.face(name, t) || {})) assert.ok(v > -1e-6 && v <= 1.001, `${name} ${t} ${v}`);
  }
});

test('坐着道谢：手一直留在原处', async () => {
  const {stand, vrm, play} = await setup(), base = await stand.buildClip(vrm, 'rest'), clip = stand.buildSeatedThanks(vrm, base), pose = play(clip);
  const hands = pose(0, 'leftHand', 'rightHand'), [h0] = pose(0, 'head');
  for (let t = 0; t <= clip.duration; t += .1) pose(t, 'leftHand', 'rightHand').forEach((p, i) => assert.ok(p.distanceTo(hands[i]) < .003, `${t.toFixed(1)} 秒手动了`));
  assert.ok(pose(1.1, 'head')[0].z > h0.z + .03);
});

test('动捕手势站着做时也用她的站姿；源片段里不变的骨骼不会越改越偏', async () => {
  const {THREE, lib, stand, vrm, play} = await setup(), base = await stand.buildClip(vrm, 'idle');
  const q = (x, y, z) => new THREE.Quaternion().setFromEuler(new THREE.Euler(x, y, z)), times = [0, 1, 2, 3], hold = v => times.flatMap(() => v);
  const src = new THREE.AnimationClip('src', 3, [
    new THREE.VectorKeyframeTrack('hips.position', times, hold([.05, .8, .02])), new THREE.QuaternionKeyframeTrack('hips.quaternion', times, hold(q(0, .2, 0).toArray())),
    new THREE.QuaternionKeyframeTrack('leftUpperLeg.quaternion', times, hold(q(-.4, 0, .3).toArray())), new THREE.QuaternionKeyframeTrack('spine.quaternion', times, hold(q(0, -.1, 0).toArray())),
    new THREE.QuaternionKeyframeTrack('head.quaternion', times, times.flatMap(t => q(.2 * Math.sin(3 * t), 0, 0).toArray()))]);
  const clip = await lib.buildMocapClip(vrm, 'bow', src, base, {planter: stand.planter}), pose = play(clip);
  const start = pose(0, 'leftFoot', 'rightFoot', 'hips');
  for (let t = 0; t <= clip.duration; t += .1) pose(t, 'leftFoot', 'rightFoot', 'hips').forEach((p, i) => assert.ok(p.distanceTo(start[i]) < .004, `${t.toFixed(1)} 秒 ${['左脚', '右脚', '胯'][i]}偏了 ${p.distanceTo(start[i])}`));
});

test('后台生成动作时她换了姿势：生成完留下的是新姿势，不是开始那一刻的', async () => {
  const {THREE, lib, stand, vrm} = await setup(), base = await stand.buildClip(vrm, 'idle'), toes = vrm.humanoid.getNormalizedBoneNode('leftToes');
  const src = new THREE.AnimationClip('src', 2, [new THREE.QuaternionKeyframeTrack('head.quaternion', [0, 2], [0, 0, 0, 1, .1, 0, 0, .995])]);
  for (const build of [() => stand.buildClip(vrm, 'idle', {yieldEvery: 1}), () => lib.buildMocapClip(vrm, 'bow', src, base, {yieldEvery: 1, planter: stand.planter})]) {
    vrm.humanoid.resetNormalizedPose();
    const done = build(); await new Promise(r => setTimeout(r, 0));
    toes.rotation.set(.3, 0, 0);
    assert.ok(await done); assert.ok(Math.abs(toes.rotation.x - .3) < 1e-6, `脚尖 ${toes.rotation.x}`);
  }
});

test('页面接上了：站着换成算出来的动作，坐着换成坐姿版；每个人的站法都对得上名字', async () => {
  const html = read('assets/web/vrm_viewer.html'), {StandMotion} = await setup();
  const block = html.slice(html.indexOf('const SEATED_ACTIONS = {'), html.indexOf('function _canDoHere('));
  const map = room => { const c = vm.createContext({_roomActive: room, standMotion: {}, window: {StandMotion}, roomScene: {has: () => true}}); vm.runInContext(block, c); return name => vm.runInContext(`_seated(${JSON.stringify(name)})`, c); };
  const standing = map(false), seated = map(true);
  assert.equal(standing('g:thankful'), 's:thankful'); assert.equal(seated('g:thankful'), 's:thanks');
  // 页面能触发的每个动作，站着时都有按她身材算的版本
  for (const [, name] of html.matchAll(/'g:(\w+)'/g)) assert.equal(standing('g:' + name), 's:' + name);
  assert.equal(seated('happy idle.vrma'), 'sit_happy.vrma');
  for (const name of [...block.matchAll(/'s:(\w+)'/g)].map(m => m[1])) assert.ok(StandMotion.has(name), name);
  assert.match(html, /<script src="js\/stand-motion\.js"><\/script>/);
  for (const file of ['pubspec.yaml', 'lib/presentation/widgets/avatar_display.dart']) assert.match(read(file), /stand-motion\.js/);
  const rooms = read('lib/core/rooms.dart'); for (const name of StandMotion.styles) assert.ok(rooms.includes(`'${name}'`), name);
});
