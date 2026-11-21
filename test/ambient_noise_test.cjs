const test = require('node:test');
const assert = require('node:assert/strict');
const AmbientNoise = require('../assets/web/js/ambient-noise.js');

function createFakeAudioContext() {
  const nodes = [];
  const makeGain = () => ({
    gain: {
      value: 1,
      setTargetAtTime(v) { this.value = v; },
    },
    connect() {},
    disconnect() {},
  });
  return {
    sampleRate: 44100,
    currentTime: 0,
    state: 'running',
    destination: {},
    resume: async () => {},
    createBuffer(channels, length, sampleRate) {
      const ch = new Float32Array(length);
      return { channels, length, sampleRate, getChannelData: () => ch };
    },
    createGain() {
      const g = makeGain();
      nodes.push(g);
      return g;
    },
    createBufferSource() {
      const s = { buffer: null, loop: false, started: false, stopped: false, connect() {}, start() { this.started = true; }, stop() { this.stopped = true; } };
      nodes.push(s);
      return s;
    },
    createBiquadFilter() {
      return { type: 'lowpass', frequency: { value: 400 }, Q: { value: 1 }, connect() {} };
    },
    createOscillator() {
      const o = { frequency: { value: 0.2 }, connect() {}, start() {}, stop() {} };
      nodes.push(o);
      return o;
    },
    _nodes: nodes,
  };
}

test('ambient noise tracks toggle, volume clamps to [0, 1], and stopAll resets', () => {
  const ctx = createFakeAudioContext();
  const mixer = AmbientNoise.create({ createContext: () => ctx });

  assert.equal(mixer.setTrack('rain', true, 0.8), true);
  assert.equal(mixer.setTrack('ocean', { enabled: true, volume: 1.5 }), true);
  assert.equal(mixer.setTrack('unknown_sound', true, 0.5), false);

  mixer.setMasterVolume(-0.2);
  let state = mixer.getState();
  assert.equal(state.tracks.rain.enabled, true);
  assert.equal(state.tracks.rain.volume, 0.8);
  assert.equal(state.tracks.ocean.volume, 1);
  assert.equal(state.masterVolume, 0);

  mixer.setMasterVolume(0.5);
  assert.equal(mixer.getState().masterVolume, 0.5);

  mixer.stopAll();
  state = mixer.getState();
  for (const id of AmbientNoise.TRACKS) {
    assert.equal(state.tracks[id].enabled, false);
  }
});

test('sleep timer fades out over final 60 seconds and stops all tracks at 0', () => {
  const ctx = createFakeAudioContext();
  let tickFn = null;
  let cleared = 0;
  const mixer = AmbientNoise.create({
    createContext: () => ctx,
    setInterval: fn => { tickFn = fn; return 42; },
    clearInterval: () => { cleared++; tickFn = null; },
  });

  mixer.setTrack('fireplace', true, 0.7);
  const total = mixer.setTimerMinutes(2);
  assert.equal(total, 120);
  assert.equal(typeof tickFn, 'function');

  // Step 60s: before last 60s window, fadeFactor stays 1
  for (let i = 0; i < 60; i++) tickFn();
  assert.equal(mixer.getState().timerRemainingSec, 60);
  assert.equal(mixer.getState().fadeFactor, 1);

  // Step 30s into fade window -> 30s left -> 0.5 fadeFactor
  for (let i = 0; i < 30; i++) tickFn();
  assert.equal(mixer.getState().timerRemainingSec, 30);
  assert.equal(mixer.getState().fadeFactor, 0.5);
  assert.equal(mixer.getState().tracks.fireplace.enabled, true);

  // Remaining 30s -> stops all and clears timer
  for (let i = 0; i < 30; i++) tickFn();
  assert.equal(cleared, 1);
  assert.equal(mixer.getState().tracks.fireplace.enabled, false);
  assert.equal(mixer.getState().timerRemainingSec, 0);
});
