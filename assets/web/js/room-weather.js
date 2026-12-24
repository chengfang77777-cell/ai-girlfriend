// 她窗外的天气：阴天、起雾、下雨、打雷、下雪。画面全在窗户那一块：天色变灰、雨丝和雪花从窗外落下、
// 玻璃上挂水珠往下淌；屋里白天照进来的阳光也跟着收掉。天气由 Flutter 按你设置的城市告诉页面。
(function(root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.RoomWeather = api;
})(typeof window !== 'undefined' ? window : globalThis, function() {
  'use strict';

  // cloud 天有多灰，fog 雾多浓，rain / snow 下得多大，storm 会不会打闪。名字和 Flutter 的 RoomWeather 一致
  const KINDS = Object.freeze({
    clear: {cloud: 0, fog: 0, rain: 0, snow: 0, storm: 0},
    cloudy: {cloud: .42, fog: 0, rain: 0, snow: 0, storm: 0},
    overcast: {cloud: .9, fog: .10, rain: 0, snow: 0, storm: 0},
    fog: {cloud: .8, fog: .85, rain: 0, snow: 0, storm: 0},
    drizzle: {cloud: .85, fog: .25, rain: .38, snow: 0, storm: 0},
    rain: {cloud: 1, fog: .30, rain: .8, snow: 0, storm: 0},
    storm: {cloud: 1.15, fog: .32, rain: 1, snow: 0, storm: 1},
    snow: {cloud: .8, fog: .34, rain: 0, snow: 1, storm: 0},
  });
  const KEYS = ['cloud', 'fog', 'rain', 'snow', 'storm'];
  const FADE_SECONDS = 3;
  const resolve = kind => Object.hasOwn(KINDS, kind) ? kind : 'clear';
  // 每个时段：雾和阴云是什么颜色、太阳占多少（阴天要收掉的那部分光）、灰掉多少颜色（夜里的灯火不能灰掉）
  const HOURS = Object.freeze({
    day: {haze: '#c3ccd4', sun: 1, fade: .82, dark: .80},
    dusk: {haze: '#8f8b96', sun: .8, fade: .66, dark: .66},
    night: {haze: '#2b3348', sun: 0, fade: .30, dark: .86},
    late: {haze: '#1d2436', sun: 0, fade: .30, dark: .88},
  });

  // 天空那张画：先灰掉，再罩一层慢慢移动的云，再起雾；闪电亮一下
  const SKY = `uniform float uCloud, uFog, uFade, uDark, uFlash; uniform vec3 uHaze;
    float wHash(vec2 p) { p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
    float wNoise(vec2 p) { vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f); return mix(mix(wHash(i), wHash(i + vec2(1., 0.)), f.x), mix(wHash(i + vec2(0., 1.)), wHash(i + 1.), f.x), f.y); }
    vec3 weathered(vec3 c, vec2 at, float t) { float l = dot(c, vec3(.2126, .7152, .0722)), k = min(uCloud, 1.);
      c = mix(c, l * vec3(.95, 1., 1.06), k * uFade); c *= mix(1., uDark, uCloud);
      float n = wNoise(at * vec2(.55, 1.1) + t * .012) * .6 + wNoise(at * vec2(1.3, 2.4) - t * .017) * .4;
      c = mix(c, uHaze * (.74 + .52 * n), k * .55 * smoothstep(-.2, 1.4, at.y - 1.1));
      c = mix(c, uHaze, uFog * (.62 + .38 * smoothstep(3., .2, at.y)));
      c *= 1. - 1.9 * max(uCloud - 1., 0.);                    // 雷雨天更暗
      return c + uFlash * vec3(.55, .62, .80); }`;

  function create(THREE, {time, mix, points, keep}) {
    const now = {...KINDS.clear};          // 此刻的样子（过渡中）
    let from = null, k = 1, kind = 'clear', hour = null, hourFrom = null, hourTo = null, hourK = 1, flashIn = 5, flash = 0, hourSpan = 1;
    const uniforms = {uCloud: {value: 0}, uFog: {value: 0}, uFade: {value: 0}, uDark: {value: 1}, uFlash: {value: 0}, uHaze: {value: new THREE.Color()},
      uRain: {value: 0}, uSnow: {value: 0}};
    const numbers = mode => { const h = HOURS[mode] || HOURS.day, c = new THREE.Color(h.haze); return [c.r, c.g, c.b, h.sun, h.fade, h.dark]; };
    let rainPoints = null, snowPoints = null, pane = null;

    /** 天空的材质：原来两个时段的画渐变，再加上天气 */
    function skyMaterial() {
      return keep(new THREE.ShaderMaterial({
        uniforms: {uTime: time, uMix: mix, mapA: {value: null}, mapB: {value: null}, ...uniforms}, side: THREE.DoubleSide, toneMapped: false,
        vertexShader: 'varying vec2 vUv; varying vec3 vP; void main() { vUv = uv; vP = position; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }',
        fragmentShader: `uniform sampler2D mapA, mapB; uniform float uMix, uTime; varying vec2 vUv; varying vec3 vP; ${SKY}
          void main() { gl_FragColor = vec4(weathered(mix(texture2D(mapA, vUv).rgb, texture2D(mapB, vUv).rgb, uMix), vP.xy, uTime), 1.);
          #include <colorspace_fragment>
          }`,
      }));
    }
    // 天空那张平面上，位置和贴图坐标的换算（玻璃上的水珠里要倒映它）
    function skyMap(geometry) {
      const p = geometry.attributes.position, u = geometry.attributes.uv, line = (axis) => {
        let lo = 0, hi = 0; for (let i = 1; i < p.count; i++) { if (p.getComponent(i, axis) < p.getComponent(lo, axis)) lo = i; if (p.getComponent(i, axis) > p.getComponent(hi, axis)) hi = i; }
        const a = (u.getComponent(hi, axis) - u.getComponent(lo, axis)) / (p.getComponent(hi, axis) - p.getComponent(lo, axis)); return [a, u.getComponent(lo, axis) - a * p.getComponent(lo, axis)];
      };
      const [ax, bx] = line(0), [ay, by] = line(1); return {scale: new THREE.Vector4(ax, ay, bx, by), z: p.getZ(0)};
    }

    /** 给这间房的窗户装上玻璃和窗外的雨雪。wins 每项 [中心x, 中心y, z, 宽, 高] */
    function build(group, wins, sky, skyMat) {
      rainPoints = snowPoints = pane = null;
      if (!sky) return;
      const {scale, z: skyZ} = skyMap(sky.geometry), back = wins[0][2];
      const left = Math.min(...wins.map(w => w[0] - w[3] / 2)), right = Math.max(...wins.map(w => w[0] + w[3] / 2)), bottom = Math.min(...wins.map(w => w[1] - w[4] / 2)), top = Math.max(...wins.map(w => w[1] + w[4] / 2));
      const rnd = i => { const s = Math.sin(i * 91.7 + 3.1) * 43758.5453; return s - Math.floor(s); };
      // 从窗外一臂远到四米开外，越远的铺得越宽，斜着看也不会露出边
      const spread = (n, near, far) => Array.from({length: n}, (_, i) => {
        const d = near + (far - near) * Math.pow(rnd(i + 7), .8), wide = 1 + d * .24, cx = (left + right) / 2 * (1 + d * .16);
        return [cx + (rnd(i + 301) - .5) * ((right - left) * wide + .5), rnd(i + 601), back - d];
      });
      const area = (right - left) * (top - bottom), box = {uBottom: {value: bottom - .9}, uTall: {value: top - bottom + 2.1}};
      const fall = extra => ({...uniforms, ...box, ...extra});
      const drops = spread(Math.round(150 + 34 * area), .35, 3.0);
      rainPoints = points(drops, drops.map((_, i) => .42 + .30 * rnd(i + 901)),
        'float across = abs(gl_PointCoord.x - .5) * 2., along = gl_PointCoord.y; a = .62 * exp(-pow(across * 38., 2.)) * smoothstep(0., .5, along) * smoothstep(1., .86, along); gl_FragColor = vec4(uColor, a * vK);',
        'float speed = 6.2 + 2.2 * aSeed; p.y = uBottom + uTall * (1. - fract(position.y + uTime * speed / uTall)); p.x += (p.y - uBottom) * .035; k = uRain * step(fract(aSeed * 7.31), uRain + .05);', fall({}));
      rainPoints.material.vertexShader = 'uniform float uBottom, uTall, uRain; ' + rainPoints.material.vertexShader;
      const flakes = spread(Math.round(300 + 90 * area), .25, 3.6);
      snowPoints = points(flakes, flakes.map((_, i) => .030 + .050 * Math.pow(rnd(i + 901), 2)), 'a = smoothstep(.06, .62, a); gl_FragColor = vec4(uColor, a * vK);',
        'float speed = .42 + .38 * aSeed; p.y = uBottom + uTall * (1. - fract(position.y + uTime * speed / uTall)); p.x += .16 * sin(uTime * (.5 + aSeed) + aSeed * 40.) + .07 * sin(uTime * 1.7 + aSeed * 91.); k = uSnow * .92;', fall({}));
      snowPoints.material.vertexShader = 'uniform float uBottom, uTall, uSnow; ' + snowPoints.material.vertexShader;
      for (const o of [rainPoints, snowPoints]) { o.material.blending = THREE.NormalBlending; o.renderOrder = -2; o.visible = false; group.add(o); }

      const glass = keep(new THREE.ShaderMaterial({
        uniforms: {uTime: time, uMix: mix, mapA: skyMat.uniforms.mapA, mapB: skyMat.uniforms.mapB, uSky: {value: scale}, uSkyZ: {value: skyZ}, ...uniforms}, transparent: true, depthWrite: false, toneMapped: false,
        vertexShader: 'attribute vec4 aPane; varying vec3 vP; varying vec4 vPane; void main() { vP = position; vPane = aPane; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.); }',
        fragmentShader: `uniform sampler2D mapA, mapB; uniform float uMix, uTime, uSkyZ, uRain, uSnow; uniform vec4 uSky; varying vec3 vP; varying vec4 vPane; ${SKY}
          // 停在玻璃上的小水珠：每格一颗，慢慢长大、没了、换个地方再长。返回 xy 是朝哪边鼓，z 是有没有
          vec3 beads(vec2 p, float size, float keepIt) { vec2 q = p / size, i = floor(q), f = fract(q) - .5; float r = wHash(i + size), life = fract(uTime * (.012 + .02 * r) + r * 9.); vec2 c = (vec2(wHash(i + 3.7), wHash(i + 8.1)) - .5) * .62;
            float rad = (.13 + .22 * wHash(i + 5.3)) * smoothstep(0., .12, life) * smoothstep(1., .93, life) * step(r, keepIt); vec2 d = (f - c) * vec2(1., .86); float l = length(d); return vec3(d / max(rad, .001), smoothstep(rad, rad * .78, l) * step(.02, rad)); }
          // 往下淌的大水珠：走走停停，身后留一串小的
          vec3 runs(vec2 p, float keepIt) { vec2 cell = vec2(.085, .62); float col = floor(p.x / cell.x), r = wHash(vec2(col, 4.)); p.y += r * 7. + uTime * (.030 + .035 * r); vec2 q = p / cell, i = floor(q), f = fract(q);
            float h = wHash(i + 1.9), t = fract(uTime * (.05 + .05 * h) + h * 5.), y = .88 - .74 * (t + .10 * sin(t * 18.) * (1. - t)); float x = .5 + (h - .5) * .5 + .045 * sin(p.y * 31. + h * 20.);
            float on = step(h, keepIt); vec2 d = vec2((f.x - x) * cell.x, (f.y - y) * cell.y); float rad = .0085 + .006 * h; vec2 e = d * vec2(1., d.y > 0. ? .55 : .95); float head = smoothstep(rad, rad * .8, length(e)) * on;
            float above = step(y, f.y) * smoothstep(1., .55, f.y), ty = fract(f.y * 26.) - .5; vec2 b = vec2(d.x, ty / 26. * cell.y); float br = .0042 * above * (.5 + .5 * wHash(vec2(floor(f.y * 26.), h))); float tail = smoothstep(br, br * .7, length(b)) * on * step(.0008, br);
            return head > tail ? vec3(e / rad, head) : vec3(b / max(br, .0005), tail); }
          vec3 beyond(vec2 at) { vec2 q = at * uSky.xy + uSky.zw; return weathered(mix(texture2D(mapA, q).rgb, texture2D(mapB, q).rgb, uMix), at, uTime); }
          void main() { vec2 q = cameraPosition.xy + (vP.xy - cameraPosition.xy) * ((uSkyZ - cameraPosition.z) / (vP.z - cameraPosition.z)); vec4 o = vec4(0.);
            if (uRain > .01) { vec3 a = beads(vP.xy, .034, uRain * .55), b = beads(vP.xy + 4.3, .060, uRain * .42), c = runs(vP.xy, uRain * .62); vec3 w = c.z > .01 ? c : (b.z > a.z ? b : a);
              vec3 inside = beyond(q - w.xy * vec2(1.1, 1.5)); float rim = smoothstep(.55, 1., length(w.xy)); inside *= 1.10 - .42 * rim * smoothstep(-.4, .8, w.y); inside += .22 * uHaze * smoothstep(.55, .0, length(w.xy - vec2(-.35, .42))); o = vec4(inside, w.z * .94);
              float mist = .10 * uRain; o = mix(vec4(uHaze, mist), vec4(o.rgb, 1.), o.a); }
            if (uSnow > .01) { vec2 e = min(vP.xy - vPane.xy, vPane.zw - vP.xy); float n = wNoise(vP.xy * 9.) * .6 + wNoise(vP.xy * 27.) * .4;
              float pile = (.030 + .040 * wNoise(vec2(vP.x * 5.3, 2.)) + .012 * wNoise(vec2(vP.x * 31., 7.))) * uSnow, lie = smoothstep(pile, pile - .008, vP.y - vPane.y);
              float frost = smoothstep(.26, .02, length(e)) * (.35 + .65 * n) * .6 * uSnow;
              vec3 white = uHaze * 1.18 + .05; o = vec4(mix(white, uHaze * (1.02 + .30 * smoothstep(0., pile, vP.y - vPane.y)), lie), max(frost, lie * .97)); }
            if (o.a < .004) discard; gl_FragColor = o;
          #include <colorspace_fragment>
          }`,
      }));
      const g = keep(new THREE.BufferGeometry()), pos = [], at = [], index = [];
      wins.forEach(([x, y, z, w, h], i) => { const l = x - w / 2, r = x + w / 2, b = y - h / 2, t = y + h / 2; pos.push(l, b, z - .115, r, b, z - .115, r, t, z - .115, l, t, z - .115); for (let j = 0; j < 4; j++) at.push(l, b, r, t); index.push(...[0, 1, 2, 0, 2, 3].map(v => v + i * 4)); });
      g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); g.setAttribute('aPane', new THREE.Float32BufferAttribute(at, 4)); g.setIndex(index);
      pane = new THREE.Mesh(g, glass); pane.renderOrder = -1; pane.visible = false; pane.frustumCulled = false; group.add(pane);
      apply();
    }

    function apply() {
      if (!hour) return;
      const u = uniforms, [r, g, b, , fade, dark] = hour;
      u.uCloud.value = now.cloud; u.uFog.value = now.fog; u.uRain.value = now.rain; u.uSnow.value = now.snow; u.uFade.value = fade; u.uDark.value = dark; u.uHaze.value.setRGB(r, g, b);
      if (!pane) return;
      rainPoints.visible = now.rain > .01; snowPoints.visible = now.snow > .01; pane.visible = rainPoints.visible || snowPoints.visible;
      const light = .55 + .45 * Math.min(1, (r + g + b) / 1.2);
      rainPoints.material.uniforms.uColor.value.setRGB(r * 1.25 + .06, g * 1.25 + .06, b * 1.25 + .07).multiplyScalar(light); snowPoints.material.uniforms.uColor.value.setRGB(r * 1.3 + .22, g * 1.3 + .22, b * 1.3 + .22);
    }

    return {
      skyMaterial, build,
      forget() { rainPoints = snowPoints = pane = null; },
      /** 换天气。instant：刚进房间，直接就是这个天 */
      set(next, instant = false) { next = resolve(next); if (next === kind && !instant) return; kind = next; from = {...now}; k = instant ? 1 : 0; if (instant) Object.assign(now, KINDS[kind]); apply(); },
      /** 换时段，和贴图一起渐变 */
      setHour(mode, seconds = 0) { hourFrom = hour; hourTo = numbers(mode); hourK = hourFrom && seconds ? 0 : 1; hourSpan = seconds; if (hourK === 1) { hour = hourTo; apply(); } },
      /** 每帧。返回屋里的光有没有变（要不要重新上色） */
      update(dt, px) {
        let changed = false;
        if (k < 1) { k = Math.min(1, k + dt / FADE_SECONDS); const to = KINDS[kind]; for (const key of KEYS) now[key] = from[key] + (to[key] - from[key]) * k; changed = true; }
        if (hourK < 1) { hourK = Math.min(1, hourK + dt / hourSpan); hour = hourFrom.map((v, i) => v + (hourTo[i] - v) * hourK); changed = true; }
        if (changed) apply();
        if (pane) { rainPoints.material.uniforms.uPx.value = px; snowPoints.material.uniforms.uPx.value = px; }
        // 闪电：隔一阵亮两下
        if (now.storm > .5) { flashIn -= dt; if (flashIn < 0) { flash = .55; flashIn = 9 + Math.random() * 16; } } else flash = 0;
        flash = Math.max(0, flash - dt); const t = .55 - flash; uniforms.uFlash.value = flash > 0 ? Math.max(Math.exp(-t * 16), .8 * Math.exp(-Math.abs(t - .22) * 22)) * smoothEnd(flash) : 0;
        return changed;
      },
      /** 太阳被挡掉多少：0 是大晴天，1 是一点阳光都没有（夜里本来就没有太阳，是 0） */
      get shade() { return hour ? Math.min(1, now.cloud) * hour[3] : 0; },
      /** 天有多黑、云有多厚（烟花、月亮要看） */
      get dark() { return hour ? 1 - Math.min(1, hour[3] / .8) : 0; }, get cloud() { return now.cloud; },
      get flash() { return uniforms.uFlash.value; }, get kind() { return kind; },
    };
  }
  const smoothEnd = left => Math.min(1, left * 8);
  return {create, KINDS, HOURS, FADE_SECONDS, resolve};
});
