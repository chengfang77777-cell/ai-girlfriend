const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const read = name => fs.readFileSync(path.join(__dirname, '../assets/web', name), 'utf8');
const source = read('js/gpu-textures.js');
const html = read('vrm_viewer.html');
const room = read('js/room-scene.js');

// 页面里是模块，这里换掉 three，只测“哪张压、哪张不压、换完有没有漏放”
function load({supported = true, fail = false} = {}) {
  const body = source.replace(/import \{[\s\S]*?\} from 'three';/, '').replace('export function', 'function');
  const made = [];
  class Vec { copy() { return this; } }
  class CompressedTexture {
    constructor(mipmaps, width, height) { Object.assign(this, {mipmaps, image: {width, height}, isTexture: true, isCompressedTexture: true, offset: new Vec(), repeat: new Vec(), center: new Vec(), matrix: new Vec(), userData: {}, source: {}}); made.push(this); }
    clone() { return new CompressedTexture(this.mipmaps, this.image.width, this.image.height); }
  }
  class Plain { constructor() { this.viewport = this.scissor = {set() {}}; } add() {} dispose() {} }
  const gl = {getExtension: () => supported, createBuffer() {}, bindBuffer() {}, bufferData() {}, readPixels() {}, fenceSync: () => ({}), flush() {}, deleteBuffer() {}, deleteSync() {}, clientWaitSync: () => 1,
    ALREADY_SIGNALED: 1, WAIT_FAILED: 3, isContextLost: () => false, getBufferSubData: (_, __, out) => { if (!fail) out.fill(0xffffffff); }};
  const renderer = {getContext: () => gl, getRenderTarget: () => null, setRenderTarget() {}, render() {}, xr: {}};
  const names = {ClampToEdgeWrapping: 1, CompressedTexture, GLSL3: 1, LinearMipmapLinearFilter: 1008, LinearMipmapNearestFilter: 1007, Mesh: Plain, NearestFilter: 1, OrthographicCamera: Plain, PlaneGeometry: Plain,
    RawShaderMaterial: class { constructor(o) { Object.assign(this, o); } }, RGBAIntegerFormat: 1, RGBA_BPTC_Format: 2, RGBAFormat: 1023, Scene: Plain, SRGBColorSpace: 'srgb', UnsignedByteType: 1009, UnsignedIntType: 1014, WebGLRenderTarget: Plain, NoBlending: 0};
  const create = new Function(...Object.keys(names), 'console', body + '\nreturn createTextureSqueezer;')(...Object.values(names), {warn() {}});
  return {squeezer: create(renderer), made};
}
const texture = (width, height, more = {}) => ({isTexture: true, image: {width, height, closed: 0, close() { this.closed++; }}, format: 1023, type: 1009, generateMipmaps: true, minFilter: 1008, colorSpace: 'srgb',
  offset: {}, repeat: {}, center: {}, matrix: {}, userData: {}, source: {}, disposed: 0, dispose() { this.disposed++; }, ...more});

test('够大、边长是 4 的倍数的才压；小图、画布、数据贴图原样用', () => {
  const {squeezer} = load();
  assert.equal(squeezer.fits(texture(2048, 2048)), true);
  assert.equal(squeezer.fits(texture(1480, 920)), true);
  assert.equal(squeezer.fits(texture(8, 8)), false);
  assert.equal(squeezer.fits(texture(1022, 1022)), false);
  assert.equal(squeezer.fits(texture(1024, 1024, {isCanvasTexture: true})), false);
  assert.equal(squeezer.fits(texture(1024, 1024, {isDataTexture: true})), false);
  assert.equal(squeezer.fits(null), false);
});

test('显卡不支持、或者压出来是空的：还用原来那张，不报错', async () => {
  const big = texture(1024, 1024);
  assert.equal(await load({supported: false}).squeezer.squeeze(big), big);
  assert.equal(await load({fail: true}).squeezer.squeeze(big), big);
  assert.equal(big.disposed, 0);
});

test('一张图几处用只压一次，材质的每个槽都换上，原图放掉', async () => {
  const {squeezer, made} = load(), a = texture(1024, 1024), small = texture(8, 8);
  const one = {map: a, uniforms: {map: {value: a}, shadeMultiplyTexture: {value: a}}}, two = {uniforms: {map: {value: a}, matcap: {value: small}}};
  await squeezer.squeezeMaterials([one, two, one]);
  assert.equal(made.length, 1);
  for (const got of [one.map, one.uniforms.map.value, one.uniforms.shadeMultiplyTexture.value, two.uniforms.map.value]) assert.equal(got, made[0]);
  assert.equal(two.uniforms.matcap.value, small);
  assert.equal(a.disposed, 1); assert.equal(a.image.closed, 1); assert.equal(small.disposed, 0);
});

test('各级缩小图一直到 1×1，总量是原来的四分之一左右', async () => {
  const {squeezer, made} = load();
  await squeezer.squeeze(texture(1024, 1024));
  assert.equal(made[0].mipmaps.length, 11);
  assert.equal(made[0].mipmaps[0].data.length, 1024 * 1024);
  assert.equal(made[0].mipmaps[10].data.length, 16);
  assert.ok(squeezer.stats.after / squeezer.stats.before < .2502);
});

test('页面在人物进场前、房间贴图进场前换好', () => {
  assert.ok(html.indexOf('await textureSqueezer.squeezeMaterials(_materialsOf(vrm))') < html.indexOf('await _warmUp(vrm, () => seq === _modelLoads)'));
  assert.match(html, /scene, squeezer: textureSqueezer/);
  assert.match(room, /if \(!squeezer\) return resolve\(t\)/);
  assert.match(room, /if \(made !== t\) squeezer\.release\(t\)/);
});
