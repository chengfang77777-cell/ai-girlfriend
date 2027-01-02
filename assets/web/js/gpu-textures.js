// 贴图换成显卡压缩格式（BC7）：占的显存是原来的四分之一，显卡直接读，不用解开。
//
// 压缩在显卡上做，加载时每张现压一次：安装包不用带两套贴图，自己导入的模型也能省。
// 显卡不支持、尺寸不合适、或者太小不值得压的，原样用。
import {
  ClampToEdgeWrapping, CompressedTexture, GLSL3, LinearMipmapLinearFilter, LinearMipmapNearestFilter, Mesh, NearestFilter,
  OrthographicCamera, PlaneGeometry, RawShaderMaterial, RGBAIntegerFormat, RGBA_BPTC_Format, RGBAFormat, Scene, SRGBColorSpace,
  UnsignedByteType, UnsignedIntType, WebGLRenderTarget, NoBlending,
} from 'three';

const VERTEX = 'in vec3 position; void main() { gl_Position = vec4(position.xy, 0., 1.); }';

// 一个像素写出一个 4×4 的块。不透明、颜色分成两拨的块用 mode 1（两组颜色），其余用 mode 6（一组颜色，16 级，带透明）
const FRAGMENT = `
precision highp float; precision highp int; precision highp sampler2D; precision highp usampler2D;
uniform sampler2D src; uniform int lod; uniform ivec2 size; uniform ivec2 origin; uniform bool srgb;
out uvec4 block;
vec4 px[16];
const int W4[16] = int[16](0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64);
// 两拨怎么分的 64 种图案，第 i 位是第 i 个像素归哪一拨
const int PART[64] = int[64](
  0xcccc, 0x8888, 0xeeee, 0xecc8, 0xc880, 0xfeec, 0xfec8, 0xec80, 0xc800, 0xffec, 0xfe80, 0xe800, 0xffe8, 0xff00, 0xfff0, 0xf000,
  0xf710, 0x008e, 0x7100, 0x08ce, 0x008c, 0x7310, 0x3100, 0x8cce, 0x088c, 0x3110, 0x6666, 0x366c, 0x17e8, 0x0ff0, 0x718e, 0x399c,
  0xaaaa, 0xf0f0, 0x5a5a, 0x33cc, 0x3c3c, 0x55aa, 0x9696, 0xa55a, 0x73ce, 0x13c8, 0x324c, 0x3bdc, 0x6996, 0xc33c, 0x9966, 0x0660,
  0x0272, 0x04e4, 0x4e40, 0x2720, 0xc936, 0x936c, 0x39c6, 0x639c, 0x9336, 0x9cc6, 0x817e, 0xe718, 0xccf0, 0x0fcc, 0x7744, 0xee22);
// 第二拨里少写一位的那个像素
const int ANCHOR[64] = int[64](
  15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 2, 8, 2, 2, 8, 8, 15, 2, 8, 2, 2, 8, 8, 2, 2,
  15, 15, 6, 8, 2, 8, 15, 15, 2, 8, 2, 2, 2, 15, 15, 6, 6, 2, 6, 8, 15, 15, 2, 2, 15, 15, 15, 15, 15, 2, 2, 15);

vec4 texel(ivec2 p) {
  vec4 c = texelFetch(src, min(p, size - 1), lod);
  // sRGB 贴图读出来是线性的，压缩要按原来存的数来
  if (srgb) c.rgb = mix(c.rgb * 12.92, 1.055 * pow(max(c.rgb, vec3(0.)), vec3(1. / 2.4)) - .055, step(.0031308, c.rgb));
  return floor(c * 255. + .5);
}

// [mask] 里的像素沿哪个方向拉得最开
vec4 spread(int mask, out vec4 mean) {
  float n = 0.; mean = vec4(0.);
  for (int i = 0; i < 16; i++) if ((mask >> i & 1) == 1) { mean += px[i]; n++; }
  mean /= max(n, 1.);
  mat4 cov = mat4(0.);
  for (int i = 0; i < 16; i++) if ((mask >> i & 1) == 1) { vec4 d = px[i] - mean; cov += outerProduct(d, d); }
  vec4 axis = cov[0]; float most = dot(axis, axis);
  for (int k = 1; k < 4; k++) { float m = dot(cov[k], cov[k]); if (m > most) { most = m; axis = cov[k]; } }
  if (most < 1e-4) return vec4(0.);
  for (int k = 0; k < 5; k++) { axis = cov * axis; axis /= max(length(axis), 1e-6); }
  return axis;
}

void ends(int mask, out vec4 a, out vec4 b) {
  vec4 mean, axis = spread(mask, mean); float lo = 0., hi = 0.;
  for (int i = 0; i < 16; i++) if ((mask >> i & 1) == 1) { float t = dot(px[i] - mean, axis); lo = min(lo, t); hi = max(hi, t); }
  a = clamp(mean + axis * lo, 0., 255.); b = clamp(mean + axis * hi, 0., 255.);
}

int ones(int v) { v = v - (v >> 1 & 0x5555); v = (v & 0x3333) + (v >> 2 & 0x3333); v = v + (v >> 4) & 0x0f0f; return v + (v >> 8) & 31; }

// 已知每个像素落在几分之几，反过来求两头该是什么颜色
bool solve(int mask, float w[16], inout vec4 a, inout vec4 b) {
  float aa = 0., bb = 0., ab = 0.; vec4 pa = vec4(0.), pb = vec4(0.);
  for (int i = 0; i < 16; i++) if ((mask >> i & 1) == 1) { float y = w[i], x = 1. - y; aa += x * x; bb += y * y; ab += x * y; pa += x * px[i]; pb += y * px[i]; }
  float det = aa * bb - ab * ab; if (abs(det) < 1e-4) return false;
  a = clamp((bb * pa - ab * pb) / det, 0., 255.); b = clamp((aa * pb - ab * pa) / det, 0., 255.); return true;
}

ivec4 near7(vec4 c, bool opaque, out int p) {
  ivec4 best; float least = 1e9;
  for (int k = opaque ? 1 : 0; k < 2; k++) {
    ivec4 q = clamp(ivec4(floor((c - float(k)) * .5 + .5)), 0, 127); if (opaque) q.a = 127;
    vec4 d = vec4(q * 2 + k) - c; float e = dot(d, d); if (e < least) { least = e; best = q; p = k; }
  }
  return best;
}

float mode6(bool opaque, out ivec4 q0, out ivec4 q1, out ivec2 p, out int idx[16]) {
  vec4 a, b; ends(0xffff, a, b); float least = 1e12;
  for (int round = 0; round < 3; round++) {
    ivec2 k; ivec4 x = near7(a, opaque, k.x), y = near7(b, opaque, k.y); vec4 lo = vec4(x * 2 + k.x), hi = vec4(y * 2 + k.y), d = hi - lo;
    float len = max(dot(d, d), 1e-6), sum = 0., w[16]; int id[16];
    for (int i = 0; i < 16; i++) {
      int n = int(clamp(floor(dot(px[i] - lo, d) / len * 15. + .5), 0., 15.)); id[i] = n; w[i] = float(W4[n]) / 64.;
      vec4 e = floor((lo * float(64 - W4[n]) + hi * float(W4[n]) + 32.) / 64.) - px[i]; sum += dot(e, e);
    }
    if (sum < least) { least = sum; q0 = x; q1 = y; p = k; idx = id; }
    if (least < 1. || !solve(0xffff, w, a, b)) break;
  }
  return least;
}

// 两拨颜色各一条线：每头 6 位，加每拨公用的 1 位，8 级。两拨放在一个循环里算：分成两次调用，Windows 的着色器编译器会崩
ivec3 near6(vec3 c, int p) { return clamp(ivec3(floor((c * 127. / 255. - float(p)) * .5 + .5)), 0, 63); }
vec3 full6(ivec3 q, int p) { ivec3 v = q * 2 + p; return vec3(v * 2 + (v >> 6)); }
int pick(vec3 a, vec3 b) {
  vec3 d0 = full6(near6(a, 0), 0) - a, e0 = full6(near6(b, 0), 0) - b, d1 = full6(near6(a, 1), 1) - a, e1 = full6(near6(b, 1), 1) - b;
  return dot(d1, d1) + dot(e1, e1) < dot(d0, d0) + dot(e0, e0) ? 1 : 0;
}
float mode1(int mask, out ivec3 a0, out ivec3 b0, out ivec3 a1, out ivec3 b1, out ivec2 p, out int idx[16]) {
  // 起点：每拨按亮度拉开的方向取最暗和最亮的两个颜色
  vec3 lo0 = vec3(255.), hi0 = vec3(0.), lo1 = vec3(255.), hi1 = vec3(0.), m0 = vec3(0.), m1 = vec3(0.); float n0 = 0., n1 = 0.;
  for (int i = 0; i < 16; i++) {
    vec3 c = px[i].rgb; float m = float(mask >> i & 1);
    m0 += c * (1. - m); m1 += c * m; n0 += 1. - m; n1 += m;
    lo0 = mix(min(lo0, c), lo0, m); hi0 = mix(max(hi0, c), hi0, m); lo1 = mix(lo1, min(lo1, c), m); hi1 = mix(hi1, max(hi1, c), m);
  }
  m0 /= n0; m1 /= n1; vec3 s0 = vec3(0.), s1 = vec3(0.);
  // 三个通道是同涨还是反着涨：跟着差得最大的那个通道看
  vec3 r0 = hi0 - lo0, r1 = hi1 - lo1, k0 = step(max(r0.g, max(r0.r, r0.b)), r0), k1 = step(max(r1.g, max(r1.r, r1.b)), r1);
  for (int i = 0; i < 16; i++) { float m = float(mask >> i & 1); vec3 d0 = px[i].rgb - m0, d1 = px[i].rgb - m1; s0 += d0 * dot(d0, k0) * (1. - m); s1 += d1 * dot(d1, k1) * m; }
  vec3 f0 = step(0., s0), f1 = step(0., s1);
  vec3 x0 = mix(hi0, lo0, f0), y0 = mix(lo0, hi0, f0), x1 = mix(hi1, lo1, f1), y1 = mix(lo1, hi1, f1);
  float least = 1e12;
  for (int turn = 0; turn < 3; turn++) {
    ivec2 q = ivec2(pick(x0, y0), pick(x1, y1));
    ivec3 u0 = near6(x0, q.x), v0 = near6(y0, q.x), u1 = near6(x1, q.y), v1 = near6(y1, q.y);
    vec3 A0 = full6(u0, q.x), D0 = full6(v0, q.x) - A0, A1 = full6(u1, q.y), D1 = full6(v1, q.y) - A1;
    vec2 len = max(vec2(dot(D0, D0), dot(D1, D1)), vec2(1e-6)), aa = vec2(0.), bb = vec2(0.), ab = vec2(0.);
    vec3 pa0 = vec3(0.), pb0 = vec3(0.), pa1 = vec3(0.), pb1 = vec3(0.); float sum = 0.; int id[16];
    for (int i = 0; i < 16; i++) {
      vec3 c = px[i].rgb; float m = float(mask >> i & 1); vec3 A = mix(A0, A1, m), D = mix(D0, D1, m);
      float n = clamp(floor(dot(c - A, D) / mix(len.x, len.y, m) * 7. + .5), 0., 7.), w = floor((n * 64. + 3.) / 7.) / 64., z = 1. - w;
      vec3 e = A + D * w - c; sum += dot(e, e); id[i] = int(n); vec2 on = vec2(1. - m, m);
      aa += z * z * on; bb += w * w * on; ab += z * w * on; pa0 += c * z * on.x; pb0 += c * w * on.x; pa1 += c * z * on.y; pb1 += c * w * on.y;
    }
    if (sum < least) { least = sum; a0 = u0; b0 = v0; a1 = u1; b1 = v1; p = q; idx = id; }
    vec2 det = aa * bb - ab * ab, inv = step(1e-3, abs(det)) / (det + step(abs(det), vec2(1e-3)));
    x0 = mix(x0, clamp((bb.x * pa0 - ab.x * pb0) * inv.x, 0., 255.), step(1e-9, abs(inv.x))); y0 = mix(y0, clamp((aa.x * pb0 - ab.x * pa0) * inv.x, 0., 255.), step(1e-9, abs(inv.x)));
    x1 = mix(x1, clamp((bb.y * pa1 - ab.y * pb1) * inv.y, 0., 255.), step(1e-9, abs(inv.y))); y1 = mix(y1, clamp((aa.y * pb1 - ab.y * pa1) * inv.y, 0., 255.), step(1e-9, abs(inv.y)));
  }
  return least;
}

int at; uvec4 bits;
void put(int value, int many) {
  int word = at >> 5, from = at & 31; uint v = uint(value); bits[word] |= v << uint(from);
  if (from + many > 32) bits[word + 1] |= v >> uint(32 - from);
  at += many;
}

void main() {
  ivec2 corner = (ivec2(gl_FragCoord.xy) - origin) * 4; bool opaque = true;
  for (int i = 0; i < 16; i++) { px[i] = texel(corner + ivec2(i & 3, i >> 2)); opaque = opaque && px[i].a == 255.; }
  bits = uvec4(0u); at = 0;
  ivec4 a6, b6; ivec2 p6; int i6[16]; float e6 = mode6(opaque, a6, b6, p6, i6);

  if (opaque && e6 > 24.) {
    // 颜色沿拉得最开的方向分成两拨，挑最像的那种图案
    vec4 mean, axis = spread(0xffff, mean); int want = 0, part = 0, least = 99;
    for (int i = 0; i < 16; i++) if (dot(px[i] - mean, axis) > 0.) want |= 1 << i;
    for (int k = 0; k < 64; k++) { int d = ones(PART[k] ^ want); d = min(d, 16 - d); if (d < least) { least = d; part = k; } }
    int one = PART[part], zero = ~one & 0xffff, i1[16]; ivec3 a0, b0, a1, b1; ivec2 p;
    float e1 = mode1(one, a0, b0, a1, b1, p, i1);
    if (e1 < e6) {
      // 每拨的头一个像素少写一位：那一位必须是 0，不是就把两头对调
      if (i1[0] > 3) { ivec3 t = a0; a0 = b0; b0 = t; for (int i = 0; i < 16; i++) if ((zero >> i & 1) == 1) i1[i] = 7 - i1[i]; }
      if (i1[ANCHOR[part]] > 3) { ivec3 t = a1; a1 = b1; b1 = t; for (int i = 0; i < 16; i++) if ((one >> i & 1) == 1) i1[i] = 7 - i1[i]; }
      put(2, 2); put(part, 6);
      for (int c = 0; c < 3; c++) { put(a0[c], 6); put(b0[c], 6); put(a1[c], 6); put(b1[c], 6); }
      put(p.x, 1); put(p.y, 1);
      for (int i = 0; i < 16; i++) put(i1[i], i == 0 || i == ANCHOR[part] ? 2 : 3);
      block = bits; return;
    }
  }
  if (i6[0] > 7) { ivec4 t = a6; a6 = b6; b6 = t; p6 = p6.yx; for (int i = 0; i < 16; i++) i6[i] = 15 - i6[i]; }
  put(64, 7);
  for (int c = 0; c < 4; c++) { put(a6[c], 7); put(b6[c], 7); }
  put(p6.x, 1); put(p6.y, 1);
  for (int i = 0; i < 16; i++) put(i6[i], i == 0 ? 3 : 4);
  block = bits;
}`;

