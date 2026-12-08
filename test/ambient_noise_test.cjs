const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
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
      const chs = Array.from({ length: Math.max(1, channels) }, () => new Float32Array(length));
      return {
        numberOfChannels: chs.length,
        channels: chs.length,
        length,
        sampleRate,
        getChannelData(index = 0) {
          return chs[index] || chs[0];
        },
      };
    },
    createGain() {
      const g = makeGain();
      nodes.push(g);
      return g;
    },
    createBufferSource() {
      const s = {
        buffer: null,
        loop: false,
        started: false,
        stopped: false,
        connect() {},
        start() { this.started = true; },
        stop() { this.stopped = true; },
      };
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

function measureRms(buf, start = 0, end = buf.length) {
  let sumSq = 0;
  for (let i = start; i < end; i++) sumSq += buf[i] * buf[i];
  return Math.sqrt(sumSq / Math.max(1, end - start));
}

function measureLowBandRatio(buf, sampleRate) {
  // Simple one-pole LP at 300 Hz vs total RMS measures warmth / bass weight.
  const a = 1 - Math.exp((-2 * Math.PI * 300) / sampleRate);
  let y = 0;
  let lowSq = 0;
  let totalSq = 0;
  for (let i = 0; i < buf.length; i++) {
    y += a * (buf[i] - y);
    lowSq += y * y;
    totalSq += buf[i] * buf[i];
  }
  return lowSq / Math.max(1e-12, totalSq);
}

function measureDiffRms(buf) {
  let sumSq = 0;
  for (let i = 1; i < buf.length; i++) {
    const d = buf[i] - buf[i - 1];
    sumSq += d * d;
  }
  return Math.sqrt(sumSq / Math.max(1, buf.length - 1));
}

function pearsonCorrelation(a, b) {
  let dot = 0, normA = 0, normB = 0;
  for (let i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
    normA += a[i] * a[i];
    normB += b[i] * b[i];
  }
  return dot / Math.max(1e-12, Math.sqrt(normA * normB));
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

test('synthesized stereo ambient tracks have zero clipping, seamless loop boundaries, and stereo width', () => {
  const stats = {};
  for (const id of AmbientNoise.TRACKS) {
    const { left, right, sampleRate, length } = AmbientNoise.synthesizeTrackBuffer(id, 44100, 10);
    assert.equal(left.length, length);
    assert.equal(right.length, length);

    let peak = 0;
    for (let i = 0; i < length; i++) {
      assert.ok(Number.isFinite(left[i]) && Number.isFinite(right[i]), `${id} non-finite sample`);
      const a = Math.abs(left[i]);
      const b = Math.abs(right[i]);
      if (a > peak) peak = a;
      if (b > peak) peak = b;
    }

    const rmsL = measureRms(left);
    const rmsR = measureRms(right);
    const diffRmsL = measureDiffRms(left);
    const diffRmsR = measureDiffRms(right);
    const seamJumpL = Math.abs(left[0] - left[length - 1]);
    const seamJumpR = Math.abs(right[0] - right[length - 1]);
    const corr = pearsonCorrelation(left, right);
    const lowRatio = measureLowBandRatio(left, sampleRate);
    const crest = peak / Math.max(1e-6, rmsL);

    assert.ok(rmsL > 0.03 && rmsR > 0.03, `${id} too quiet: ${rmsL}`);
    assert.ok(peak <= 0.88, `${id} peak too hot / close to clip: ${peak}`);
    // Seam discontinuity must stay within normal sample-to-sample step envelope (no click).
    assert.ok(seamJumpL <= Math.max(diffRmsL * 5, rmsL * 0.6), `${id} seam jump L: ${seamJumpL} vs step ${diffRmsL}`);
    assert.ok(seamJumpR <= Math.max(diffRmsR * 5, rmsR * 0.6), `${id} seam jump R: ${seamJumpR} vs step ${diffRmsR}`);
    // True stereo decorrelation (L/R independent channels).
    assert.ok(Math.abs(corr) < 0.25, `${id} L/R correlation too high (sounds mono): ${corr}`);

    stats[id] = { rms: rmsL, peak, crest, lowRatio, corr };
  }

  // Distinct acoustic signatures per environment:
  // Fireplace hearth rumble carries noticeably heavier sub/low warmth than rain or forest canopy.
  assert.ok(stats.fireplace.lowRatio > stats.rain.lowRatio * 1.35,
    `fireplace lowRatio ${stats.fireplace.lowRatio} vs rain ${stats.rain.lowRatio}`);
  assert.ok(stats.fireplace.lowRatio > stats.forest.lowRatio * 1.25,
    `fireplace lowRatio ${stats.fireplace.lowRatio} vs forest ${stats.forest.lowRatio}`);

  // Wood crackles and rain droplets produce livelier micro-transients (crest factor) than gentle room murmur.
  assert.ok(stats.fireplace.crest > 4.2, `fireplace crest factor should reflect crackles: ${stats.fireplace.crest}`);
  assert.ok(stats.rain.crest > 3.6, `rain crest factor should reflect droplets: ${stats.rain.crest}`);

  // Ocean swells show strong slow envelope modulation between wave trough and wave crest over 10s.
  const ocean = AmbientNoise.synthesizeTrackBuffer('ocean', 44100, 10);
  const windowLen = 22050; // 0.5s windows
  let minWin = Infinity, maxWin = 0;
  for (let start = 0; start + windowLen <= ocean.length; start += windowLen) {
    const r = measureRms(ocean.left, start, start + windowLen);
    if (r < minWin) minWin = r;
    if (r > maxWin) maxWin = r;
  }
  assert.ok(maxWin / Math.max(1e-6, minWin) > 1.75,
    `ocean lacks rhythmic wave swell dynamics: min=${minWin}, max=${maxWin}`);
});

test('bundled real field-recording MP3 loops exist with valid headers and async fetch+decode caching works', async () => {
  const audioDir = path.join(__dirname, '../assets/web/audio');
  for (const id of AmbientNoise.TRACKS) {
    const file = path.join(audioDir, `${id}.mp3`);
    assert.ok(fs.existsSync(file), `missing ${id}.mp3`);
    const bytes = fs.readFileSync(file);
    assert.ok(bytes.length > 50 * 1024, `${id}.mp3 unexpectedly small: ${bytes.length}`);
    const hasId3 = bytes[0] === 0x49 && bytes[1] === 0x44 && bytes[2] === 0x33;
    const hasFrameSync = bytes[0] === 0xff && (bytes[1] & 0xe0) === 0xe0;
    assert.ok(hasId3 || hasFrameSync, `${id}.mp3 invalid MP3/ID3 header`);
    assert.equal(AmbientNoise.TRACK_FILES[id], `audio/${id}.mp3`);
  }

  let fetchCalls = 0;
  let decodeCalls = 0;
  let resolveFetch;
  const ctx = createFakeAudioContext();
  ctx.decodeAudioData = async arr => {
    decodeCalls++;
    return { numberOfChannels: 2, duration: arr.byteLength, _decoded: true };
  };
  const mixer = AmbientNoise.create({
    createContext: () => ctx,
    fetch: () => {
      fetchCalls++;
      return new Promise(r => { resolveFetch = r; });
    },
  });

  // Cancel before async load completes: source must not start
  mixer.setTrack('rain', true, 0.8);
  mixer.setTrack('rain', false);
  resolveFetch({ ok: true, arrayBuffer: async () => new ArrayBuffer(128) });
  await new Promise(r => setTimeout(r, 15));
  assert.equal(fetchCalls, 1);
  assert.equal(decodeCalls, 1);
  assert.equal(ctx._nodes.filter(n => n.started === true).length, 0);

  // Re-enabling reuses decoded cache without a second fetch
  mixer.setTrack('rain', true, 0.7);
  await new Promise(r => setTimeout(r, 15));
  assert.equal(fetchCalls, 1);
  assert.equal(ctx._nodes.filter(n => n.started === true && n.loop === true).length, 1);
});
