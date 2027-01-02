// 她待的 3D 房间：在 Blender 里建好、把光影烘进贴图（tool/room_author），这里负责显示。
//
// 一个房间 = 一个 room.glb（网格，已经合并好）+ 每个时段一套贴图（白天 / 傍晚 / 夜晚 / 深夜）+
// scene.json（灯泡位置、取景、每个时段的灯光色）+ motion.json（杯子、笔、视线、猫怎么配合每段动作）。
// 光影都在贴图里，显卡只要贴图，不用算光；换时段时两套贴图渐变过去。
// 会动的只有：窗帘、猫、灯串、灰尘、热气、炉火，和她手里会拿起来的东西。
// 各房间不一样的地方都写在 scene.json 里（有哪些组、几盏灯、几扇窗、爱做什么），这里不认识具体哪间房。
(function(root, factory) {
  const node = typeof module === 'object' && module.exports;
  const api = node ? factory(require('./room-weather.js'), require('./room-decor.js')) : factory(root.RoomWeather, root.RoomDecor);
  if (node) module.exports = api;
  else root.RoomScene = api;
})(typeof window !== 'undefined' ? window : globalThis, function(Weather, Decor) {
  'use strict';

  const MODES = Object.freeze(['day', 'dusk', 'night', 'late']);
  const FADE_SECONDS = 2.5;
  const GROUPS = ['floor', 'wall', 'room', 'bed', 'near', 'art', 'cat', 'catd', 'curtain'];
  const resolveMode = mode => MODES.includes(mode) ? mode : 'day';
  const clamp01 = x => Math.max(0, Math.min(1, x));
  const smooth = x => { x = clamp01(x); return x * x * (3 - 2 * x); };

  // 每个时段她待着时爱做什么（权重）。动作文件由 tool/motion_author 生成，都从坐姿待机开始、回到坐姿待机
  const HABITS = Object.freeze({
    day: {sit_write: 3, sit_sip: 3, sit_pet: 2, sit_window: 2, sit_chin: 2, sit_stretch: 1},
    dusk: {sit_window: 3, sit_sip: 2, sit_write: 2, sit_pet: 2, sit_chin: 2, sit_stretch: 1},
    night: {sit_write: 3, sit_chin: 3, sit_sip: 2, sit_pet: 2, sit_stretch: 1, sit_window: 1, sit_yawn: 1},
    late: {sit_chin: 4, sit_pet: 2, sit_window: 2, sit_stretch: 2, sit_yawn: 3},
  });

  /** 挑下一个小动作：按时段的权重，不连着做同一个。 */
  function pickHabit(mode, last, available, random = Math.random, habits = HABITS) {
    const entries = Object.entries(habits[resolveMode(mode)])
      .filter(([name]) => name + '.vrma' !== last && (!available || available(name + '.vrma')));
    const total = entries.reduce((sum, [, w]) => sum + w, 0);
    if (!total) return null;
    let at = random() * total;
    for (const [name, w] of entries) { at -= w; if (at < 0) return name + '.vrma'; }
    return entries[entries.length - 1][0] + '.vrma';
  }
  /**
   * 从 eye 往画面四角看出去，会不会看到房间外面。bounds = [左墙, 右墙, 天花板, 房间朝镜头这边到哪为止]。
   * 房间朝镜头的那面没有墙：镜头在屋里时怎么看都是屋里；退到开口外面时，四个角都得从开口里进去。
   */
  function seesOutside(eye, corners, [left, right, top, front], margin = .12) {
    if (eye[0] < left + margin || eye[0] > right - margin || eye[1] < margin || eye[1] > top - margin) return true;
    if (eye[2] <= front) return false;
    return corners.some(c => {
      const dz = c[2] - eye[2];
      if (dz >= -1e-6) return true;
      const k = (front - eye[2]) / dz, x = eye[0] + (c[0] - eye[0]) * k, y = eye[1] + (c[1] - eye[1]) * k;
      return x < left || x > right || y < 0 || y > top;
    });
  }
  /** 两个小动作之间歇多久（秒） */
  const habitGap = (random = Math.random) => 7 + random() * 12;

  /** 在逐帧数组里按时间取值（线性插值） */
  function sampleRow(rows, at) {
    if (!rows || !rows.length) return null;
    const x = Math.max(0, Math.min(rows.length - 1, at)), i = Math.floor(x), k = x - i;
    const a = rows[i], b = rows[Math.min(rows.length - 1, i + 1)];
    return typeof a === 'number' ? a + (b - a) * k : a.map((v, j) => v + (b[j] - v) * k);
  }

  /**
   * 会拿起来的东西，统一成 {名字: {rest: [x,y,z,四元数], clips: {动作: 每帧一行}}}。
   * 新房间的 motion.json 直接是这个样子；苏晚那间存的是 cup（7 个数）和 pen（笔尖 + 朝笔尾的方向）。
   */
  function propTracks(motion) {
    const out = {};
    // 从竖直转到方向 d 的四元数
    const aim = ([x, y, z, dx, dy, dz]) => { const n = Math.hypot(dx, dy, dz) || 1, w = 1 + dy / n, q = w < 1e-6 ? [1, 0, 0, 0] : [dz / n, 0, -dx / n, w], l = Math.hypot(...q); return [x, y, z, ...q.map(v => v / l)]; };
    if (motion.props) {
      for (const [name, rest] of Object.entries(motion.props)) out[name] = {rest, clips: {}};
      for (const [clip, m] of Object.entries(motion.clips)) for (const [name, rows] of Object.entries(m.props || {})) if (out[name]) out[name].clips[clip] = rows;
      return out;
    }
    if (motion.cup) out.cup = {rest: [...motion.cup, 0, 0, 0, 1], clips: {}};
    if (motion.pen) out.pen = {rest: aim(motion.pen), clips: {}};
    for (const [clip, m] of Object.entries(motion.clips)) { if (m.cup && out.cup) out.cup.clips[clip] = m.cup; if (m.pen && out.pen) out.pen.clips[clip] = m.pen.map(aim); }
    return out;
  }
  /** 在两行 [x,y,z,四元数] 之间过渡；四元数正负号不同也走近路 */
  function mixPose(a, b, k) {
    const sign = a[3] * b[3] + a[4] * b[4] + a[5] * b[5] + a[6] * b[6] < 0 ? -1 : 1;
    // 第 8～10 个数（可有可无）是三个方向的缩放：面团按下去会变扁
    return a.map((v, i) => { const to = i < 3 || i > 6 ? b[i] : b[i] * sign; return v + (to - v) * k; });
  }

  /**
   * 翻到一半的书页弯成什么样。p：翻了几成（0 平躺在她右手边，1 平躺在左手边）；u：离书脊多远（0～1）；w：页宽；v：靠她多少（-.5～.5）。
   * bend 弯多少：正 = 纸边领先（被指尖挑起来），负 = 纸边拖在后面（松手以后飘落）；skew 斜多少：靠她这边的纸角先起来。
   * 返回 [离书脊横着多远（朝左手边为正）, 比书脊高多少, 这一点的朝向（弧度）]。
   * tool/motion_author/room_xianing.py 的 page_at 是同一个算法，手指要捏在同一个地方
   */
  const pageRise = u => .0105 * (1 - .30 * u) * Math.sqrt(Math.min(1, (u + .015) * 10));
  function pageCurve(p, u, w, bend = 0, skew = 0, v = 0) {
    const turn = x => Math.PI * Math.max(0, Math.min(1, p + bend * (x - .45) + skew * x * v));
    let x = 0, y = 0;
    for (let i = 0; i < 24; i++) { const a = turn(u * (i + .5) / 24); x -= Math.cos(a) * w * u / 24; y += Math.sin(a) * w * u / 24; }
    const a = turn(u), lie = Math.cos(a) ** 2;
    return [x, y + (pageRise(u) - pageRise(0)) * lie, a];
  }
  /** 书页翻了几成：motion.json 里记的是绕书脊转过的角度，每半圈是翻一页（翻完的那页和左边原来那页长得一样，所以可以接着翻下一页） */
  const pageTurned = (qz, qw) => { const a = 2 * Math.atan2(-qz, qw); return (((a % Math.PI) + Math.PI) % Math.PI) / Math.PI; };

  function create(THREE, {GLTFLoader, renderer, scene, load, squeezer = null}) {
    const group = new THREE.Group();
    group.name = 'room';
    group.visible = false;
    scene.add(group);
    const time = {value: 0}, mixK = {value: 0};
    const shared = {uTime: time, uTop: {value: 2.39} /* 窗帘杆多高：下摆飘得比上面多 */, uMix: mixK, uPet: {value: 0}, uWag: {value: 0} /* 尾巴甩到哪了（弧度） */, uTwitch: {value: 0}, uCatGlow: {value: 0}, uShade: {value: 0} /* 太阳被云挡掉多少 */, uFlash: {value: 0}, uFire: {value: new THREE.Vector4(0, 0, 0, 0)}};
    let info = null, motion = null, id = null, mode = null, request = 0;
    let groups = GROUPS;      // 这间房有哪几组贴图
    let sets = {};            // 时段 -> {组: 贴图}
    let asleep = false;       // 看不见她的时候贴图先放掉了（见 sleep）
    const mats = {};          // 组 -> 材质
    let fur = null, catBox = null, props = null, fade = 1, tintFrom = null, tintTo = null, tint = null;
    const disposables = [];
    const keep = x => { disposables.push(x); return x; };

    const VERT = {
      plain: 'vec3 p = position;',
      // 窗帘：下摆动得多，挂着的地方不动
      curtain: `vec3 p = position; float w = pow(clamp((uTop - p.y) / 2.1, 0., 1.), 1.6);
        p.z += w * (.016 * sin(uTime * .9 + p.x * 3.1) + .008 * sin(uTime * 1.7 + p.x * 7.));
        p.x += w * .010 * sin(uTime * .7 + p.x * 2.);`,
      // aFree = (最多能往屋里鼓出多少, 被厚帘挡着几成)：挡着的地方贴在厚帘后面、跟它一起动，露出来的地方才自己飘（见 hangSheer）
      sheer: `vec3 p = position; float w = pow(clamp((uTop - .03 - p.y) / 1.4, 0., 1.), 1.4), v = pow(clamp((uTop - p.y) / 2.1, 0., 1.), 1.6);
        float blow = w * (.050 * (.6 + .4 * sin(uTime * .31)) * (1. + sin(uTime * .8 + p.x * 2.6)) + .012 * (1. + sin(uTime * 1.9 + p.x * 9. + p.y * 3.)));
        float room = max(aFree.x, 0.); p.z += min(aFree.x, 0.) + room * (1. - exp(-blow / max(room, .001))) + aFree.y * v * (.016 * sin(uTime * .9 + p.x * 3.1) + .008 * sin(uTime * 1.7 + p.x * 7.));`,
      // 猫：肚子一起一伏、耳朵偶尔抖一下、尾巴尖慢慢甩；被摸的时候头往上顶、耳朵往后贴
      // f 朝它的头、s 朝它的左边、q.y 朝上，和 tool/room_author/cat.py 里的身体坐标是一回事
      cat: `vec3 p = position; vec3 q = p - uCat; vec2 F = uHead, S = vec2(uHead.y, -uHead.x); float f = dot(q.xz, F), s = dot(q.xz, S);
        float body = smoothstep(.08, -.01, f) * smoothstep(-.20, -.06, f) * smoothstep(.022, .060, q.y);
        float br = sin(uTime * 1.75) * (1. + .4 * uPet); p.y += body * .0024 * br; p.xz += S * body * s * .034 * br;
        float head = smoothstep(.058, .094, f) * smoothstep(.034, .056, q.y);
        p.y += head * (.0007 * sin(uTime * 1.75 - .5) + uPet * (.0045 + .0028 * sin(uTime * 2.3))); p.xz += S * head * uPet * .0045 * sin(uTime * 1.5);
        float ear = smoothstep(.116, .150, q.y) * smoothstep(.055, .070, f); p.xz += S * ear * step(0., s) * uTwitch * .009 - F * ear * uPet * .009; p.y -= ear * uPet * .004;
        float tail = max(smoothstep(.079, .092, s), smoothstep(.055, .061, s) * smoothstep(-.006, .008, f)) * smoothstep(.050, .040, q.y) * smoothstep(-.11, .035, f);
        p.y += tail * (.007 + .008 * uPet) * (1. + sin(uWag)) * .5; p.xz += S * tail * .012 * (.5 + .5 * sin(uTime * .8));`,
    };
    VERT.catd = VERT.cat;
    // 阴天：阳光照出来的亮斑收下去，暖色淡一些，整体暗一点；打闪时屋里跟着亮一下
    const OVERCAST = `float lum = dot(c, vec3(.2126, .7152, .0722)); c *= mix(1., mix(.86, .60, smoothstep(.22, .85, lum)), uShade); c = mix(c, dot(c, vec3(.2126, .7152, .0722)) * vec3(.94, 1., 1.08), .24 * uShade); c *= 1. + uFlash * vec3(.35, .42, .55);`;
    // 纱帘不从厚帘、花盆里穿出来：算出每个点前面还有多少空，只准飘这么多
    function hangSheer(mesh) {
      if (!mesh.sheer) return;
      const drape = mesh.curtain?.geometry.attributes.position, wins = info.windows || [info.window], solid = [];
      for (const [name, m] of Object.entries(mesh)) if (!['curtain', 'sheer', 'sky', 'cat', 'glass'].includes(name) && m.geometry?.attributes.position) solid.push(m.geometry.attributes.position);
      for (const [cx, cy, back, ww, wh] of wins) {
        const low = cy - wh / 2, near = (x, y, z) => Math.abs(x - cx) < ww / 2 + .5 && z > back - .02 && z < back + .45 && y > low - .06 && y < cy + wh / 2 + .2;
        const g = mesh.sheer.geometry, p = g.attributes.position, free = g.attributes.aFree || new THREE.BufferAttribute(new Float32Array(p.count * 2).fill(1), 2), block = [];
        for (const a of [...solid, ...(drape ? [drape] : [])]) for (let i = 0; i < a.count; i++) { const x = a.getX(i), y = a.getY(i), z = a.getZ(i); if (near(x, y, z) && y > low + .004 && (a === drape || z > back + .004)) block.push([x, y, z, a === drape]); }
        // 按格子收一遍，不用每个点都和所有东西比
        const cell = .05, grid = new Map();
        for (const b of block) { const k = Math.floor(b[0] / cell) + ',' + Math.floor(b[1] / cell); const o = grid.get(k) || [9, 9]; const j = b[3] ? 1 : 0; o[j] = Math.min(o[j], b[2]); grid.set(k, o); }
        for (let i = 0; i < p.count; i++) {
          const x = p.getX(i), y = p.getY(i), z = p.getZ(i), gx = Math.floor(x / cell), gy = Math.floor(y / cell);
          if (Math.abs(x - cx) > ww / 2 + .2) continue;
          let room = .16, cover = 0;
          for (let a = -7; a <= 7; a++) for (let b = -2; b <= 2; b++) {
            const o = grid.get((gx + a) + ',' + (gy + b)); if (!o) continue;
            const away = Math.hypot(Math.max(0, Math.abs(a) - 1), Math.max(0, Math.abs(b) - 1)) * cell;
            if (o[1] < 9) { cover = Math.max(cover, 1 - Math.min(1, away / .15)); room = Math.min(room, o[1] - z - .012 + away * .45); }
            if (o[0] < 9) room = Math.min(room, o[0] - z - .008 + away * .45);
          }
          if (y > cy + wh / 2) room = Math.max(room, back + .003 - z);          // 窗框上面是墙，不能退进去
          free.setXY(i, room, cover * cover * (3 - 2 * cover));
        }
        g.setAttribute('aFree', free);
      }
    }

    const CAT_UNIFORMS = 'uniform float uTime, uTop, uPet, uWag, uTwitch; uniform vec3 uCat; uniform vec2 uHead;';
    const catUniforms = () => ({uCat: {value: new THREE.Vector3(...(info?.cat || [0, 0, 0]).slice(0, 3))}, uHead: {value: new THREE.Vector2(Math.sin(info?.cat?.[3] || 0), Math.cos(info?.cat?.[3] || 0))}});

    // ---- 猫毛：在身体外面一层层往外长，越往外越稀；顺着毛的方向倒，手压着的地方伏下去 ----
    const FUR_LAYERS = 14;
    function buildFur(body, base) {
      const src = body.geometry, pos = src.attributes.position, n = pos.count, acc = new Map(), key = i => `${Math.round(pos.getX(i) * 2e4)},${Math.round(pos.getY(i) * 2e4)},${Math.round(pos.getZ(i) * 2e4)}`;
      // 贴图接缝把顶点拆成了几份：按位置合起来算法线，毛才不会在接缝处裂开
      const a = new THREE.Vector3(), b = new THREE.Vector3(), c = new THREE.Vector3(), index = src.index.array;
      const keys = Array.from({length: n}, (_, i) => key(i)); for (const k of keys) if (!acc.has(k)) acc.set(k, new THREE.Vector3());
      for (let i = 0; i < index.length; i += 3) {
        const [x, y, z] = [index[i], index[i + 1], index[i + 2]]; a.fromBufferAttribute(pos, x); b.fromBufferAttribute(pos, y).sub(a); c.fromBufferAttribute(pos, z).sub(a); b.cross(c);
        for (const v of [x, y, z]) acc.get(keys[v]).add(b);
      }
      const normals = new Float32Array(n * 3); keys.forEach((k, i) => { a.copy(acc.get(k)).normalize(); a.toArray(normals, i * 3); });
      const g = keep(new THREE.InstancedBufferGeometry()); g.index = src.index; g.setAttribute('position', pos); g.setAttribute('uv', src.attributes.uv); g.setAttribute('aNormal', new THREE.BufferAttribute(normals, 3));
      g.setAttribute('aLayer', new THREE.InstancedBufferAttribute(new Float32Array(Array.from({length: FUR_LAYERS}, (_, i) => (i + 1) / FUR_LAYERS)), 1)); g.instanceCount = FUR_LAYERS;
      const m = keep(new THREE.ShaderMaterial({
        uniforms: {...shared, ...catUniforms(), mapA: base.uniforms.mapA, mapB: base.uniforms.mapB, uPalm: {value: new THREE.Vector3(0, 9, 0)}, uTips: {value: new THREE.Vector3(0, 9, 0)}},
        vertexShader: `${CAT_UNIFORMS} uniform vec3 uPalm, uTips; attribute vec3 aNormal; attribute float aLayer; varying vec2 vUv; varying vec3 vRoot; varying float vH, vLen;
          void main() { vUv = uv; ${VERT.cat}
            vec3 l = vec3(s, -f, q.y), nose = vec3(0., -.166, .070); float dn = distance(l, nose);
            float len = .0062 * mix(.22, 1., smoothstep(.014, .060, dn));                               // 脸上短
            len *= mix(1., .42, smoothstep(-.085, -.115, l.y) * smoothstep(.040, .030, l.z));            // 爪子
            len *= mix(1., .40, smoothstep(.116, .130, l.z) * smoothstep(-.055, -.070, l.y));            // 耳朵
            len *= smoothstep(.001, .010, l.z);
            vec3 hand = uTips - uPalm; float t = clamp(dot(p - uPalm, hand) / max(dot(hand, hand), 1e-5), -.5, 1.2); len *= mix(.16, 1., smoothstep(.026, .060, distance(p, uPalm + hand * t)));
            vec3 comb = normalize(mix(l - nose, vec3(0., 1., -.30), smoothstep(.05, .11, dn))); comb = vec3(comb.x * S.x - comb.y * F.x, comb.z, comb.x * S.y - comb.y * F.y);
            comb -= aNormal * dot(comb, aNormal); vRoot = position; vH = aLayer; vLen = len;
            p += (aNormal * (aLayer * .80) + comb * (aLayer * aLayer * .85)) * len;
            gl_Position = projectionMatrix * modelViewMatrix * vec4(p, 1.); }`,
        fragmentShader: `uniform sampler2D mapA, mapB; uniform float uMix, uCatGlow, uShade, uFlash; varying vec2 vUv; varying vec3 vRoot; varying float vH, vLen;
          float hash(vec3 p) { p = fract(p * .3183099 + .1); p *= 17.; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
          float strand(vec3 p) { vec3 c = floor(p), d = fract(p) - .5 - .5 * (vec3(hash(c), hash(c + 7.1), hash(c + 13.7)) - .5); return (.35 + .65 * hash(c + 3.3)) * (1. - smoothstep(.10, .62, length(d))); }
          void main() {
            float k = max(strand(vRoot * 430.), .86 * strand(vRoot * 610. + 3.7)); float w = .10 + .5 * fwidth(k);
            float a = smoothstep(vH * .86 - w, vH * .86 + w, k) * (1. - vH * .35) * smoothstep(.0003, .0012, vLen);
            if (a < .03) discard;
            vec3 c = mix(texture2D(mapA, vUv).rgb, texture2D(mapB, vUv).rgb, uMix); c *= (.84 + .28 * vH + .07 * (k - .5)) * (1. + .16 * uCatGlow); ${OVERCAST}
            gl_FragColor = vec4(c, a);
          #include <colorspace_fragment>
          }`, transparent: true, depthWrite: false, toneMapped: false,
      }));
      const o = new THREE.Mesh(g, m); o.frustumCulled = false; o.renderOrder = 1; return o;
    }
    function bakedMaterial(kind, extra = {}) {
      return keep(new THREE.ShaderMaterial({
        uniforms: {...shared, mapA: {value: null}, mapB: {value: null}, ...catUniforms(), uAlpha: {value: 1}},
        vertexShader: `${CAT_UNIFORMS} varying vec2 vUv; varying vec3 vP;
          void main() { vUv = uv; ${VERT[kind] || VERT.plain} vP = p; gl_Position = projectionMatrix * modelViewMatrix * vec4(p, 1.); }`,
        // uFire：壁炉、灶火一跳一跳的光，离火越近跳得越明显
        fragmentShader: `uniform sampler2D mapA, mapB; uniform float uMix, uAlpha, uShade, uFlash; uniform vec4 uFire; varying vec2 vUv; varying vec3 vP;
          void main() { vec3 c = mix(texture2D(mapA, vUv).rgb, texture2D(mapB, vUv).rgb, uMix); vec3 d = vP - uFire.xyz; c *= 1. + uFire.w * vec3(1., .78, .5) * exp(-dot(d, d) * .55); ${OVERCAST} gl_FragColor = vec4(c, uAlpha);
          #include <colorspace_fragment>
          }`,
        toneMapped: false, ...extra,
      }));
    }

    const texLoader = new THREE.TextureLoader();
    const texture = (url, flipY = false) => new Promise((resolve, reject) => texLoader.load(url, t => {
      t.flipY = flipY; t.colorSpace = THREE.SRGBColorSpace; t.anisotropy = 4; t.needsUpdate = true;
      // 换成显卡压缩格式；用不了的话拿回来的还是原来那张
      if (!squeezer) return resolve(t);
      squeezer.squeeze(t).then(made => { if (made !== t) squeezer.release(t); resolve(made); });
    }, undefined, () => reject(new Error('贴图加载失败 ' + url))));
    async function loadSet(name, base, list_ = groups) {
      if (sets[name]) return sets[name];
      const names = [...list_, 'sky'];
      const list = await Promise.all(names.map(g => texture(`${base}/${g}_${name}.webp`)));
      const set = Object.fromEntries(names.map((g, i) => [g, list[i]]));
      set.sky.wrapS = set.sky.wrapT = THREE.MirroredRepeatWrapping; set.sky.needsUpdate = true;
      return set;
    }
    // 窗外那张画只比窗户大一圈，贴着窗边斜看会看到它的边。往四周再接一圈（画面镜像着接下去），中间那块原样不动
    function widenSky(geometry, times = 2.4) {
      for (const name of ['position', 'uv']) {
        const a = geometry.attributes[name], n = a.count;
        for (let axis = 0; axis < 2; axis++) {
          let middle = 0;
          for (let i = 0; i < n; i++) middle += a.getComponent(i, axis) / n;
          for (let i = 0; i < n; i++) a.setComponent(i, axis, middle + (a.getComponent(i, axis) - middle) * times);
        }
        a.needsUpdate = true;
      }
      geometry.computeBoundingSphere(); geometry.computeBoundingBox();
    }
    function dropSet(name) {
      for (const t of Object.values(sets[name] || {})) t.dispose();
      delete sets[name];
    }

    // ---- 发光的小东西 ----
    const glowTexture = (() => {
      let t = null;
      return () => {
        if (t) return t;
        const c = document.createElement('canvas'); c.width = c.height = 64;
        const x = c.getContext('2d'), g = x.createRadialGradient(32, 32, 0, 32, 32, 32);
        g.addColorStop(0, 'rgba(255,255,255,1)'); g.addColorStop(.18, 'rgba(255,255,255,.55)'); g.addColorStop(.5, 'rgba(255,255,255,.13)'); g.addColorStop(1, 'rgba(255,255,255,0)');
        x.fillStyle = g; x.fillRect(0, 0, 64, 64);
        return t = new THREE.CanvasTexture(c);
      };
    })();
    // 一组发光点：size 是世界尺寸，按距离换算成像素
    function points(positions, sizes, frag, vert = '', uniforms = {}, tints = null) {
      const g = keep(new THREE.BufferGeometry());
      g.setAttribute('position', new THREE.Float32BufferAttribute(positions.flat(), 3));
      g.setAttribute('aSize', new THREE.Float32BufferAttribute(sizes, 1));
      g.setAttribute('aSeed', new THREE.Float32BufferAttribute(sizes.map((_, i) => (i * .61803) % 1), 1));
      g.setAttribute('aTint', new THREE.Float32BufferAttribute(sizes.flatMap((_, i) => tints?.[i] || [1, 1, 1]), 3));
      const m = keep(new THREE.ShaderMaterial({
        uniforms: {uTime: time, map: {value: glowTexture()}, uPx: {value: 1}, uColor: {value: new THREE.Color()}, uPower: {value: 1}, ...uniforms},
        vertexShader: `attribute float aSize, aSeed; attribute vec3 aTint; uniform float uTime, uPx; varying float vK; varying vec3 vTint; void main() { vec3 p = position; float k = 1.; ${vert}
          vK = k; vTint = aTint; vec4 mv = modelViewMatrix * vec4(p, 1.); gl_Position = projectionMatrix * mv; gl_PointSize = aSize * uPx / -mv.z; }`,
        fragmentShader: `uniform sampler2D map; uniform vec3 uColor; uniform float uPower; varying float vK; varying vec3 vTint; void main() { float a = texture2D(map, gl_PointCoord).a; ${frag}
          #include <colorspace_fragment>
          }`,
        transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, toneMapped: false,
      }));
      const o = new THREE.Points(g, m); o.frustumCulled = false; o.renderOrder = 5;
      return o;
    }

    const weather = Weather.create(THREE, {time, mix: mixK, points, keep}); let outside = 'clear', festival = '';

    // ---- 会拿起来的东西：会动，不能烘光影，用一套简单的明暗，颜色跟着时段走 ----
    // 颜色来自材质色，或者网格上每个点自己的颜色（房间文件里带来的道具）
    function shaded(color, painted = false) {
      return keep(new THREE.ShaderMaterial({
        uniforms: {uBase: {value: new THREE.Color(color)}, uLit: {value: new THREE.Color(1, 1, 1)}, uShade: {value: new THREE.Color(.6, .6, .65)}, uDir: {value: new THREE.Vector3(-.5, .7, .5)}},
        vertexShader: `${painted ? 'attribute vec4 color;' : ''} varying vec3 vN, vV; varying vec4 vC; void main() { vN = normalize(mat3(modelMatrix) * normal); vC = ${painted ? 'vec4(color.rgb, uv.x)' : 'vec4(1., 1., 1., 0.)'}; vec4 w = modelMatrix * vec4(position, 1.); vV = cameraPosition - w.xyz; gl_Position = projectionMatrix * viewMatrix * w; }`,
        // vC.a（网格里存在 uv.x 上）：有多亮滑（瓷器、金属有一道高光，布和纸没有）；接近 1 是自己发光的（手机屏幕）
        fragmentShader: `uniform vec3 uBase, uLit, uShade, uDir; varying vec3 vN, vV; varying vec4 vC; void main() { vec3 n = normalize(vN) * (gl_FrontFacing ? 1. : -1.), d = normalize(uDir); float l = smoothstep(-.35, .85, dot(n, d));
          float glow = step(.9, vC.a), s = pow(max(dot(n, normalize(d + normalize(vV))), 0.), 60.) * vC.a * (1. - glow); gl_FragColor = vec4(uBase * vC.rgb * mix(mix(uShade, uLit, l), vec3(1.), glow) + uLit * s * .55, 1.);
          #include <colorspace_fragment>
          }`, side: painted ? THREE.DoubleSide : THREE.FrontSide, toneMapped: false,
      }));
    }
    // 小熊饼干：咬一口少一只耳朵（连着一点头），缺口像牙印一样是几个小圆弧；切面是饼干芯的颜色
    function bitable(m) {
      m.uniforms.uBite = {value: 0};
      m.vertexShader = m.vertexShader.replace('varying vec3 vN, vV;', 'varying vec3 vN, vV, vL;').replace('void main() {', 'void main() { vL = position;');
      m.fragmentShader = m.fragmentShader.replace('varying vec3 vN, vV;', 'uniform float uBite; varying vec3 vN, vV, vL; float nib(float s) { vec2 p = vec2(vL.x * s, -vL.z); return min(min(distance(p, vec2(.0205, .0215)) - .0125, distance(p, vec2(.0095, .0215)) - .0062), distance(p, vec2(.0225, .0100)) - .0060); }')
        .replace('void main() {', 'void main() { if ((uBite > .5 && nib(1.) < 0.) || (uBite > 1.5 && nib(-1.) < 0.)) discard;')
        .replace('vec4(uBase * vC.rgb *', 'vec4((!gl_FrontFacing && ((uBite > .5 && nib(1.) < .005) || (uBite > 1.5 && nib(-1.) < .005)) ? vec3(.86, .66, .38) : uBase * vC.rgb) *');
      return m;
    }
    // 道具的网格不带法线（省体积），在这里补算：圆弧面光滑过渡，折角大于 42° 的棱保持锐利
    function creased(geometry) {
      const g = geometry.index ? geometry.toNonIndexed() : geometry, p = g.attributes.position, n = p.count, out = new Float32Array(n * 3), faces = [], at = new Map();
      const a = new THREE.Vector3(), b = new THREE.Vector3(), c = new THREE.Vector3();
      const key = i => [p.getX(i), p.getY(i), p.getZ(i)].map(v => Math.round(v * 1e5)).join();
      for (let i = 0; i < n; i += 3) {
        a.fromBufferAttribute(p, i); b.fromBufferAttribute(p, i + 1).sub(a); c.fromBufferAttribute(p, i + 2).sub(a); b.cross(c);
        const f = {area: b.clone(), dir: b.clone().normalize()}; faces.push(f);
        for (let k = 0; k < 3; k++) { const id = key(i + k); if (!at.has(id)) at.set(id, []); at.get(id).push(f); }
      }
      for (let i = 0; i < n; i++) {
        const own = faces[Math.floor(i / 3)].dir; a.set(0, 0, 0);
        for (const f of at.get(key(i))) if (f.dir.dot(own) > .743) a.add(f.area);
        a.normalize(); out.set([a.x, a.y, a.z], i * 3);
      }
      g.setAttribute('normal', new THREE.BufferAttribute(out, 3));
      return g;
    }
    // 玻璃：正对着看几乎透明，越到边缘越亮；网格上点的颜色是玻璃的颜色，a 是有多实
    function glassy() {
      return keep(new THREE.ShaderMaterial({
        uniforms: {uBase: {value: new THREE.Color(1, 1, 1)}, uLit: {value: new THREE.Color(1, 1, 1)}, uShade: {value: new THREE.Color(.6, .6, .65)}, uDir: {value: new THREE.Vector3(-.5, .7, .5)}},
        vertexShader: 'attribute vec4 color; varying vec3 vN, vV; varying vec4 vC; void main() { vN = normalize(mat3(modelMatrix) * normal); vC = vec4(color.rgb, uv.x); vec4 w = modelMatrix * vec4(position, 1.); vV = cameraPosition - w.xyz; gl_Position = projectionMatrix * viewMatrix * w; }',
        fragmentShader: `uniform vec3 uLit, uShade, uDir; varying vec3 vN, vV; varying vec4 vC; void main() { vec3 n = normalize(vN), v = normalize(vV); if (dot(n, v) < 0.) n = -n; float rim = pow(1. - max(dot(n, v), 0.), 2.4);
          float s = pow(max(dot(n, normalize(normalize(uDir) + v)), 0.), 90.); vec3 light = mix(uShade, uLit, .7); gl_FragColor = vec4(vC.rgb * light + uLit * (s * .9 + rim * .25), clamp(vC.a + rim * .55 + s, 0., 1.));
          #include <colorspace_fragment>
          }`, side: THREE.DoubleSide, transparent: true, depthWrite: false, toneMapped: false,
      }));
    }
    const decor = Decor.create(THREE, {time, points, keep, shaded});
    /** 苏晚那间的咖啡杯和笔是在这里画的；别的房间的道具都在各自的 room.glb 里（prop_名字、prop_名字_glass） */
    function builtInProps() {
      const lathe = (pts, m) => new THREE.Mesh(keep(new THREE.LatheGeometry(pts.map(p => new THREE.Vector2(...p)), 40)), m);
      const H = .112, paper = shaded(0xf6f1e6), sleeve = shaded(0x9c6b48), lid = shaded(0x4a3228), body = shaded(0x2f4f6b), metal = shaded(0xc8b27a);
      return {
        cup: [lathe([[0, 0], [.027, 0], [.0275, .002], [.0335, H - .010], [.0335, H - .008]], paper),
          lathe([[.0296, .028], [.0304, .029], [.0328, .073], [.0320, .074]], sleeve),
          lathe([[.0338, H - .012], [.0362, H - .011], [.0364, H - .005], [.0345, H - .004], [.0335, H + .001], [.0318, H + .001], [.0312, H - .003], [0, H - .003]], lid)],
        pen: [lathe([[0, 0], [.0008, .0005], [.0032, .013]], metal), lathe([[.0034, .013], [.0040, .018], [.0040, .118], [.0036, .124], [0, .125]], body), lathe([[.0043, .078], [.0043, .083]], metal)],
      };
    }
    /**
     * 正在翻的那一页。两面直接用桌上那本书左右两页的贴图，所以平躺时和底下的书一模一样，翻起来才画。
     * [x, 桌面高度, z] 是书脊中点，w、d 是页宽和页长
     */
    function turningPage(art, [x, , z], w, d) {
      const at = art.geometry.attributes.position, uv = art.geometry.attributes.uv, NX = 20, NZ = 6, low = info.desk + .004, top = info.desk + .018;
      // 左右两页在贴图里的位置：从书的网格上找三个角，反推整页。书脊那一小条在贴图里是另外一块，不算它
      const fit = side => {
        const on = []; for (let i = 0; i < at.count; i++) { const u = (at.getX(i) - x) * side / w, v = (at.getZ(i) - z) / d + .5; if (u > .1 && u < 1.01 && v > -.01 && v < 1.01 && at.getY(i) > low && at.getY(i) < top) on.push([u, v, uv.getX(i), uv.getY(i)]); }
        if (on.length < 4) return null;
        const near = (u, v) => on.reduce((a, b) => (b[0] - u) ** 2 + (b[1] - v) ** 2 < (a[0] - u) ** 2 + (a[1] - v) ** 2 ? b : a), o = near(.1, 0), a = near(1, 0), b = near(.1, 1);
        return (u, v) => { const s = (Math.max(.065, u) - o[0]) / (a[0] - o[0]); return [2, 3].map(k => o[k] + (a[k] - o[k]) * s + (b[k] - o[k]) * v); };
      };
      const right = fit(-1), left = fit(1); if (!right || !left) return null;
      const g = keep(new THREE.BufferGeometry()), n = (NX + 1) * (NZ + 1), front = [], back = [], index = [];
      for (let i = 0; i <= NX; i++) for (let j = 0; j <= NZ; j++) { front.push(...right(i / NX, j / NZ)); back.push(...left(i / NX, j / NZ)); if (i < NX && j < NZ) { const k = i * (NZ + 1) + j; index.push(k, k + NZ + 1, k + 1, k + 1, k + NZ + 1, k + NZ + 2); } }
      g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(n * 3), 3)); g.setAttribute('normal', new THREE.BufferAttribute(new Float32Array(n * 3), 3));
      g.setAttribute('uv', new THREE.Float32BufferAttribute(front, 2)); g.setAttribute('aBack', new THREE.Float32BufferAttribute(back, 2)); g.setIndex(index);
      const m = keep(new THREE.ShaderMaterial({uniforms: {...mats.art.uniforms, uBase: {value: new THREE.Color(1, 1, 1)}}, side: THREE.DoubleSide, toneMapped: false,
        vertexShader: 'attribute vec2 aBack; varying vec2 vUv, vBack; varying vec3 vN; void main() { vUv = uv; vBack = aBack; vN = normal; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }',
        fragmentShader: `uniform sampler2D mapA, mapB; uniform float uMix, uShade, uFlash; uniform vec3 uBase; varying vec2 vUv, vBack; varying vec3 vN; void main() { bool up = vN.y * (gl_FrontFacing ? 1. : -1.) > 0.; vec2 q = gl_FrontFacing ? vUv : vBack;
          vec3 c = mix(texture2D(mapA, q).rgb, texture2D(mapB, q).rgb, uMix) * uBase * mix(up ? .80 : .66, 1., smoothstep(0., .9, up ? abs(vN.y) : 0.)); ${OVERCAST} gl_FragColor = vec4(c, 1.);
          #include <colorspace_fragment>
          }`}));
      const mesh = new THREE.Mesh(g, m); mesh.frustumCulled = false;
      const pos = g.attributes.position; let now = '';
      const turn = (p, bend = 0, skew = 0) => {
        const key = [p, bend, skew].map(v => v.toFixed(4)).join(); mesh.visible = p > .002 && p < .998; if (!mesh.visible || key === now) return; now = key;
        for (let i = 0; i <= NX; i++) for (let j = 0; j <= NZ; j++) { const v = .5 - j / NZ, [px, py] = pageCurve(p, i / NX, w, bend, skew, v); pos.setXYZ(i * (NZ + 1) + j, px, pageRise(0) + .0008 + py, -v * d); }
        pos.needsUpdate = true; g.computeVertexNormals();
      };
      turn(0); return {mesh, turn};
    }

    // 一缕热气：从 at 往上飘
    const STEAM = ['gl_FragColor = vec4(uColor, a * vK * uPower);',
      'float a = fract(uTime * .16 + aSeed); p += vec3(.012 * sin(uTime * .9 + aSeed * 20. + a * 4.) * a * 1.6, a * .15, .008 * cos(uTime * .7 + aSeed * 9.) * a) * uGrow; k = sin(a * 3.14159) * (1. - a * .4);'];
    const steamAt = (at, grow = 1) => points(Array.from({length: 7}, () => at), Array.from({length: 7}, (_, i) => (.05 + .012 * (i % 3)) * grow), STEAM[0], STEAM[1].replace('uGrow', grow.toFixed(2)));

    // 软影子：东西底下、两只手底下
    function softShadow(y) {
      const m = keep(new THREE.ShaderMaterial({uniforms: {map: {value: glowTexture()}, uA: {value: 0}}, vertexShader: 'varying vec2 vUv; void main() { vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }',
        fragmentShader: 'uniform sampler2D map; uniform float uA; varying vec2 vUv; void main() { float a = smoothstep(0., .8, texture2D(map, vUv).a); gl_FragColor = vec4(.10, .05, .03, a * uA); }', transparent: true, depthWrite: false, toneMapped: false}));
      const o = new THREE.Mesh(keep(new THREE.PlaneGeometry(1, 1)), m); o.rotation.x = -Math.PI / 2; o.position.y = y + .0012; o.renderOrder = 1; return o;
    }
    /** 过节布置：只在这个节日的东西和现在摆着的不一样时重摆 */
    function decorate() {
      const lit = []; decor.build(group, festival, {windows: info.windows || [info.window], desk: info.desk, spots: info.decor, blob: softShadow, steam: steamAt, lit}); applyTint();
    }

    function buildProps(meshes) {
      const specs = motion.specs || {cup: {shadow: .13, hot: .116}, pen: {}}, tracks = propTracks(motion), builtIn = motion.props && !motion.builtin ? {} : builtInProps();
      const blob = () => softShadow(info.desk);
      const lit = [], list = [];
      for (const [name, track] of Object.entries(tracks)) {
        const node = new THREE.Group(), spec = specs[name] || {};
        for (const part of builtIn[name] || []) { node.add(part); lit.push(part.material); }
        const page = spec.page && meshes.art ? turningPage(meshes.art, track.rest, ...spec.page) : null;          // 书页：弯着翻，不用房间文件里那块硬板
        if (page) node.add(page.mesh);
        for (const [suffix, make] of page ? [] : [['', () => shaded(0xffffff, true)], ['_glass', glassy]]) {
          const mesh = meshes['prop_' + name + suffix];
          if (mesh) { mesh.geometry = keep(creased(mesh.geometry)); mesh.material = make(); mesh.frustumCulled = false; if (suffix) mesh.renderOrder = 2; lit.push(mesh.material); node.add(mesh); }
        }
        const bitten = name === 'cookie' && node.children[0] ? bitable(node.children[0].material) : null;
        // 点它她就去做：哪几段动作里拿的是它。盒子是它自己坐标里的，跟着它一起动
        const box = new THREE.Box3(); node.updateMatrixWorld(true); for (const part of node.children) { part.geometry.computeBoundingBox(); box.union(part.geometry.boundingBox.clone().applyMatrix4(part.matrix)); }
        const prop = {name, node, page, box, clips: Object.keys(track.clips), hover: 0, paint: node.children.map(c => c.material), bitten, track, rest: track.rest, shadow: spec.shadow ? blob() : null, spread: spec.shadow || 0, steam: spec.hot ? steamAt([0, 0, 0]) : null, hot: spec.hot || 0, pose: null, from: null};
        group.add(node); if (prop.shadow) group.add(prop.shadow); if (prop.steam) group.add(prop.steam);
        list.push(prop);
      }
      const hands = {left: blob(), right: blob()}; group.add(hands.left, hands.right);
      const steams = (info.steams || []).map(([x, y, z, grow]) => steamAt([x, y, z], grow || 1)); for (const o of steams) group.add(o);
      return {list, hands, lit, steam: [...list.map(p => p.steam).filter(Boolean), ...steams], v: new THREE.Vector3()};
    }

    // ---- 炉火：几层往上窜的火舌，边上窄、顶上散 ----
    function buildFire([x, y, z, w, h]) {
      const m = keep(new THREE.ShaderMaterial({uniforms: {uTime: time, uColor: {value: new THREE.Color()}, uPower: {value: 0}}, transparent: true, depthWrite: false, side: THREE.DoubleSide, blending: THREE.AdditiveBlending, toneMapped: false,
        vertexShader: 'varying vec2 vUv; void main() { vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }',
        fragmentShader: `uniform float uTime, uPower; uniform vec3 uColor; varying vec2 vUv;
          float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
          float noise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(hash(i), hash(i + vec2(1., 0.)), f.x), mix(hash(i + vec2(0., 1.)), hash(i + 1.), f.x), f.y); }
          void main() { vec2 q = vec2((vUv.x - .5) * 2., vUv.y); float t = uTime * 1.5, heat = 0.;
            for (int i = 0; i < 3; i++) { float f = float(i); vec2 c = q; c.x -= (f - 1.) * .42; c.x += (noise(vec2(c.x * 2. + f * 7., q.y * 2.4 - t * (1. + f * .13))) - .5) * .75 * q.y; float top = .62 + .34 * noise(vec2(f * 9., t * .8)); float body = 1. - smoothstep(0., .40 * (1. - q.y / top) + .02, abs(c.x)); body *= smoothstep(top, top * .25, q.y) * smoothstep(0., .05, q.y); heat += body * (.55 + .6 * noise(vec2(c.x * 5., q.y * 4. - t * 2.2))); }
            heat = clamp(heat, 0., 1.4); vec3 c = mix(uColor * vec3(.9, .28, .08), uColor * vec3(1., .72, .30), smoothstep(.15, .7, heat)); c = mix(c, vec3(1., .93, .72), smoothstep(.75, 1.3, heat)); gl_FragColor = vec4(c, clamp(heat * 1.2, 0., 1.) * uPower);
          #include <colorspace_fragment>
          }`}));
      const o = new THREE.Mesh(keep(new THREE.PlaneGeometry(w, h)), m); o.position.set(x, y + h / 2, z); o.renderOrder = 4; return o;
    }

    function clear() {
      group.traverse(o => { if (o.geometry && !disposables.includes(o.geometry)) o.geometry.dispose(); });
      group.clear(); weather.forget(); decor.clear(); shared.uFire.value.w = 0; lastClip = null; carry = 0;
      for (const name of Object.keys(sets)) dropSet(name);
      for (const d of disposables.splice(0)) d.dispose();
      for (const k of Object.keys(mats)) delete mats[k];
      asleep = false; props = null; fur = null; catBox = null; hovered = null; info = null; motion = null; id = null; mode = null; group.visible = false;
    }

    /** 加载一个房间。换成别的房间时旧的先放掉显存。返回是否加载成功（被后一次请求顶掉时返回 false）。 */
    async function open(nextId, base, nextMode) {
      const seq = ++request;
      nextMode = resolveMode(nextMode);
      const [sceneInfo, sceneMotion, glb] = await Promise.all([load(base + '/scene.json', 'json'), load(base + '/motion.json', 'json'), load(base + '/room.glb', 'arrayBuffer')]);
      const gltf = await new GLTFLoader().parseAsync(glb, base + '/');
      const saved = sets; sets = {};
      let first;
      const nextGroups = sceneInfo.groups ? GROUPS.filter(g => sceneInfo.groups.includes(g)) : GROUPS;
      try { first = await loadSet(nextMode, base, nextGroups); } finally { sets = saved; }
      if (seq !== request) { for (const t of Object.values(first)) t.dispose(); return false; }
      clear();
      request = seq; groups = nextGroups; info = sceneInfo; shared.uTop.value = info.curtainTop || 2.39; motion = sceneMotion; id = nextId; mode = nextMode; sets = {[nextMode]: first};
      info.base = base;
      const mesh = {};
      gltf.scene.traverse(o => { if (o.isMesh) mesh[(o.name || o.parent?.name || '').replace(/^room_/, '')] = o; });
      for (const g of groups) {
        const m = mats[g] = bakedMaterial(g, g === 'curtain' || g === 'art' ? {side: THREE.DoubleSide} : g === 'art' ? {} : {});
        if (mesh[g]) { mesh[g].material = m; mesh[g].frustumCulled = false; group.add(mesh[g]); }
      }
      hangSheer(mesh);
      fur = mesh.cat ? buildFur(mesh.cat, mats.cat) : null;
      if (mesh.cat) { mesh.cat.geometry.computeBoundingBox(); catBox = mesh.cat.geometry.boundingBox.clone(); catBox.getSize(ray.hit); catBox.expandByVector(ray.hit.multiplyScalar(-.08)); }
      if (fur) group.add(fur);
      mats.sky = weather.skyMaterial();
      if (mesh.sky) { mesh.sky.material = mats.sky; widenSky(mesh.sky.geometry); group.add(mesh.sky); }
      // 地板下面垫一层深色，板缝里不漏白
      // 地板缝下面垫一块深色，只垫到后墙：再往外，落地窗下面会露出一条黑边
      const underBack = info.windows?.length ? info.windows[0][2] - .1 : -4.5;
      const under = new THREE.Mesh(keep(new THREE.PlaneGeometry(9, 4.5 - underBack)), keep(new THREE.MeshBasicMaterial({color: 0x22140c, toneMapped: false}))); under.rotation.x = -Math.PI / 2; under.position.set(0, -.012, (4.5 + underBack) / 2); group.add(under);
      // round：大的灯罩边上暗一点点，不然是一片平的亮色
      const flat = (kind, round) => keep(new THREE.ShaderMaterial({uniforms: {...shared, uColor: {value: new THREE.Color()}, uAlpha: {value: 1}, ...catUniforms()}, side: THREE.DoubleSide, toneMapped: false,
        vertexShader: `${CAT_UNIFORMS} ${kind === 'sheer' ? 'attribute vec2 aFree;' : ''} varying vec3 vP, vN; varying vec2 vUv; void main() { vUv = uv; vN = normalMatrix * normal; ${VERT[kind]} vP = p; gl_Position = projectionMatrix * modelViewMatrix * vec4(p, 1.); }`,
        fragmentShader: `uniform vec3 uColor; uniform float uAlpha; varying vec3 vP, vN; varying vec2 vUv; void main() { gl_FragColor = vec4(uColor${round ? ' * mix(vec3(.80, .66, .52), vec3(1.), smoothstep(.0, .75, abs(normalize(vN).z)))' : ''}${kind === 'sheer' ? ' * (.88 + .12 * sin(vUv.x * 50.))' : ''}, uAlpha);
          #include <colorspace_fragment>
          }`}));
      for (const [name, kind] of [['bulbs', 'plain'], ['lampbulb', 'plain'], ['oven', 'plain'], ['sheer', 'sheer']]) {
        const round = name === 'lampbulb' && !!info.groups && !!mesh[name]; if (round) mesh[name].geometry.computeVertexNormals();
        const m = mats[name] = flat(kind, round);
        m.transparent = false;
        if (name === 'sheer') { m.transparent = true; m.depthWrite = false; }
        if (mesh[name]) { mesh[name].material = m; mesh[name].frustumCulled = false; mesh[name].renderOrder = name === 'sheer' ? 3 : 0; group.add(mesh[name]); }
      }
      mats.glow = null;
      // 灯泡外面的光晕。bulbs 每项 [x, y, z] 或 [x, y, z, 光晕大小, '#颜色']
      const tintOf = hex => { if (!hex) return null; const c = new THREE.Color(hex); return [c.r, c.g, c.b]; };
      const lampAt = info.lamps || [info.lamp];
      const bulbs = points((info.bulbs.length ? info.bulbs : [[0, -9, 0]]).map(b => b.slice(0, 3)), info.bulbs.length ? info.bulbs.map(b => b[3] || .16) : [0], 'gl_FragColor = vec4(uColor * vTint, a * vK * uPower);', 'k = .78 + .22 * sin(uTime * (.7 + aSeed) + aSeed * 40.);', {}, info.bulbs.map(b => tintOf(b[4])));
      const lamp = points(lampAt.map(l => l.slice(0, 3)), lampAt.map(l => l[3] || .62), 'gl_FragColor = vec4(uColor, a * a * uPower);');
      const wins = info.windows || [info.window], [wx, wy, wz, ww, wh] = wins[0];
      const rnd = i => { const s = Math.sin(i * 127.1 + 11.7) * 43758.5453; return s - Math.floor(s); };
      const dustAt = Array.from({length: 70}, (_, i) => [wx + ww * (rnd(i) - .3) * 1.7, .75 + rnd(i + 99) * 1.35, wz + .25 + rnd(i + 199) * 2.1]);
      const dust = points(dustAt, dustAt.map((_, i) => .006 + .008 * rnd(i + 299)), 'gl_FragColor = vec4(uColor, a * vK * uPower);',
        'p += vec3(.10 * sin(uTime * .11 + aSeed * 30.), .08 * sin(uTime * .09 + aSeed * 17.), .10 * cos(uTime * .10 + aSeed * 23.)); k = .35 + .65 * pow(.5 + .5 * sin(uTime * .5 + aSeed * 50.), 2.);');
      // 从窗户斜着照进来的光柱：几片很淡的光
      const shaftMat = keep(new THREE.ShaderMaterial({uniforms: {uTime: time, uColor: {value: new THREE.Color()}, uPower: {value: 0}}, transparent: true, depthWrite: false, side: THREE.DoubleSide, blending: THREE.AdditiveBlending, toneMapped: false,
        vertexShader: 'varying vec2 vUv; void main() { vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }',
        fragmentShader: `uniform float uTime, uPower; uniform vec3 uColor; varying vec2 vUv; void main() { float e = smoothstep(0., .22, vUv.x) * smoothstep(1., .78, vUv.x); float l = pow(1. - vUv.y, 1.6) * smoothstep(0., .06, vUv.y);
          float s = .75 + .25 * sin(vUv.x * 21. + uTime * .13); gl_FragColor = vec4(uColor, e * l * s * uPower);
          #include <colorspace_fragment>
          }`}));
      const shafts = new THREE.Group();
      for (const [wx, wy, wz, ww, wh] of wins) for (const k of [-1, 1]) {
        const x0 = wx + k * ww / 4, half = ww / 4 * .86, d = info.sun || [.42, -.72, 1], len = 1.9;
        for (const y of [wy + wh * .30, wy - wh * .12]) {
          const g = keep(new THREE.BufferGeometry()); const a = [x0 - half, y, wz + .02], b = [x0 + half, y, wz + .02], to = p => [p[0] + d[0] * len, p[1] + d[1] * len, p[2] + d[2] * len];
          g.setAttribute('position', new THREE.Float32BufferAttribute([...a, ...b, ...to(b), ...to(a)], 3)); g.setAttribute('uv', new THREE.Float32BufferAttribute([0, 0, 1, 0, 1, 1, 0, 1], 2)); g.setIndex([0, 1, 2, 0, 2, 3]);
          const o = new THREE.Mesh(g, shaftMat); o.renderOrder = 4; shafts.add(o);
        }
      }
      group.add(bulbs, lamp, dust, shafts);
      Object.assign(mats, {bulbGlow: bulbs.material, lampGlow: lamp.material, dust: dust.material, shaft: shaftMat});
      if (info.fire) { const o = buildFire(info.fire); mats.fire = o.material; group.add(o); shared.uFire.value.set(info.fire[0], info.fire[1] + .2, info.fire[2], 0); }
      weather.build(group, wins, mesh.sky, mats.sky); weather.set(outside, true); weather.setHour(mode); shared.uShade.value = weather.shade;
      props = buildProps(mesh);
      for (const g of [...groups, 'sky']) { mats[g].uniforms.mapA.value = mats[g].uniforms.mapB.value = first[g]; }
      mixK.value = 0; fade = 1; tint = tintFrom = tintTo = flattenLook(info.looks[mode]); decorate();
      group.visible = true;
      return true;
    }

    // ---- 每个时段的零碎颜色（灯泡、光晕、杯子的明暗……）摊成一串数，好一起渐变 ----
    const LOOK = ['bulb', 'lampbulb', 'oven', 'sheer', 'glow', 'lampGlow', 'dust', 'shaft', 'steam', 'lit', 'shade', 'fire'], NONE = ['#ffffff', 0];
    function flattenLook(look) {
      const c = new THREE.Color(), out = [];
      for (const key of LOOK) { const [hex, power] = look[key] || NONE; c.set(hex); out.push(c.r, c.g, c.b, power); }
      out.push(...look.dir);
      return out;
    }
    function applyTint() {
      // 没太阳的时候：光柱和浮尘没有了，纱帘、道具受光也暗一点
      const sunless = weather.shade, less = {3: [1 - .30 * sunless, 1], 6: [1, 1 - .7 * sunless], 7: [1, 1 - sunless], 9: [1, 1 - .20 * sunless], 10: [1, 1 - .12 * sunless]};
      const at = i => { const [r, g, b, p] = tint.slice(i * 4, i * 4 + 4), [c, k] = less[i] || [1, 1]; return [r * c, g * c, b * c, p * k]; };
      const set = (m, i, alpha) => { const [r, g, b, p] = at(i); m.uniforms.uColor.value.setRGB(r * (alpha ? 1 : p), g * (alpha ? 1 : p), b * (alpha ? 1 : p)); if (alpha) m.uniforms[alpha].value = p; };
      set(mats.bulbs, 0); set(mats.lampbulb, 1); set(mats.oven, 2); set(mats.sheer, 3, 'uAlpha'); set(mats.bulbGlow, 4, 'uPower'); set(mats.lampGlow, 5, 'uPower'); set(mats.dust, 6, 'uPower'); set(mats.shaft, 7, 'uPower'); for (const o of [...props.steam, decor.steam].filter(Boolean)) set(o.material, 8, 'uPower');
      if (mats.fire) set(mats.fire, 11, 'uPower');
      const lit = at(9), shade = at(10), dir = tint.slice(LOOK.length * 4);
      for (const m of [...props.lit, ...decor.lit]) { m.uniforms.uLit.value.setRGB(lit[0] * lit[3], lit[1] * lit[3], lit[2] * lit[3]); m.uniforms.uShade.value.setRGB(shade[0] * shade[3], shade[1] * shade[3], shade[2] * shade[3]); m.uniforms.uDir.value.set(...dir); }
    }

    /** 换时段：另一套贴图加载好以后渐变过去，渐变完把旧的那套放掉。 */
    async function setMode(next) {
      next = resolveMode(next);
      if (!info || next === mode) return;
      const seq = request, base = info.base;
      mode = next;
      if (asleep) { settleLook(); return; }
      const set = await loadSet(next, base);
      if (seq !== request || mode !== next || asleep) { if (sets[next] !== set) for (const t of Object.values(set)) t.dispose(); return; }
      // 上一次渐变还没完：直接当作已经到头，从那里接着变
      sets[next] = set;
      for (const g of [...groups, 'sky']) { const u = mats[g].uniforms; if (mixK.value > .5) u.mapA.value = u.mapB.value; u.mapB.value = set[g]; }
      tintFrom = tint.slice(); tintTo = flattenLook(info.looks[next]); mixK.value = 0; fade = 0; weather.setHour(next, FADE_SECONDS);
    }

    // 不渐变，直接是现在这个时段的样子
    function settleLook() { tint = tintFrom = tintTo = flattenLook(info.looks[mode]); mixK.value = 0; fade = 1; weather.setHour(mode); applyTint(); }

    /** 看不见她了：把最占地方的贴图放掉。房间、她坐着的姿势、手里的东西都不动，醒来接着来。 */
    function sleep() {
      if (!info || asleep) return;
      asleep = true;
      for (const g of [...groups, 'sky']) { const u = mats[g].uniforms; u.mapA.value = u.mapB.value = null; }
      for (const name of Object.keys(sets)) dropSet(name);
      settleLook();
    }
    /** 又看得见了：把现在这个时段的贴图装回来，装好才算醒。没有房间、本来就醒着的直接返回 true。 */
    async function wake() {
      while (asleep) {
        const seq = request, now = mode, set = await loadSet(now, info.base);
        // 装的工夫换了房间、换了时段：这套不要了，按最新的再来
        if (!asleep || seq !== request || mode !== now) { for (const t of Object.values(set)) t.dispose(); continue; }
        sets = {[now]: set};
        for (const g of [...groups, 'sky']) { const u = mats[g].uniforms; u.mapA.value = u.mapB.value = set[g]; }
        asleep = false; settleLook();
      }
      return true;
    }

    let twitchAt = 3, twitch = 0, lastClip = null, carry = 0;
    /** 每帧：dt 秒；clip/at 她正在做的动作和播到第几秒；hand(side) 给出手的位置。 */
    function update(dt, clip, at, hand, camera, height) {
      if (!group.visible) return;
      time.value += dt;
      const px = height / (2 * Math.tan(camera.fov * Math.PI / 360)), sky = weather.update(dt, px); shared.uShade.value = weather.shade; shared.uFlash.value = weather.flash;
      const fading = fade < 1;
      if (fading) {
        fade = Math.min(1, fade + dt / FADE_SECONDS);
        const k = smooth(fade); mixK.value = k; tint = tintFrom.map((v, i) => v + (tintTo[i] - v) * k);
        if (fade >= 1) { for (const g of [...groups, 'sky']) mats[g].uniforms.mapA.value = mats[g].uniforms.mapB.value; mixK.value = 0; for (const name of Object.keys(sets)) if (name !== mode) dropSet(name); }
      }
      if (fading || sky) applyTint();
      decor.update(px, weather.dark, weather.cloud); if (decor.steam) decor.steam.material.uniforms.uPx.value = px;
      for (const m of [mats.bulbGlow, mats.lampGlow, mats.dust, ...props.steam.map(o => o.material)]) m.uniforms.uPx.value = px;
      const m = motion.clips[(clip || '').replace('.vrma', '')], f = at * motion.fps;
      const petting = m?.cat ? sampleRow(m.cat, f / 3) : 0;
      shared.uPet.value += (petting - shared.uPet.value) * Math.min(1, dt * 4);
      // 被摸时甩得快一点。快慢会变，只能一帧帧累加；写成“时间 × 快慢”，快慢一变相位就跳，开得越久抽得越厉害
      shared.uWag.value = (shared.uWag.value + dt * (1.1 + shared.uPet.value)) % (Math.PI * 2);
      if (fur) { const {uPalm, uTips} = fur.material.uniforms; if (!hand?.('left', uPalm.value) || !hand('left', uTips.value, true)) { uPalm.value.set(0, 9, 0); uTips.value.set(0, 9, 0); } }
      twitchAt -= dt; if (twitchAt < 0) { twitch = .5; twitchAt = 4 + Math.random() * 9; }
      twitch = Math.max(0, twitch - dt); shared.uTwitch.value = twitch > 0 ? Math.sin(twitch * 38) * smooth(twitch * 3) : 0;
      if (mats.fire) { const t = time.value, k = .5 + .5 * (.55 * Math.sin(t * 7.3) + .3 * Math.sin(t * 12.7 + 1) + .25 * Math.sin(t * 3.1 + 2)); shared.uFire.value.w = tint[11 * 4 + 3] * (.05 + .20 * k); }
      // 会拿起来的东西。动作做到一半被打断：从手里滑回桌上，不瞬移
      const name = (clip || '').replace('.vrma', '');
      if (clip !== lastClip) { carry = lastClip === null ? 0 : 1; lastClip = clip; for (const p of props.list) p.from = p.pose; }
      carry = Math.max(0, carry - dt / .6);
      for (const p of props.list) {
        const rows = p.track.clips[name], want = rows ? sampleRow(rows, f) : p.rest, a = p.pose = carry > 0 && p.from ? mixPose(p.from, want, smooth(1 - carry)) : want;
        p.node.position.set(a[0], a[1], a[2]); p.node.quaternion.set(a[3], a[4], a[5], a[6]).normalize(); if (a.length > 7) p.node.scale.set(a[7], a[8], a[9]);
        if (p.page) { p.page.turn(pageTurned(a[5], a[6]), a.length > 7 ? a[7] - 1 : 0, a.length > 7 ? a[9] - 1 : 0); p.node.quaternion.identity(); p.node.scale.set(1, 1, 1); }          // 书页那一行的缩放记的是弯多少、斜多少
        if (p.bitten) { const bite = track(clip, 'bite', at); if (motion?.clips[name]?.bite && bite > -.5) p.bitten.uniforms.uBite.value = Math.round(bite); }
        if (p.steam) p.steam.position.copy(props.v.set(0, p.hot, 0).applyQuaternion(p.node.quaternion).add(p.node.position));
        if (p.shadow) { const above = Math.max(0, a[1] - info.desk); p.shadow.position.x = a[0]; p.shadow.position.z = a[2]; p.shadow.scale.setScalar(p.spread + above * .6); p.shadow.material.uniforms.uA.value = .55 * Math.exp(-above * 11); }
      }
      lightUp(dt);
      for (const side of ['left', 'right']) {
        const p = hand?.(side, props.v), o = props.hands[side];
        const h = p ? Math.max(0, p.y - info.desk - .02) : 1, over = p && p.z > info.deskEdge - .02 ? 1 : 0;
        o.material.uniforms.uA.value = over * .42 * Math.exp(-h * 13);
        if (p) { o.position.x = p.x; o.position.z = p.z; o.scale.set(.17 + h * .5, .20 + h * .5, 1); }
      }
    }

    // ---- 你点了房间里的什么 ----
    const ray = {caster: new THREE.Raycaster(), inverse: new THREE.Matrix4(), local: new THREE.Ray(), hit: new THREE.Vector3(), box: new THREE.Box3(), fixed: new THREE.Box3(), lo: new THREE.Vector3(), hi: new THREE.Vector3()};
    /**
     * 画面上 (x, y)（-1～1）那里是什么：{name, clips 点了她会做的动作, back 在她身后}；什么都没有就是 null。
     * 手边的东西是从动作里反推的：哪段动作拿它，点它就做哪段。slack：笔这样的细东西放宽几个像素
     */
    function spotAt(x, y, camera, height, slack = 7) {
      if (!group.visible) return null;
      ray.caster.setFromCamera({x, y}, camera);
      const {ray: world} = ray.caster, unit = 2 * Math.tan(camera.fov * Math.PI / 360) / height * slack;
      let best = null, near = Infinity;
      const consider = (box, line, spot) => {
        const loose = ray.box.copy(box).expandByScalar(unit * line.origin.distanceTo(box.getCenter(ray.hit)));
        if (!line.intersectBox(loose, ray.hit)) return;
        const d = ray.hit.distanceTo(line.origin); if (d < near) { near = d; best = spot; }
      };
      for (const p of props.list) {
        if (!p.clips.length || p.box.isEmpty() || p.rest[7] < .1) continue;      // 平时看不见的（拉姆的糖纸）不算
        p.node.updateMatrixWorld(); consider(p.box, ray.local.copy(world).applyMatrix4(ray.inverse.copy(p.node.matrixWorld).invert()), {name: p.name, clips: p.clips, back: false});
      }
      if (catBox) consider(catBox, world, {name: 'cat', clips: Object.keys(motion.clips).filter(c => motion.clips[c].cat), back: false});
      // 摆着不动、但点了她也会去弄的（多肉、点心架），写在 scene.json 的 touch 里：[名字, 动作, 盒子两角]
      for (const [name, clip, lo, hi] of info.touch || []) if (motion.clips[clip]) consider(ray.fixed.set(ray.lo.set(...lo), ray.hi.set(...hi)), world, {name, clips: [clip], back: false});
      if (best) return best;
      // 桌子挡着的地方（落地窗的下半截）不算点窗户
      const edge = ((info.deskEdge || .2) - world.origin.z) / world.direction.z; if (edge > 0 && world.at(edge, ray.hit).y < info.desk) return null;
      for (const [wx, wy, wz, ww, wh] of info.windows || [info.window]) {
        const k = (wz - world.origin.z) / world.direction.z; if (!(k > 0)) continue;
        world.at(k, ray.hit);
        if (Math.abs(ray.hit.x - wx) < ww / 2 && Math.abs(ray.hit.y - wy) < wh / 2 && motion.clips.sit_window) return {name: 'window', clips: ['sit_window'], back: true};
      }
      return null;
    }
    /** 鼠标停在上面的东西亮一点点，看得出能点 */
    let hovered = null;
    function lightUp(dt) {
      const k = Math.min(1, dt * 9), ease = (now, on) => { const v = now + ((on ? 1 : 0) - now) * k; return v < .004 ? 0 : v; };
      for (const p of props.list) {
        const v = ease(p.hover, hovered === p.name); if (v === p.hover) continue;
        p.hover = v; for (const m of p.paint) { const u = m.uniforms.uBase; if (u) u.value.copy(m.userData.base || (m.userData.base = u.value.clone())).multiplyScalar(1 + .28 * v); }
      }
      shared.uCatGlow.value = ease(shared.uCatGlow.value, hovered === 'cat');
    }

    /** 这段动作里她该看哪：{w 权重, x, y, z}；没有要求时返回 null（照常看着你） */
    function gaze(clip, at) {
      const m = motion?.clips[(clip || '').replace('.vrma', '')];
      if (!m?.gaze) return null;
      const [w, x, y, z] = sampleRow(m.gaze, at * motion.fps / 3);
      return w > .001 ? {w, x, y, z} : null;
    }
    const track = (clip, key, at) => { const m = motion?.clips[(clip || '').replace('.vrma', '')]; return m?.[key] ? sampleRow(m[key], at * motion.fps / 3) : 0; };

    return {
      open, close() { ++request; clear(); }, setMode, sleep, wake, get asleep() { return asleep; }, update, gaze,
      smile: (clip, at) => track(clip, 'smile', at), eyesClosed: (clip, at) => track(clip, 'close', at),
      /** 吃东西、喝东西、打哈欠时嘴的样子：{open 张多大, purse 抿多紧} */
      mouth: (clip, at) => ({open: track(clip, 'open', at) || 0, purse: track(clip, 'purse', at) || 0}),
      /** 窗外什么天（room-weather.js 的 KINDS） */
      setWeather(kind) { outside = Weather.resolve(kind); weather.set(outside, !group.visible); }, get weather() { return outside; },
      /** 过什么节（room-decor.js 的 SETS），空的就是平常日子 */
      setFestival(name) { name = Decor.resolve(name); if (name === festival) return; festival = name; if (info) decorate(); }, get festival() { return festival; },
      spotAt, hover(name) { hovered = name || null; },
      /** 这段动作里最后一次用嘴是第几秒（喝东西、吃东西）；不用嘴的是 0。等她放下杯子再开口说话 */
      mouthEnd(clip) {
        const m = motion?.clips[(clip || '').replace('.vrma', '')]; if (!m) return 0;
        let last = 0; for (const key of ['open', 'purse']) (m[key] || []).forEach((v, i) => { if (v > .05) last = Math.max(last, i); });
        return last * 3 / motion.fps;
      },
      /** 手肘撑在桌上的那段 [从, 到] 秒；没有就是 null */
      leaning: clip => motion?.clips[(clip || '').replace('.vrma', '')]?.lean || null,
      /** 这间房里有没有给她做过这段坐姿动作 */
      has: clip => !!motion?.clips[(clip || '').replace('.vrma', '')],
      /** 她手里是不是正端着东西（半路停下会很怪，要快点放好）：动作里写了 busy [从, 到] 秒的按它，苏晚那间只有喝咖啡 */
      holding(clip, at) {
        const name = (clip || '').replace('.vrma', ''), span = motion?.clips[name]?.busy || (name === 'sit_sip' ? [1.3, 1e9] : null);
        return !!span && at > span[0] && at < span[1];
      },
      /** 这间房里她待着时爱做什么（没单独写就用苏晚那一套） */
      get habits() { return info?.habits || HABITS; },
      get id() { return id; }, get mode() { return mode; }, get info() { return info; }, get deskTop() { return motion?.top || null; }, get ready() { return !!info; },
      get visible() { return group.visible; }, set visible(v) { group.visible = !!v && !!info; },
      /** 画面里有没有在变时段（自检用） */
      get fading() { return fade < 1; },
    };
  }

  return {create, MODES, GROUPS, HABITS, FADE_SECONDS, pickHabit, habitGap, resolveMode, sampleRow, propTracks, mixPose, seesOutside, pageCurve, pageTurned};
});
