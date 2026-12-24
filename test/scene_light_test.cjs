const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const SceneLight = require('../assets/web/js/scene-light.js');
const Background = require('../assets/web/js/companion-background.js');

const html = fs.readFileSync(path.join(__dirname, '../assets/web/vrm_viewer.html'), 'utf8');

test('每张背景都有一套光，和背景模块、设置里的背景一一对应', () => {
  assert.deepEqual(Object.keys(SceneLight.PRESETS).sort(), Object.keys(Background.PRESETS).sort());
  const dart = fs.readFileSync(path.join(__dirname, '../lib/core/backgrounds.dart'), 'utf8');
  const ids = [...dart.matchAll(/id: '([a-z_]+)'/g)].map(m => m[1]).sort();
  assert.deepEqual(Object.keys(SceneLight.PRESETS).sort(), ids);
});

test('“渐变光晕”下就是原来校准过的那套白光；别的背景只往冷暖带一点，不会过曝', () => {
  const lighting = html.match(/const LIGHTING=\{ambient:([\d.]+),key:([\d.]+),rim:([\d.]+)\}/).slice(1).map(Number);
  const plain = SceneLight.PRESETS[SceneLight.DEFAULT_ID];
  assert.deepEqual([plain.ambient[1], plain.key[1], plain.rim[1]], lighting);
  for (const [id, preset] of Object.entries(SceneLight.PRESETS)) {
    // 亮面接近贴图本色：环境光 + 主光不超过原来的总量
    assert.ok(preset.ambient[1] + preset.key[1] <= lighting[0] + lighting[1] + 0.05, id);
    assert.ok(preset.rim[1] <= 1.2 && preset.edge[1] <= 0.5, id);
  }
});

test('夜景偏冷、黄昏和房间偏暖，黄昏身后的光最强', () => {
  const warmth = hex => ((hex >> 16) & 255) - (hex & 255);
  const night = SceneLight.PRESETS.dreamy_starry, dusk = SceneLight.PRESETS.sunset_dusk;
  assert.ok(warmth(night.ambient[0]) < 0, '星空环境光偏蓝');
  assert.ok(warmth(dusk.rim[0]) > 100, '黄昏背光是暖色');
  assert.ok(warmth(SceneLight.PRESETS.cozy_room.key[0]) > 30, '房间里是灯的暖黄');
  const rims = Object.values(SceneLight.PRESETS).map(p => p.rim[1]);
  assert.equal(dusk.rim[1], Math.max(...rims));
});

test('换背景时 1.2 秒过渡过去，过渡完就不再变；不认识的背景用白光', () => {
  const light = SceneLight.create({theme: 'ice_world'});
  assert.equal(light.id, 'ice_world');
  const start = light.update(0);
  assert.equal(light.settling, false);
  light.setTheme('sunset_dusk');
  assert.equal(light.settling, true);
  const half = light.update(0.6);
  const target = SceneLight.create({theme: 'sunset_dusk'}).update(0);
  for (const key of ['ambient', 'key', 'rim']) {
    const lo = Math.min(start[key].intensity, target[key].intensity);
    const hi = Math.max(start[key].intensity, target[key].intensity);
    assert.ok(half[key].intensity >= lo - 1e-9 && half[key].intensity <= hi + 1e-9, key);
  }
  const done = light.update(0.7);
  assert.equal(light.settling, false);
  assert.deepEqual(done, target);
  assert.deepEqual(light.update(1), target);
  // 页面刚打开时直接用，不过渡
  light.setTheme('cozy_room', true);
  assert.equal(light.settling, false);
  assert.deepEqual(light.update(0), SceneLight.create({theme: 'cozy_room'}).update(0));
  assert.equal(SceneLight.create({theme: 'nope'}).id, SceneLight.DEFAULT_ID);
});

test('页面把光套到灯上、给卡通材质加轮廓光，脚下有阴影、脸上能脸红', () => {
  assert.match(html, /const sceneLight = window\.SceneLight\.create\(/);
  assert.match(html, /updateSceneLight\(dt\);/);
  assert.match(html, /parametricRimColorFactor\.copy\(entry\.own\);\s+rim\.r \+= _edgeColor\.r \* edge/);
  assert.match(html, /const groundShadow = /);
  assert.match(html, /updateBlush\(Math\.max\(emotionDriver\.blush, pose\.flush\)\)/);
  // 模型换掉时不再拿着旧模型的材质
  assert.match(html, /function _onModelRemoved\(\) \{\s*_edgeMaterials = \[\];/);
});

test('房间里四个时段的皮肤都接近白光下的颜色：黄昏不发橘，深夜不发蓝也不发黑', () => {
  const linear = c => Math.pow(c, 2.2), rooms = Object.keys(SceneLight.ROOM_PRESETS);
  assert.ok(rooms.length >= 4);
  const lit = (v, k) => ['r', 'g', 'b'].map((c, i) => k[i] * (.32 * linear(v.ambient[c]) * v.ambient.intensity + .27 * linear(v.key[c]) * v.key.intensity + .20 * linear(v.rim[c]) * v.rim.intensity));
  for (const id of rooms) {
    const v = SceneLight.create({theme: id}).update(0);
    const raw = lit(v, [1, 1, 1]), kept = lit(v, SceneLight.balance(v, .84, .74));
    const cast = c => Math.max(...c) / Math.min(...c);
    assert.ok(cast(kept) < 1.25, `${id} 偏色 ${cast(kept).toFixed(2)}（没处理时 ${cast(raw).toFixed(2)}）`);
    assert.ok(Math.min(...kept) > .6 && Math.max(...kept) < 1.3, `${id} 明暗 ${kept.map(x => x.toFixed(2))}`);
  }
});
