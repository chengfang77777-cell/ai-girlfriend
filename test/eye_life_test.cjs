const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const EyeLife = require('../assets/web/js/eye-life.js');

const DEG = Math.PI / 180;

/** 固定种子的随机数，测试每次跑结果一样。 */
function seeded(seed = 12345) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 4294967296;
  };
}

/** 以 60 帧跑 seconds 秒，把每帧的输出交给 visit。 */
function run(eyes, seconds, state, visit) {
  const dt = 1 / 60;
  for (let t = 0; t < seconds; t += dt) visit(eyes.update(dt, state), t);
}

/** 记下每次眨眼开始的时刻。 */
function blinkStarts(eyes, seconds, state = {}) {
  const starts = [];
  let previous = 0;
  run(eyes, seconds, state, (out, t) => {
    if (out.blink > 0.05 && previous <= 0.05) starts.push(t);
    previous = out.blink;
  });
  return starts;
}

test('眨眼间隔不固定，偶尔连眨两下，不再是 4 秒一轮的节拍器', () => {
  const starts = blinkStarts(EyeLife.create({random: seeded()}), 180);
  const gaps = starts.slice(1).map((t, i) => t - starts[i]);
  // 3 分钟里眨 30~110 次（人平时每分钟十几二十次）
  assert.ok(starts.length >= 30 && starts.length <= 110, `眨了 ${starts.length} 次`);
  const distinct = new Set(gaps.map(g => g.toFixed(1)));
  assert.ok(distinct.size >= 12, `只有 ${distinct.size} 种间隔`);
  assert.ok(gaps.some(g => g < 0.5), '有连眨');
  assert.ok(gaps.every(g => g < 7.5), '不会很久不眨');
  const long = gaps.filter(g => g >= 1);
  assert.ok(Math.max(...long) - Math.min(...long) > 2, '长间隔之间差得开');
});

test('每次眨眼都闭到底再睁开，一下不超过 0.25 秒', () => {
  const eyes = EyeLife.create({random: seeded(7)});
  let peak = 0, closedFor = 0, longest = 0;
  const peaks = [];
  run(eyes, 60, {}, out => {
    assert.ok(out.blink >= 0 && out.blink <= 1);
    if (out.blink > 0) {
      closedFor += 1 / 60;
      peak = Math.max(peak, out.blink);
    } else if (closedFor > 0) {
      longest = Math.max(longest, closedFor);
      peaks.push(peak);
      closedFor = 0;
      peak = 0;
    }
  });
  assert.ok(peaks.length > 5);
  assert.ok(peaks.every(p => p > 0.9), `最浅的一次只闭到 ${Math.min(...peaks)}`);
  assert.ok(longest <= 0.25, `最长的一次 ${longest}`);
});

test('平时看着镜头，只有很小的游移和偶尔的一瞥', () => {
  const eyes = EyeLife.create({random: seeded(3)});
  let onCamera = 0, frames = 0, widest = 0;
  run(eyes, 120, {}, out => {
    frames++;
    const off = Math.hypot(out.x, out.y);
    widest = Math.max(widest, off);
    if (off < 3 * DEG) onCamera++;
  });
  assert.ok(onCamera / frames > 0.8, `看镜头的时间占 ${(onCamera / frames).toFixed(2)}`);
  assert.ok(widest > 6 * DEG, '会看向别处');
  assert.ok(widest < 20 * DEG, '不会看得太偏');
});

test('想怎么回你的时候往斜上方看，想好了看回来', () => {
  const eyes = EyeLife.create({random: seeded(9)});
  let out;
  run(eyes, 0.5, {thinking: true}, o => out = o);
  assert.ok(out.y > 4 * DEG, `抬了 ${out.y / DEG} 度`);
  assert.ok(Math.abs(out.x) > 7 * DEG, `偏了 ${out.x / DEG} 度`);
  // 头也慢慢跟过去一点，但不超过上限
  run(eyes, 2, {thinking: true}, o => out = o);
  assert.ok(Math.abs(out.headYaw) > 2 * DEG);
  assert.ok(Math.abs(out.headYaw) <= 7 * DEG + 1e-9);
  assert.ok(Math.abs(out.headPitch) <= 4 * DEG + 1e-9);
  run(eyes, 0.5, {speaking: true}, o => out = o);
  assert.ok(Math.hypot(out.x, out.y) < 3 * DEG, '开口时看着你');
});

test('鼠标在她旁边动时看过去，停下一会儿后看回镜头', () => {
  const eyes = EyeLife.create({random: seeded(5)});
  eyes.pointerAt(1, -0.5);
  let out;
  run(eyes, 0.4, {}, o => out = o);
  assert.ok(out.x > 12 * DEG, `往右看了 ${out.x / DEG} 度`);
  assert.ok(out.y < -3 * DEG, `往下看了 ${out.y / DEG} 度`);
  run(eyes, 3.2, {}, o => out = o);
  assert.ok(Math.hypot(out.x, out.y) < 4 * DEG || Math.abs(out.x) < 16 * DEG);
  // 关掉跟随后鼠标不再影响视线
  eyes.setFollowPointer(false);
  eyes.pointerAt(-1, 1);
  run(eyes, 0.3, {quiet: true}, o => out = o);
  assert.ok(out.x > -5 * DEG);
});

test('陪学专注时不东张西望', () => {
  const eyes = EyeLife.create({random: seeded(11)});
  let widest = 0;
  run(eyes, 120, {quiet: true}, out => {
    widest = Math.max(widest, Math.hypot(out.x, out.y));
  });
  assert.ok(widest < 3 * DEG, `最偏 ${widest / DEG} 度`);
});

test('帧率不同，节奏一样：200 帧和 30 帧下眨眼次数接近', () => {
  const count = fps => {
    const eyes = EyeLife.create({random: seeded(21)});
    let starts = 0, previous = 0;
    for (let t = 0; t < 120; t += 1 / fps) {
      const out = eyes.update(1 / fps, {});
      if (out.blink > 0.05 && previous <= 0.05) starts++;
      previous = out.blink;
    }
    return starts;
  };
  const fast = count(200), slow = count(30);
  assert.ok(Math.abs(fast - slow) <= Math.max(fast, slow) * 0.35, `${fast} 对 ${slow}`);
});

test('页面里接上了眼神模块，不再用固定 4 秒一轮的眨眼公式', () => {
  const html = fs.readFileSync(path.join(__dirname, '../assets/web/vrm_viewer.html'), 'utf8');
  assert.match(html, /<script src="js\/eye-life\.js"><\/script>/);
  assert.match(html, /window\.EyeLife\.create\(/);
  assert.doesNotMatch(html, /blinkCycle/);
  const dart = fs.readFileSync(
    path.join(__dirname, '../lib/presentation/widgets/avatar_display.dart'), 'utf8');
  assert.match(dart, /'eye-life\.js'/, '应用要把这个脚本复制给页面');
});