// 边长不到这么多的不压：省不出多少，反而糊
const SMALLEST = 256;
// 带透明的贴图，像素不到这么多的也不压
const PLAIN_ALPHA = 1024 * 1024;

// 有没有带透明的块：mode 6 里透明度的两头写在第 49～62 位，不透明的块都是 127
function translucent(data) {
  const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
  for (let i = 0; i < data.length; i += 16) if ((data[i] & 127) === 64 && (view.getUint32(i + 4, true) >>> 17 & 0x3fff) !== 0x3fff) return true;
  return false;
}

export function createTextureSqueezer(renderer) {
  const gl = renderer.getContext(), supported = !!gl.getExtension('EXT_texture_compression_bptc');
  let scene, camera, material, quad, queue = Promise.resolve();
  const stats = {count: 0, before: 0, after: 0};

  function prepare() {
    if (scene) return;
    material = new RawShaderMaterial({
      glslVersion: GLSL3, vertexShader: VERTEX, fragmentShader: FRAGMENT, depthTest: false, depthWrite: false, blending: NoBlending,
      uniforms: {src: {value: null}, lod: {value: 0}, size: {value: [0, 0]}, origin: {value: [0, 0]}, srgb: {value: false}},
    });
    quad = new Mesh(new PlaneGeometry(2, 2), material); quad.frustumCulled = false;
    scene = new Scene(); scene.add(quad); camera = new OrthographicCamera(-1, 1, 1, -1, 0, 1);
  }

  function copyPlacing(to, from) {
    to.name = from.name; to.channel = from.channel; to.userData = {...from.userData}; to.wrapS = from.wrapS; to.wrapT = from.wrapT;
    to.offset.copy(from.offset); to.repeat.copy(from.repeat); to.center.copy(from.center); to.rotation = from.rotation;
    to.matrixAutoUpdate = from.matrixAutoUpdate; to.matrix.copy(from.matrix);
  }

  const fits = texture => {
    const image = texture?.image;
    return supported && !!image && !texture.isCompressedTexture && !texture.isDataTexture && !texture.isRenderTargetTexture &&
      !texture.isCanvasTexture && texture.format === RGBAFormat && texture.type === UnsignedByteType &&
      image.width % 4 === 0 && image.height % 4 === 0 && Math.min(image.width, image.height) >= SMALLEST;
  };

  async function encode(texture) {
    prepare();
    const {width, height} = texture.image;
    const mipped = texture.generateMipmaps && (texture.minFilter === LinearMipmapLinearFilter || texture.minFilter === LinearMipmapNearestFilter);
    const levels = []; let rows = 0;
    for (let l = 0, w = width, h = height; ; l++, w = Math.max(1, w >> 1), h = Math.max(1, h >> 1)) {
      const bw = Math.ceil(w / 4), bh = Math.ceil(h / 4);
      levels.push({w, h, bw, bh, y: rows}); rows += bh;
      if (!mipped || w === 1 && h === 1) break;
    }
    // 各级缩小图竖着排在一张里，一次读回来
    const target = new WebGLRenderTarget(width / 4, rows, {
      format: RGBAIntegerFormat, type: UnsignedIntType, internalFormat: 'RGBA32UI', minFilter: NearestFilter, magFilter: NearestFilter,
      wrapS: ClampToEdgeWrapping, wrapT: ClampToEdgeWrapping, depthBuffer: false, generateMipmaps: false,
    });
    const out = new Uint32Array(width / 4 * rows * 4);
    const before = {target: renderer.getRenderTarget(), auto: renderer.autoClear, xr: renderer.xr.enabled}, u = material.uniforms;
    try {
      renderer.autoClear = false; renderer.xr.enabled = false;
      u.src.value = texture; u.srgb.value = texture.colorSpace === SRGBColorSpace;
      levels.forEach((level, l) => {
        u.lod.value = l; u.size.value = [level.w, level.h]; u.origin.value = [0, level.y]; material.uniformsNeedUpdate = true;
        target.viewport.set(0, level.y, level.bw, level.bh); target.scissor.set(0, level.y, level.bw, level.bh); target.scissorTest = true;
        renderer.setRenderTarget(target); renderer.render(scene, camera);
      });
    } finally {
      renderer.setRenderTarget(before.target); renderer.autoClear = before.auto; renderer.xr.enabled = before.xr; u.src.value = null;
    }
    try { await readBack(target, width / 4, rows, out); } finally { target.dispose(); }
    const mipmaps = levels.map(({w, h, bw, bh, y}) => {
      const data = new Uint32Array(bw * bh * 4), stride = width;
      for (let r = 0; r < bh; r++) data.set(out.subarray((y + r) * stride, (y + r) * stride + bw * 4), r * bw * 4);
      return {data: new Uint8Array(data.buffer), width: w, height: h};
    });
    // 全是 0 的块不是合法的 BC7：没写出来就别用
    if (!mipmaps[0].data.some(v => v)) throw new Error('empty');
    // 睫毛、眼线这种又小又带透明边的：颜色和透明度挤在一个块里会发毛，占的也不多，留原样
    if (width * height < PLAIN_ALPHA && translucent(mipmaps[0].data)) return texture;
    const made = new CompressedTexture(mipmaps, width, height, RGBA_BPTC_Format, UnsignedByteType, texture.mapping,
      texture.wrapS, texture.wrapT, texture.magFilter, texture.minFilter, texture.anisotropy, texture.colorSpace);
    copyPlacing(made, texture); made.needsUpdate = true;
    stats.count++; stats.before += levels.reduce((n, l) => n + l.w * l.h * 4, 0); stats.after += levels.reduce((n, l) => n + l.bw * l.bh * 16, 0);
    return made;
  }

  // 显卡算完再取，不让页面干等
  async function readBack(target, w, h, out) {
    const buffer = gl.createBuffer(), before = renderer.getRenderTarget(); let sync;
    try {
      renderer.setRenderTarget(target);
      gl.bindBuffer(gl.PIXEL_PACK_BUFFER, buffer); gl.bufferData(gl.PIXEL_PACK_BUFFER, out.byteLength, gl.STREAM_READ);
      gl.readPixels(0, 0, w, h, gl.RGBA_INTEGER, gl.UNSIGNED_INT, 0);
      gl.bindBuffer(gl.PIXEL_PACK_BUFFER, null); renderer.setRenderTarget(before);
      sync = gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0); gl.flush();
      for (let i = 0; ; i++) {
        const state = gl.clientWaitSync(sync, 0, 0);
        if (state === gl.ALREADY_SIGNALED || state === gl.CONDITION_SATISFIED) break;
        if (state === gl.WAIT_FAILED || gl.isContextLost() || i > 2000) throw new Error('readback failed');
        await new Promise(done => setTimeout(done, 2));
      }
      gl.bindBuffer(gl.PIXEL_PACK_BUFFER, buffer); gl.getBufferSubData(gl.PIXEL_PACK_BUFFER, 0, out);
    } finally {
      gl.bindBuffer(gl.PIXEL_PACK_BUFFER, null); gl.deleteBuffer(buffer); if (sync) gl.deleteSync(sync);
    }
  }

  // 压好的那张；压不了的返回原来那张。原图由调用的人自己释放
  function squeeze(texture) {
    if (!fits(texture)) return Promise.resolve(texture);
    return queue = queue.then(() => encode(texture)).catch(error => {
      console.warn('[Textures] kept as is:', texture.name || '', error?.message || error); return texture;
    });
  }

  function release(texture) { texture.dispose(); texture.image?.close?.(); }

  // 同一张图、平铺或偏移不同的几张贴图：图共用一份，这些各留各的
  function alike(base, texture) {
    const made = base.clone();
    copyPlacing(made, texture); made.colorSpace = texture.colorSpace; made.anisotropy = texture.anisotropy; made.needsUpdate = true;
    return made;
  }

  // 一个模型用到的贴图全换掉
  async function squeezeMaterials(materials) {
    const uses = new Map(), bySource = new Map();
    for (const material of new Set(materials)) {
      const slots = Object.entries(material).concat(Object.entries(material.uniforms || {}).map(([key, uniform]) => [key, uniform?.value]));
      for (const [key, value] of slots) if (value?.isTexture && fits(value)) uses.set(value, (uses.get(value) || new Set()).add(material).add(key));
    }
    for (const [texture, places] of uses) {
      const base = bySource.get(texture.source), next = base ? alike(base, texture) : await squeeze(texture);
      if (next === texture) continue;
      bySource.set(texture.source, next);
      const keys = [...places].filter(place => typeof place === 'string');
      for (const material of [...places].filter(place => typeof place === 'object')) for (const key of keys) {
        if (material.uniforms?.[key]?.value === texture) material.uniforms[key].value = next;
        if (material[key] === texture) material[key] = next;
      }
    }
    // 压不了的那张可能和压过的共用一张图，所以最后才放原图
    for (const texture of uses.keys()) if (bySource.has(texture.source)) release(texture);
  }

  // 第一次用要编译一两秒（以后有缓存）：页面一打开就在后台先编译着
  function warm() {
    if (!supported) return Promise.resolve();
    prepare();
    const target = new WebGLRenderTarget(1, 1, {depthBuffer: false}), before = renderer.getRenderTarget();
    try { renderer.setRenderTarget(target); return renderer.compileAsync(scene, camera).catch(() => {}); } finally { renderer.setRenderTarget(before); target.dispose(); }
  }

  return {supported, stats, fits, warm, squeeze, squeezeMaterials, release};
}
