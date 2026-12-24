// 过节时她房间里的布置：圣诞树和花环、春节的灯笼和福字、中秋的月饼、你生日的蛋糕和气球……
// 东西全是在这里用代码捏的（没有模型文件），挂在窗边的按窗户大小自己摆，桌上和地上的位置写在各房间 scene.json 的 decor 里。
(function(root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.RoomDecor = api;
})(typeof window !== 'undefined' ? window : globalThis, function() {
  'use strict';

  // 每个节日摆什么。名字和 Flutter 的 RoomFestival 一致
  const SETS = Object.freeze({
    christmas: {floor: 'tree', desk: 'smallTree', window: ['wreath', 'fairyLights', 'baubles']},
    newyear: {floor: 'tree', desk: 'smallTree', window: ['fairyLights', 'baubles'], fireworks: true},
    spring: {desk: 'mandarins', window: ['lanterns', 'fu'], fireworks: true},
    lantern: {desk: 'tangyuan', window: ['lanterns', 'fairyLights'], moon: true},
    love: {desk: 'roses', window: ['hearts', 'fairyLights']},
    dragonboat: {desk: 'zongzi', window: []},
    midautumn: {desk: 'mooncakes', window: ['moonLanterns'], moon: true},
    birthday: {floor: 'balloons', desk: 'cake', window: ['bunting', 'fairyLights']},
  });
  const resolve = name => Object.hasOwn(SETS, name) ? name : '';

  function create(THREE, {time, points, keep, shaded}) {
    const V = (x, y, z) => new THREE.Vector3(x, y, z), rnd = i => { const s = Math.sin(i * 127.1 + 5.3) * 43758.5453; return s - Math.floor(s); };

    // ---- 捏东西的工具：往一个网格里加带颜色的面。gloss 0 布和纸，.3～.8 瓷器和亮球，1 自己发光 ----
    class Clay {
      constructor() { this.p = []; this.n = []; this.c = []; this.u = []; this.m = new THREE.Matrix4(); }
      at(x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0, s = 1) { this.m.compose(V(x, y, z), new THREE.Quaternion().setFromEuler(new THREE.Euler(rx, ry, rz)), typeof s === 'number' ? V(s, s, s) : V(...s)); return this; }
      tri(a, b, c, na, nb, nc, col, gloss = 0, colB, colC) {
        const normal = Clay.nm.getNormalMatrix(this.m);
        for (const [v, n, k] of [[a, na, col], [b, nb, colB || col], [c, nc, colC || col]]) { const q = v.clone().applyMatrix4(this.m), w = n.clone().applyMatrix3(normal).normalize(); this.p.push(q.x, q.y, q.z); this.n.push(w.x, w.y, w.z); this.c.push(k.r, k.g, k.b, 1); this.u.push(gloss, 0); }
      }
      quad(a, b, c, d, n, col, gloss, far) { this.tri(a, b, c, n[0], n[1], n[2], col, gloss, col, far || col); this.tri(a, c, d, n[0], n[2], n[3] || n[2], col, gloss, far || col, far || col); }
      flat(a, b, c, col, gloss) { const n = b.clone().sub(a).cross(c.clone().sub(a)).normalize(); this.tri(a, b, c, n, n, n, col, gloss); }
      /** 绕竖轴转一圈。pts [[半径, 高]…]；wave(角度, 第几段) 让半径起伏（月饼的花边、灯笼的棱） */
      lathe(pts, col, gloss = 0, seg = 24, wave = null, smooth = true) {
        const k = pts.length, slope = pts.slice(1).map((b, i) => { const dx = b[0] - pts[i][0], dy = b[1] - pts[i][1], l = Math.hypot(dx, dy) || 1; return [dy / l, -dx / l]; });
        const normalAt = (i, j) => { if (!smooth) return slope[j]; const a = slope[Math.max(0, i - 1)], b = slope[Math.min(k - 2, i)]; return a[0] * b[0] + a[1] * b[1] > .55 ? [a[0] + b[0], a[1] + b[1]] : slope[j]; };
        // 起伏的地方，凹进去的棱暗一点
        const waves = wave ? Array.from({length: seg}, (_, s) => wave((s + .5) / seg * Math.PI * 2, 1)) : [1], low = Math.min(...waves), high = Math.max(...waves);
        for (let s = 0; s < seg; s++) for (let j = 0; j < k - 1; j++) {
          const point = (i, t) => { const w = t / seg * Math.PI * 2, r = pts[i][0] * (wave ? wave(w, i) : 1); return V(Math.sin(w) * r, pts[i][1], Math.cos(w) * r); };
          const norm = (i, t) => { const w = t / seg * Math.PI * 2, [r, y] = normalAt(i, j); return V(Math.sin(w) * r, y, Math.cos(w) * r); };
          const a = point(j, s), b = point(j, s + 1), c = point(j + 1, s + 1), d = point(j + 1, s), shade = !wave || high - low < 1e-4 ? col : col.clone().multiplyScalar(.72 + .28 * (waves[s] - low) / (high - low)).multiplyScalar(gloss > .9 ? .72 + .28 * Math.sin(Math.PI * (j + .5) / (k - 1)) : 1);
          if (pts[j][0] > 1e-6) this.tri(a, b, c, norm(j, s), norm(j, s + 1), norm(j + 1, s + 1), shade, gloss);
          if (pts[j + 1][0] > 1e-6) this.tri(a, c, d, norm(j, s), norm(j + 1, s + 1), norm(j + 1, s), shade, gloss);
        }
        return this;
      }
      ball(r, col, gloss = .5, seg = 14, tall = 1) { const n = Math.max(6, seg >> 1); return this.lathe(Array.from({length: n + 1}, (_, i) => [Math.sin(Math.PI * i / n) * r, -Math.cos(Math.PI * i / n) * r * tall]), col, gloss, seg); }
      box(w, h, d, col, gloss = 0) {
        const X = w / 2, Z = d / 2;
        for (const [o, a, b] of [[V(0, h, 0), V(X, 0, 0), V(0, 0, -Z)], [V(0, 0, 0), V(X, 0, 0), V(0, 0, Z)], [V(0, h / 2, Z), V(X, 0, 0), V(0, h / 2, 0)], [V(0, h / 2, -Z), V(-X, 0, 0), V(0, h / 2, 0)], [V(X, h / 2, 0), V(0, 0, -Z), V(0, h / 2, 0)], [V(-X, h / 2, 0), V(0, 0, Z), V(0, h / 2, 0)]]) {
          const n = a.clone().cross(b).normalize(), at = (s, t) => o.clone().addScaledVector(a, s).addScaledVector(b, t); this.quad(at(-1, -1), at(1, -1), at(1, 1), at(-1, 1), [n, n, n, n], col, gloss);
        }
        return this;
      }
      tube(line, r, col, gloss = 0, seg = 6) {
        const ring = line.map((p, i) => { const d = (line[i + 1] || p).clone().sub(line[i - 1] || p).normalize(), a = Math.abs(d.y) > .9 ? V(1, 0, 0) : V(0, 1, 0), u = a.cross(d).normalize(), v = d.clone().cross(u), rr = typeof r === 'function' ? r(i / (line.length - 1)) : r; return Array.from({length: seg + 1}, (_, s) => { const w = s / seg * Math.PI * 2, n = u.clone().multiplyScalar(Math.cos(w)).addScaledVector(v, Math.sin(w)); return [p.clone().addScaledVector(n, rr), n]; }); });
        for (let i = 0; i < ring.length - 1; i++) for (let s = 0; s < seg; s++) { const [a, na] = ring[i][s], [b, nb] = ring[i][s + 1], [c, nc] = ring[i + 1][s + 1], [d, nd] = ring[i + 1][s]; this.quad(a, b, c, d, [na, nb, nc, nd], col, gloss); }
        return this;
      }
      /** 一根松针、一片叶子：根上一种颜色、尖上一种颜色 */
      blade(root, dir, len, wide, side, base, tip, normal) { const e = root.clone().addScaledVector(dir, len), w = side.clone().multiplyScalar(wide / 2), mid = root.clone().addScaledVector(dir, len * .45); this.tri(root, mid.clone().add(w), mid.clone().sub(w), normal, normal, normal, base); this.tri(mid.clone().add(w), e, mid.clone().sub(w), normal, normal, normal, base, 0, tip, base); }
      heart(size, col, gloss = .35) {
        const N = 28, R = 5, at = (k, s, sign) => { const t = s / N * Math.PI * 2, f = k / R, x = 16 * Math.sin(t) ** 3, y = 13 * Math.cos(t) - 5 * Math.cos(2 * t) - 2 * Math.cos(3 * t) - Math.cos(4 * t); return V(x * f / 34 * size, (y * f) / 34 * size, sign * Math.sqrt(1 - f * f) * .24 * size); };
        for (const sign of [1, -1]) for (let k = 0; k < R; k++) for (let s = 0; s < N; s++) { const a = at(k, s, sign), b = at(k, s + 1, sign), c = at(k + 1, s + 1, sign), d = at(k + 1, s, sign), n = p => V(p.x, p.y, p.z * 3 + sign * .02 * size).normalize(); if (k) this.tri(a, b, c, n(a), n(b), n(c), col, gloss); this.tri(a, c, d, n(a), n(c), n(d), col, gloss); }
        return this;
      }
      star(r, col, gloss = .7) { const e = i => { const w = i * Math.PI / 5, k = i % 2 ? r * .46 : r; return V(Math.sin(w) * k, Math.cos(w) * k, 0); }; for (let i = 0; i < 10; i++) { this.flat(V(0, 0, r * .30), e(i + 1), e(i), col, gloss); this.flat(V(0, 0, -r * .30), e(i), e(i + 1), col, gloss); } return this; }
      bow(s, col) { for (const k of [-1, 1]) { const save = this.m.clone(); this.m.multiply(new THREE.Matrix4().compose(V(k * .52 * s, .04 * s, 0), new THREE.Quaternion().setFromEuler(new THREE.Euler(0, 0, k * .25)), V(1, .62, .42))); this.ball(.5 * s, col, .2, 12); this.m.copy(save).multiply(new THREE.Matrix4().compose(V(k * .24 * s, -.62 * s, 0), new THREE.Quaternion().setFromEuler(new THREE.Euler(0, 0, k * .32)), V(1, 1, 1))); this.box(.26 * s, .62 * s, .06 * s, col.clone().multiplyScalar(.86), .1); this.m.copy(save); } return this.ball(.2 * s, col, .2, 10); }
      mesh(material) {
        const g = keep(new THREE.BufferGeometry());
        g.setAttribute('position', new THREE.Float32BufferAttribute(this.p, 3)); g.setAttribute('normal', new THREE.Float32BufferAttribute(this.n, 3)); g.setAttribute('color', new THREE.Float32BufferAttribute(this.c, 4)); g.setAttribute('uv', new THREE.Float32BufferAttribute(this.u, 2));
        const o = new THREE.Mesh(g, material); o.frustumCulled = false; return o;
      }
    }
    Clay.nm = new THREE.Matrix3();
    const C = hex => new THREE.Color(hex), RED = C('#c8262c'), GOLD = C('#e2b04a'), WHITE = C('#f7f1e6'), WOOD = C('#7a5236'), GREEN = C('#2f6b45');

    // 彩灯：一串发光点，颜色轮着来，慢慢明暗
    const lights = (at, size, colors) => { const o = points(at, at.map(() => size), 'gl_FragColor = vec4(uColor * vTint, a * vK * uPower);', 'k = .55 + .45 * sin(uTime * (1.1 + aSeed) + aSeed * 40.);', {}, at.map((_, i) => { const c = C(colors[i % colors.length]); return [c.r, c.g, c.b]; })); o.material.uniforms.uColor.value.set('#ffffff'); return o; };
    const WARM = ['#ffd28a'], PARTY = ['#ffcf80', '#ff8a70', '#ffd890', '#9fd8a0', '#8fc4ff'];

    // 松枝：从 root 往 dir 伸，两边长针叶
    function sprig(k, root, dir, len, needle, seed, dark, light, up) {
      const side = dir.clone().cross(up).normalize(), n = Math.max(4, Math.round(len / needle * 2.6));
      for (let i = 0; i < n; i++) { const t = (i + .4) / n, p = root.clone().addScaledVector(dir, len * t);
        for (const s of [-1, 0, 1]) { const d = dir.clone().multiplyScalar(.75).addScaledVector(side, s * .85).addScaledVector(up, .30 * (rnd(seed + i * 3 + s) - .2)).normalize(), nn = up.clone().multiplyScalar(.75).addScaledVector(dir, .55).addScaledVector(side, s * .3).normalize(), g = .55 + .45 * t; k.blade(p, d, needle * (1.15 - .35 * t), needle * .34, d.clone().cross(nn).normalize(), dark.clone().multiplyScalar(g), light.clone().multiplyScalar(.75 + .25 * t + .2 * (rnd(seed + i) - .5)), nn); } }
    }
    /** 一棵圣诞树：h 多高。返回灯和挂件的位置 */
    function pine(k, h, detail) {
      const dark = C('#1c4a34'), light = C('#4f9a63'), rows = Math.round(19 * detail) + 4, base = h * .13, hang = [], led = [];
      k.at().lathe([[h * .030, 0], [h * .024, h * .3], [h * .006, h * .95]], WOOD, 0, 8);
      for (let r = 0; r < rows; r++) { const f = r / (rows - 1), y = base + (h * .97 - base) * f, reach = h * .34 * Math.pow(1 - f, .86) + h * .018, n = Math.round((8 + 8 * (1 - f)) * (.6 + .4 * detail));
        for (let i = 0; i < n; i++) { const w = (i + (r % 2) * .5 + .3 * rnd(r * 31 + i)) / n * Math.PI * 2, len = reach * (.86 + .24 * rnd(r * 17 + i)), dir = V(Math.sin(w), -.42 + .62 * f + .22 * (rnd(r * 13 + i) - .5), Math.cos(w)).normalize();
          sprig(k, V(0, y, 0), dir, len, h * .058 / Math.pow(detail, .35), r * 97 + i * 13, dark, light, V(Math.sin(w) * .35, 1, Math.cos(w) * .35).normalize());
          const tip = V(0, y, 0).addScaledVector(dir, len * .90); if (f < .93 && rnd(r * 7 + i * 3) < .15) hang.push(tip.clone()); else if (rnd(r * 5 + i * 11) < .42) led.push([tip.x, tip.y + h * .012, tip.z]); } }
      const colors = [RED, GOLD, C('#e9e2d0'), RED, C('#b5333c')];
      hang.forEach((p, i) => { const s = h * (.016 + .008 * rnd(i + 5)); k.at(p.x, p.y - s, p.z).ball(s, colors[i % colors.length], .7, 10); });
      k.at(0, h * 1.02, 0).star(h * .062, C('#ffd469'), .95);
      return led;
    }
    const gift = (k, x, z, w, h, turn, paper, ribbon) => { k.at(x, 0, z, 0, turn).box(w, h, w * .8, paper, .12); k.box(w * .16, h * 1.012, w * .81, ribbon, .3); k.box(w * 1.01, h * 1.006, w * .13, ribbon, .3); k.at(x, h * 1.02 + w * .06, z, 0, turn).bow(w * .26, ribbon); };
    const plate = (k, r, col = WHITE) => k.at().lathe([[0, .001], [r * .62, .001], [r * .70, .003], [r, .012], [r * .985, .015], [r * .68, .007], [0, .006]], col, .5, 32);

    // 摆在桌上的（原点在桌面）和立在地上的（原点在地面）。返回 {mesh, 灯, 影子半径}
    const THINGS = {
      tree(k) { const led = pine(k, 1.55, 1); k.at().lathe([[.40, 0], [.42, .012], [.30, .05], [.05, .085]], RED, 0, 36, w => 1 + .035 * Math.sin(w * 11)); gift(k, -.30, .30, .20, .15, .4, C('#3f7a5c'), GOLD); gift(k, .27, .36, .16, .20, -.3, C('#d8c49a'), RED); gift(k, .02, .46, .22, .10, .1, C('#b23a3f'), WHITE); return {led, size: .095, colors: PARTY, shadow: 1.25}; },
      smallTree(k) { k.at().lathe([[0, 0], [.024, 0], [.030, .034], [.027, .036], [0, .034]], C('#b8484a'), .2, 20); const t = new Clay(), led = pine(t, .20, .42); k.p.push(...t.p.map((v, i) => i % 3 === 1 ? v + .022 : v)); k.n.push(...t.n); k.c.push(...t.c); k.u.push(...t.u); return {led: led.filter((_, i) => i % 2 === 0).map(([x, y, z]) => [x, y + .022, z]), size: .026, colors: WARM, shadow: .20}; },
      mandarins(k) { plate(k, .078, C('#e9ded0')); const o = C('#f08a24'); [[-.030, .032, .018], [.031, .032, .016], [.0, .032, -.033], [0, .078, .001]].forEach(([x, y, z], i) => { k.at(x, y, z, .15 * i, i, .1).ball(.029, o, .22, 16, .86); k.at(x, y + .0245, z).lathe([[.0035, 0], [.002, .004], [0, .004]], GREEN, 0, 6); if (i % 3 === 0) k.blade(V(0, .002, 0), V(.8, .35, .3).normalize(), .026, .014, V(-.3, 0, .8).normalize(), GREEN, C('#5fa35a'), V(0, 1, .2).normalize()); }); k.at(.075, .0025, .052, 0, .5).box(.052, .0024, .086, RED, .05); k.at(.075, .005, .052, 0, .5).box(.020, .0006, .020, GOLD, .4); return {shadow: .24}; },
      tangyuan(k) { k.at().lathe([[0, 0], [.026, 0], [.028, .006], [.046, .026], [.055, .046], [.052, .047], [.043, .030], [0, .034]], WHITE, .55, 28); k.at(0, .036, 0).lathe([[.0475, 0], [0, .0006]], C('#f3e6cf'), .3, 24); [[-.018, .012], [.017, .015], [.002, -.018], [.028, -.012], [-.027, -.012]].forEach(([x, z], i) => k.at(x, .040, z).ball(.0125, i === 2 ? C('#f4b9bf') : C('#fffaf2'), .4, 14)); k.at(.062, .010, .034, 0, -.9).tube([V(0, 0, .05), V(0, .002, 0), V(0, -.002, -.03)], t => t > .8 ? .006 : .0022, WHITE, .5); return {shadow: .17, steam: .06}; },
      zongzi(k) { plate(k, .080, C('#dfe6e0')); const leaf = C('#6f9a55'), pale = C('#b7bf73'); [[-.034, .012, .3], [.034, .016, 1.5], [0, -.034, 2.6]].forEach(([x, z, w]) => { k.at(x, .009, z, 0, w); const s = .036, a = V(-s, 0, -s * .7), b = V(s, 0, -s * .7), c = V(0, 0, s), d = V(0, s * 1.55, 0); k.flat(a, d, b, leaf, .1); k.flat(b, d, c, leaf.clone().multiplyScalar(.86), .1); k.flat(c, d, a, pale.clone().lerp(leaf, .5), .1); for (const t of [.30, .52]) { const m = p => p.clone().lerp(d, t).multiply(V(1.05, 1, 1.05)); k.tube([m(a), m(b), m(c), m(a)], .0011, C('#d6453d'), 0, 4); } }); return {shadow: .24}; },
      mooncakes(k) { plate(k, .082, C('#e6edf0')); const crust = C('#c98a45'), top = C('#dba45c'); [[-.036, .009, .016], [.036, .009, .014], [0, .009, -.036], [0, .036, .002]].forEach(([x, y, z], i) => { const petal = w => 1 + .05 * Math.cos(w * 12); k.at(x, y, z, 0, i * .4).lathe([[0, 0], [.029, 0], [.0305, .004], [.0305, .022], [.0285, .026]], crust, .15, 48, petal); k.lathe([[.0285, .026], [.023, .0268], [.0225, .0250], [.017, .0250], [.0165, .0268], [0, .0268]], top, .2, 48, petal, false); for (let j = 0; j < 6; j++) { const w = j / 6 * Math.PI * 2; k.at(x + Math.sin(w) * .0105, y + .0268, z + Math.cos(w) * .0105).ball(.0042, crust, .15, 8, .4); } }); return {shadow: .25}; },
      roses(k) { k.at().lathe([[0, 0], [.024, 0], [.031, .012], [.033, .035], [.022, .066], [.020, .080], [.025, .088], [.022, .088], [.017, .078], [0, .074]], C('#dfe9ee'), .75, 28); for (let i = 0; i < 9; i++) { const w = i * 2.4, r = i ? .020 + .030 * Math.sqrt(i / 9) : 0, x = Math.sin(w) * r, z = Math.cos(w) * r, y = .150 - r * .75 + .012 * rnd(i); k.at().tube([V(0, .07, 0), V(x * .5, .11, z * .5), V(x, y, z)], .0016, GREEN); const c = [C('#c2203a'), C('#d6455a'), C('#b3182f')][i % 3]; for (let l = 0; l < 4; l++) k.at(x, y - .002 + l * .0018, z, z * 6, i + l, -x * 6).lathe([[.004, 0], [.0155 - l * .0034, .006], [.0175 - l * .0040, .015 + l * .0012], [.0150 - l * .0038, .0165 + l * .0012]], c.clone().multiplyScalar(1.12 - l * .12), .08, 15, t => 1 + .07 * Math.sin(t * 3 + l * 1.7)); if (i % 2 === 0) { k.at(); const d = V(x * 1.4 + .2 * Math.sin(w), .1, z * 1.4 + .2 * Math.cos(w)).normalize(); k.blade(V(x * .6, .112, z * .6), d, .034, .020, V(d.z, 0, -d.x).normalize(), GREEN, C('#5c9a5e'), V(d.x * .3, 1, d.z * .3).normalize()); } } return {shadow: .20}; },
      cake(k) { const cream = C('#fff3e4'), pink = C('#f2a9b4'); k.at().lathe([[0, 0], [.038, 0], [.012, .010], [.012, .026], [.082, .032], [.083, .036], [0, .036]], WHITE, .55, 36); k.at(0, .036, 0).lathe([[.064, 0], [.066, .004], [.066, .046], [.062, .050], [0, .050]], cream, .12, 40); k.lathe([[.0672, .050], [.0672, .034], [.0660, .031]].reverse(), pink, .3, 40, w => 1); for (let i = 0; i < 14; i++) { const w = i / 14 * Math.PI * 2; k.at(Math.sin(w) * .0665, .036 + .030 - .006 * (i % 3), Math.cos(w) * .0665).ball(.0075, pink, .3, 8, 1.5); k.at(Math.sin(w) * .055, .089, Math.cos(w) * .055).lathe([[.0075, 0], [.006, .005], [.0025, .010], [0, .013]], cream, .15, 10); } for (let i = 0; i < 5; i++) { const w = i / 5 * Math.PI * 2 + .3; k.at(Math.sin(w) * .038, .091, Math.cos(w) * .038).ball(.0095, C('#d5263a'), .5, 10, 1.15); } const led = []; [[0, 0], [-.022, .010], [.022, .008], [.004, -.020]].forEach(([x, z], i) => { k.at(x, .086, z).lathe([[.0024, 0], [.0024, .040], [0, .040]], [C('#8fc4ff'), C('#ffd469'), C('#f2a9b4'), C('#9fd8a0')][i], .2, 8); k.at(x, .131, z).ball(.0038, C('#ffd27a'), 1, 8, 1.7); led.push([x, .133, z]); }); return {led, size: .055, colors: ['#ffb45a'], shadow: .24}; },
      balloons(k) { const cs = ['#e8687a', '#f3c25a', '#7fb7e6', '#f4a7b5', '#93cfa4', '#f6efe2', '#b79be0']; k.at(0, 0, 0).lathe([[0, 0], [.05, 0], [.055, .02], [.03, .05], [0, .055]], GOLD, .5, 20); cs.forEach((c, i) => { const w = i * 2.4, r = i ? .13 + .02 * i : 0, x = Math.sin(w) * r, z = Math.cos(w) * r, y = 1.42 + .13 * Math.cos(i * 1.9) - r * .5; k.at(x, y, z, z * .7, 0, -x * .7).lathe(Array.from({length: 13}, (_, j) => { const t = Math.PI * j / 12; return [Math.sin(t) * .115 * (1 - .10 * Math.cos(t)), -Math.cos(t) * .14 - (t < .4 ? .02 : 0)]; }), C(c), .55, 22); k.at().tube([V(0, .05, 0), V(x * .3, .7, z * .3), V(x * .97, y - .155, z * .97)], .0016, WHITE); }); return {shadow: .75}; },
    };

    let drop = 0;                                   // 窗前挂着锅的厨房：花环、福字再放低一点（scene.json 的 decor.drop）
    const topOf = roof => Math.min(roof, 2.34);     // 落地窗很高，挂太高画面里看不见
    // 挂在窗边的。win [中心x, 中心y, z, 宽, 高]，y 从窗户上沿往下量
    const HANGING = {
      wreath(k, [x, y, z, w, h]) { const roof = y + h / 2, top = topOf(roof), R = Math.min(.17, w * .16), at = V(x, top - .50 - drop, z + .05), dark = C('#1f5238'), light = C('#58a069'); for (let i = 0; i < 46; i++) { const a = i / 46 * Math.PI * 2, n = V(Math.sin(a), Math.cos(a), 0), t = V(Math.cos(a), -Math.sin(a), 0); for (const s of [-1, 0, 1]) { k.at(at.x, at.y, at.z); sprig(k, n.clone().multiplyScalar(R + s * .012), t.clone().addScaledVector(n, s * .75).addScaledVector(V(0, 0, 1), s ? .15 : .5).normalize(), .058 + .026 * rnd(i * 3 + s), .032, i * 7 + s, dark, light, V(n.x * s * .4, n.y * s * .4, 1).normalize()); } if (i % 5 === 2) k.at(at.x + n.x * R, at.y + n.y * R, at.z + .034).ball(.011, i % 2 ? RED : GOLD, .65, 10); } k.at(at.x, at.y - R - .005, at.z + .045).bow(.085, RED); k.at().tube([V(at.x, at.y + R, at.z), V(at.x, roof - .02, at.z)], .003, RED); return {}; },
      fairyLights(k, [x, y, z, w, h], set) { const top = topOf(y + h / 2) - .20, led = [], swags = 3, wide = w + .10; for (let s = 0; s < swags; s++) { const line = []; for (let i = 0; i <= 12; i++) { const t = i / 12, p = V(x - wide / 2 + wide * (s + t) / swags, top - .13 * (1 - (2 * t - 1) ** 2), z + .13); line.push(p); if (i % 2) led.push([p.x, p.y - .012, p.z]); } k.at().tube(line, .0022, C('#4a5a48'), 0, 4); } return {led, size: .11, colors: set === 'love' ? ['#ffb3b0', '#ffd9b0'] : set === 'birthday' ? PARTY : WARM}; },
      baubles(k, [x, y, z, w, h]) { const roof = y + h / 2, top = topOf(y + h / 2) - .06, list = [[-.44, .52, 0], [-.33, .34, 1], [-.22, .62, 2], [.22, .56, 1], [.33, .36, 0], [.44, .64, 2]]; list.forEach(([u, d, kind], i) => { const px = x + u * w, py = top - d, c = [RED, GOLD, WHITE][kind]; k.at().tube([V(px, roof, z + .12), V(px, py + .03, z + .12)], .0012, GOLD, .3, 4); if (kind === 2) k.at(px, py, z + .12, 0, .3).star(.042, GOLD, .8); else { k.at(px, py, z + .12).ball(.036, c, .75, 18); k.at(px, py + .034, z + .12).lathe([[.009, 0], [.009, .010], [0, .012]], GOLD, .6, 8); } }); return {}; },
      lanterns(k, [x, y, z, w, h]) { const roof = y + h / 2, top = topOf(y + h / 2) - .05, led = []; for (const s of [-1, 1]) { const px = x + s * w * .36, py = top - .42, g = z + .15, rib = a => 1 - .06 * (1 - Math.abs(Math.sin(a * 6))); k.at().tube([V(px, roof, g), V(px, py + .13, g)], .0022, RED, 0, 4); k.at(px, py, g).lathe(Array.from({length: 11}, (_, i) => { const t = .30 + (Math.PI - .60) * i / 10; return [Math.sin(t) * .150, -Math.cos(t) * .118]; }), C('#e03a30'), .95, 48, rib); for (const q of [-1, 1]) k.at(px, py + q * .118, g).lathe([[0, -.012], [.050, -.012], [.050, .012], [0, .012]], GOLD, .5, 20); for (let i = 0; i < 9; i++) { const a = i / 9 * Math.PI * 2; k.at().tube([V(px + Math.sin(a) * .010, py - .14, g + Math.cos(a) * .010), V(px + Math.sin(a) * .017, py - .29 - .01 * rnd(i), g + Math.cos(a) * .017)], .0024, C('#d8a13a'), .1, 4); } k.at(px, py - .140, g).ball(.017, GOLD, .5, 10); led.push([px, py, g + .10]); } return {led, size: .75, colors: ['#ff7a48'], steady: true, power: .22}; },
      moonLanterns(k, [x, y, z, w, h]) { const roof = y + h / 2, top = topOf(y + h / 2) - .05, led = [], list = [[-.38, .30, '#f7d98e'], [-.14, .46, '#f3a56a'], [.14, .34, '#f6e3a8'], [.38, .50, '#ee8f6d']]; list.forEach(([u, d, c]) => { const px = x + u * w, py = top - d, g = z + .15; k.at().tube([V(px, roof, g), V(px, py + .10, g)], .0018, GOLD, 0, 4); k.at(px, py, g).lathe(Array.from({length: 11}, (_, i) => { const t = .28 + (Math.PI - .56) * i / 10; return [Math.sin(t) * .092, -Math.cos(t) * .092]; }), C(c), .95, 36, a => 1 - .04 * (1 - Math.abs(Math.sin(a * 6)))); for (const q of [-1, 1]) k.at(px, py + q * .09, g).lathe([[0, -.007], [.030, -.007], [.030, .007], [0, .007]], WOOD, .3, 16); k.at().tube([V(px, py - .10, g), V(px, py - .19, g)], .004, C('#c9553f'), .1, 5); led.push([px, py, g + .07]); }); return {led, size: .48, colors: ['#ffc06a'], steady: true, power: .30}; },
      hearts(k, [x, y, z, w, h]) { const roof = y + h / 2, top = topOf(y + h / 2) - .06, cs = [C('#d63a4f'), C('#f29aa6'), C('#f7d3cf')]; [[-.42, .36], [-.30, .60], [-.18, .40], [-.06, .30], [.08, .52], [.20, .34], [.32, .62], [.43, .42]].forEach(([u, d], i) => { const px = x + u * w, py = top - d; k.at().tube([V(px, roof, z + .12), V(px, py + .02, z + .12)], .0012, WHITE, 0, 4); k.at(px, py, z + .12, 0, .25 * Math.sin(i * 2)).heart(.080 + .022 * (i % 3), cs[i % 3]); }); return {}; },
      bunting(k, [x, y, z, w, h]) { const top = topOf(y + h / 2) - .30, n = 9, cs = ['#e8687a', '#f3c25a', '#7fb7e6', '#93cfa4', '#f4a7b5'].map(C), line = [], wide = w + .16; for (let i = 0; i <= n * 2; i++) { const t = i / n / 2; line.push(V(x - wide / 2 + wide * t, top - .16 * (1 - (2 * t - 1) ** 2), z + .16)); } k.at().tube(line, .0025, WHITE, 0, 4); for (let i = 0; i < n; i++) { const a = line[i * 2], b = line[i * 2 + 2], m = line[i * 2 + 1].clone().add(V(0, -.13, .006)), q = cs[i % 5], f = V(0, 0, 1), r = V(0, 0, -1), g = .012; const A = a.clone().add(V(g, 0, 0)), B = b.clone().add(V(-g, 0, 0)); k.tri(A, m, B, f, f, f, q); k.tri(A, B, m, r, r, r, q); } return {}; },
    };

    // 红纸金字的“福”，贴在窗玻璃里面
    function fuSticker([x, y, z, w, h], lit) {
      const c = document.createElement('canvas'); c.width = c.height = 256; const q = c.getContext('2d');
      q.translate(128, 128); q.rotate(Math.PI / 4); q.fillStyle = '#c4202a'; q.fillRect(-88, -88, 176, 176); q.strokeStyle = '#e9bd58'; q.lineWidth = 4; q.strokeRect(-78, -78, 156, 156); q.lineWidth = 1.5; q.strokeRect(-72, -72, 144, 144); q.rotate(-Math.PI / 4);
      q.fillStyle = '#f2c55e'; q.font = '700 118px KaiTi, STKaiti, "Kaiti SC", SimSun, serif'; q.textAlign = 'center'; q.textBaseline = 'middle'; q.fillText('福', 0, 6);
      const t = keep(new THREE.CanvasTexture(c)); t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4;
      const m = keep(new THREE.ShaderMaterial({uniforms: {map: {value: t}, uLit: {value: new THREE.Color(1, 1, 1)}, uShade: {value: new THREE.Color(.6, .6, .65)}, uDir: {value: V(0, 0, 1)}}, transparent: true, side: THREE.DoubleSide, toneMapped: false,
        vertexShader: 'varying vec2 vUv; void main() { vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }',
        fragmentShader: `uniform sampler2D map; uniform vec3 uLit, uShade; varying vec2 vUv; void main() { vec4 c = texture2D(map, vUv); if (c.a < .4) discard; gl_FragColor = vec4(c.rgb * mix(uShade, uLit, .75), 1.);
          #include <colorspace_fragment>
          }`}));
      const o = new THREE.Mesh(keep(new THREE.PlaneGeometry(.42, .42)), m); o.position.set(x, topOf(y + h / 2) - .46 - drop, z + .045); lit.push(m); return o;
    }
    // 窗外夜空里的烟花：几发轮着放，每发炸开、往下坠、散掉
    function buildFireworks(wins) {
      const [x, y, z, w, h] = wins[0], shells = 4, each = 150, at = [], tint = [], cs = ['#ffc46a', '#ff7d78', '#8fd0ff', '#ffe9b0'].map(C);
      for (let s = 0; s < shells; s++) for (let i = 0; i < each; i++) { const u = rnd(i + s * 200) * 2 - 1, a = rnd(i + s * 200 + 50) * Math.PI * 2, r = Math.sqrt(1 - u * u), k = .90 + .10 * rnd(i + s * 200 + 99); at.push([Math.cos(a) * r * k, u * k, s + .5 * (Math.sin(a) * r * .5 + .5)]); const c = cs[(s + (i % 9 === 0 ? 1 : 0)) % 4]; tint.push([c.r, c.g, c.b]); }
      const o = points(at, at.map((_, i) => .055 + .045 * rnd(i + 7)), 'gl_FragColor = vec4(uColor * vTint, a * vK * uPower);',
        `float s = floor(position.z), beat = uTime * .17 + s * .27, n = floor(beat), t = fract(beat) * 5.9; vec2 c = fract(sin(vec2(n * 12.9 + s * 78.2, n * 39.4 + s * 11.1)) * 43758.5) - .5;
         float grow = 1. - exp(-t * 2.6); p = vec3(uWin.x + c.x * uWin.z * 1.3, uWin.y + uWin.w * (.22 + .22 * c.y), uBack - 2.1 - s * .25) + vec3(position.xy, 0.) * (.50 + .24 * fract(n * .37 + s * .61)) * grow; p.y -= .055 * t * t;
         k = smoothstep(0., .05, t) * smoothstep(2.6, .7, t + aSeed * .5) * (.65 + .35 * sin(uTime * 21. + aSeed * 90.) * step(.9, t));`, {uWin: {value: new THREE.Vector4(x, y, w, h)}, uBack: {value: z}}, tint);
      o.material.vertexShader = 'uniform vec4 uWin; uniform float uBack; ' + o.material.vertexShader; o.material.uniforms.uColor.value.set('#ffffff'); o.renderOrder = -3; return o;
    }
    // 中秋、元宵的满月：挂在窗外，云厚就看不见
    function buildMoon([x, y, z, w, h]) {
      const m = keep(new THREE.ShaderMaterial({uniforms: {uPower: {value: 0}}, transparent: true, depthWrite: false, toneMapped: false, vertexShader: 'varying vec2 vUv; void main() { vUv = uv * 2. - 1.; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }',
        fragmentShader: `uniform float uPower; varying vec2 vUv; void main() { float r = length(vUv) * 4., disc = smoothstep(1., .955, r); vec2 q = vUv * 4.; float sea = .10 * smoothstep(.42, .1, length(q - vec2(-.28, .25))) + .09 * smoothstep(.36, .08, length(q - vec2(.22, .34))) + .08 * smoothstep(.5, .1, length(q - vec2(.12, -.34)));
          float halo = .34 * exp(-max(r - 1., 0.) * 1.7) * smoothstep(4., 2.4, r); vec3 c = vec3(1., .93, .74) * (1. - sea); gl_FragColor = vec4(c, max(disc, halo) * uPower);
          #include <colorspace_fragment>
          }`}));
      const o = new THREE.Mesh(keep(new THREE.PlaneGeometry(1.76, 1.76)), m); o.position.set(x + w * .12 + (x > 0 ? .3 : -.1), y + h * .06, z - 2.9); o.renderOrder = -4; o.frustumCulled = false; return o;
    }

    let now = '', root = null, parts = null;
    /** 按节日布置。spots 是 scene.json 的 decor：{desk: [x, z], floor: [x, z, 大小]}；blob(半径) 造一片影子 */
    function build(group, name, {windows, desk, spots, blob, steam, lit}) {
      clear(); now = resolve(name); if (!now) return; drop = spots?.drop || 0;
      const set = SETS[now], glows = []; root = new THREE.Group(); root.name = 'decor'; group.add(root); const cloth = shaded(0xffffff, true); lit.push(cloth); parts = {glows, lit: [cloth], steam: null, fireworks: null, moon: null};
      const addLights = (r, x, y, z, s) => { if (!r.led?.length) return; const o = lights(r.led.map(p => [p[0] * s + x, p[1] * s + y, p[2] * s + z]), r.size * s, r.colors); if (r.steady) o.material.vertexShader = o.material.vertexShader.replace('k = .55 + .45 * sin(uTime * (1.1 + aSeed) + aSeed * 40.);', ''); o.userData.power = r.power || 1; glows.push(o); root.add(o); };
      const place = (kind, spot, y) => { if (!kind || !spot) return; const [x, z, s = 1] = spot, k = new Clay(), r = THINGS[kind](k), o = k.mesh(cloth); o.position.set(x, y, z); o.scale.setScalar(s); root.add(o); addLights(r, x, y, z, s);
        const shade = blob(y); shade.position.x = x; shade.position.z = z; shade.scale.setScalar(r.shadow * s); shade.material.uniforms.uA.value = y ? .5 : .62; root.add(shade); if (r.steam) { parts.steam = steam([x, y + r.steam, z], .8); root.add(parts.steam); } };
      place(set.floor, spots?.floor, .001); place(set.desk, spots?.desk, desk);
      const k = new Clay();
      windows.forEach((win, i) => { for (const kind of set.window) { if (kind === 'fu') { const o = fuSticker(win, lit); parts.lit.push(o.material); root.add(o); } else addLights(HANGING[kind](k, win, now), 0, 0, 0, 1); } });
      if (k.p.length) root.add(k.mesh(cloth));
      if (set.fireworks) root.add(parts.fireworks = buildFireworks(windows)); if (set.moon) root.add(parts.moon = buildMoon(windows[0]));
    }
    function clear() { root?.removeFromParent(); root = null; parts = null; now = ''; }
    return {
      build, clear, get name() { return now; }, get lit() { return parts?.lit || []; }, get steam() { return parts?.steam || null; },
      /** dark 天有多黑（0～1），cloud 云有多厚：烟花和月亮只在晚上看得见，彩灯白天淡一点 */
      update(px, dark, cloud) {
        if (!parts) return; const clear_ = Math.max(0, 1 - cloud * 1.1);
        for (const o of parts.glows) { o.material.uniforms.uPx.value = px; o.material.uniforms.uPower.value = (.45 + .55 * dark) * o.userData.power; }
        if (parts.fireworks) { parts.fireworks.visible = dark > .5; parts.fireworks.material.uniforms.uPx.value = px; parts.fireworks.material.uniforms.uPower.value = dark * (.35 + .65 * clear_); }
        if (parts.moon) { parts.moon.visible = dark > .05 && clear_ > .02; parts.moon.material.uniforms.uPower.value = dark * clear_; }
      },
    };
  }
  return {create, SETS, resolve};
});
