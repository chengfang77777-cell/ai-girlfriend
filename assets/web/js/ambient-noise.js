// Cross-platform procedural Web Audio ambient noise mixer.
// Zero audio files required; exposes UMD API (window.ambientNoise in browser, module.exports in Node).
(function(root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else {
    root.AmbientNoise = api;
    root.ambientNoise = api.create();
  }
})(typeof window !== 'undefined' ? window : globalThis, function() {
  'use strict';

  const TRACKS = Object.freeze(['rain', 'fireplace', 'ocean', 'cafe', 'forest']);
  const TRACK_FILES = Object.freeze({
    rain: 'audio/rain.mp3',
    fireplace: 'audio/fireplace.mp3',
    ocean: 'audio/ocean.mp3',
    cafe: 'audio/cafe.mp3',
    forest: 'audio/forest.mp3',
  });
  const DEFAULT_SECONDS = 10;

  function clamp01(value, fallback) {
    const n = Number(value);
    if (!Number.isFinite(n)) return fallback;
    return Math.max(0, Math.min(1, n));
  }

  function createRng(seed) {
    let s = seed >>> 0;
    return function next() {
      s = (s + 0x6D2B79F5) | 0;
      let t = Math.imul(s ^ (s >>> 15), 1 | s);
      t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }

  // Soft cubic limiter so organic transients feel warm and never clip past [-0.9, 0.9].
  function softWarmth(x) {
    if (x >= 1.2) return 0.85;
    if (x <= -1.2) return -0.85;
    return 0.85 * Math.tanh(x / 0.85);
  }

  // First-order one-pole lowpass / highpass helpers for clean organic spectral sculpting.
  function createLowpass(cutoffHz, sampleRate) {
    const a = 1 - Math.exp((-2 * Math.PI * cutoffHz) / sampleRate);
    let y = 0;
    return x => (y += a * (x - y));
  }

  function createHighpass(cutoffHz, sampleRate) {
    const alpha = Math.exp((-2 * Math.PI * cutoffHz) / sampleRate);
    let prevX = 0;
    let prevY = 0;
    return x => {
      prevY = alpha * (prevY + x - prevX);
      prevX = x;
      return prevY;
    };
  }

  function createBandpass(centerHz, q, sampleRate) {
    const w0 = (2 * Math.PI * centerHz) / sampleRate;
    const alpha = Math.sin(w0) / (2 * Math.max(0.2, q));
    const b0 = alpha;
    const b2 = -alpha;
    const a0 = 1 + alpha;
    const a1 = -2 * Math.cos(w0);
    const a2 = 1 - alpha;
    const nb0 = b0 / a0, nb2 = b2 / a0, na1 = a1 / a0, na2 = a2 / a0;
    let x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    return x => {
      const y = nb0 * x + nb2 * x2 - na1 * y1 - na2 * y2;
      x2 = x1; x1 = x; y2 = y1; y1 = y;
      return y;
    };
  }

  function createPinkGenerator(rng) {
    let b0 = 0, b1 = 0, b2 = 0, b3 = 0, b4 = 0, b5 = 0, b6 = 0;
    return () => {
      const white = rng() * 2 - 1;
      b0 = 0.99886 * b0 + white * 0.0555179;
      b1 = 0.99332 * b1 + white * 0.0750759;
      b2 = 0.96900 * b2 + white * 0.1538520;
      b3 = 0.86650 * b3 + white * 0.3104856;
      b4 = 0.55000 * b4 + white * 0.5329522;
      b5 = -0.7616 * b5 - white * 0.0168980;
      const out = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362) * 0.11;
      b6 = white * 0.115926;
      return out;
    };
  }

  function createBrownGenerator(rng) {
    let acc = 0;
    return () => {
      const white = rng() * 2 - 1;
      acc = (acc + 0.025 * white) / 1.025;
      return acc * 3.4;
    };
  }

  // Equal-power overlap-add loop splice guarantees zero seam clicks and constant RMS across loop boundary.
  function overlapSpliceLoop(raw, targetLength, overlapSamples) {
    const out = new Float32Array(targetLength);
    for (let i = 0; i < overlapSamples; i++) {
      const phase = i / overlapSamples;
      const wIn = Math.sin(phase * Math.PI * 0.5);
      const wOut = Math.cos(phase * Math.PI * 0.5);
      out[i] = raw[i] * wIn + raw[targetLength + i] * wOut;
    }
    for (let i = overlapSamples; i < targetLength; i++) {
      out[i] = raw[i];
    }
    return out;
  }

  function addDampedGrain(buf, totalLen, startIdx, amp, freqHz, decaySec, sampleRate) {
    const maxN = Math.min(totalLen - startIdx, Math.floor(decaySec * sampleRate * 4.5));
    if (maxN <= 4) return;
    const w = (2 * Math.PI * freqHz) / sampleRate;
    const tau = Math.max(8, decaySec * sampleRate);
    for (let k = 0; k < maxN; k++) {
      const attack = Math.min(1, k / 6);
      const env = attack * Math.exp(-k / tau);
      buf[startIdx + k] += amp * env * Math.sin(w * k);
    }
  }

  function synthesizeRain(totalLen, sampleRate, rng, channelIndex) {
    const out = new Float32Array(totalLen);
    const pink = createPinkGenerator(rng);
    const brown = createBrownGenerator(rng);
    const lpBed = createLowpass(780, sampleRate);
    const hpBed = createHighpass(75, sampleRate);
    const bpPatter = createBandpass(2350, 0.65, sampleRate);
    const lpWarm = createLowpass(9200, sampleRate);
    const phaseShift = channelIndex * 1.9;

    // Layer 1 & 2: warm wide distant downpour + gentle silky roof patter
    for (let i = 0; i < totalLen; i++) {
      const t = i / sampleRate;
      const gust = 0.86 + 0.14 * Math.sin(2 * Math.PI * 0.08 * t + phaseShift)
        * Math.cos(2 * Math.PI * 0.05 * t + 0.7);
      const p = pink();
      const b = brown();
      const bed = hpBed(lpBed(b * 0.52 + p * 0.34));
      const patter = bpPatter(p) * 0.38;
      out[i] = lpWarm((bed + patter) * gust);
    }

    // Layer 3: multi-scale stochastic organic water droplets on leaves & eaves
    const durationSec = totalLen / sampleRate;
    const dropletCount = Math.floor(durationSec * 42);
    for (let d = 0; d < dropletCount; d++) {
      const idx = Math.floor(rng() * (totalLen - 2048));
      const stereoWeight = 0.35 + 0.65 * rng();
      const freq = 950 + rng() * 3100;
      const decay = 0.008 + rng() * 0.022;
      const amp = (0.04 + rng() * 0.11) * stereoWeight;
      addDampedGrain(out, totalLen, idx, amp, freq, decay, sampleRate);
    }
    return out;
  }

  function synthesizeFireplace(totalLen, sampleRate, rng, channelIndex) {
    const out = new Float32Array(totalLen);
    const brown = createBrownGenerator(rng);
    const pink = createPinkGenerator(rng);
    const lpHearth = createLowpass(145, sampleRate);
    const bpEmber = createBandpass(390, 0.85, sampleRate);
    const lpWarm = createLowpass(7800, sampleRate);
    const phaseShift = channelIndex * 2.1;

    // Layer 1 & 2: deep pulsing hearth rumble + low ember draft hiss
    for (let i = 0; i < totalLen; i++) {
      const t = i / sampleRate;
      const draft = 0.78 + 0.22 * Math.sin(2 * Math.PI * 0.27 * t + phaseShift)
        * Math.sin(2 * Math.PI * 0.11 * t + 0.4);
      const b = brown();
      const p = pink();
      const hearth = lpHearth(b * 0.82 + p * 0.22) * 0.95;
      const ember = bpEmber(p) * 0.24;
      out[i] = (hearth + ember) * draft;
    }

    // Layer 3: irregular crisp wood crackles, sparks, and resin pops
    const durationSec = totalLen / sampleRate;
    const crackleCount = Math.floor(durationSec * 22);
    const crackleBuf = new Float32Array(totalLen);
    const hpCrackle = createHighpass(1100, sampleRate);
    for (let c = 0; c < crackleCount; c++) {
      const idx = Math.floor(rng() * (totalLen - 2048));
      const isHeavyPop = rng() < 0.22;
      const amp = isHeavyPop ? (0.28 + rng() * 0.28) : (0.10 + rng() * 0.18);
      const decaySamples = Math.floor((isHeavyPop ? 0.007 : 0.003) * sampleRate);
      for (let k = 0; k < decaySamples && idx + k < totalLen; k++) {
        const env = Math.exp(-k / (decaySamples * 0.28));
        crackleBuf[idx + k] += amp * env * (rng() * 2 - 1);
      }
      if (isHeavyPop) {
        addDampedGrain(out, totalLen, idx, 0.09 + rng() * 0.08, 280 + rng() * 420, 0.015, sampleRate);
      }
    }
    for (let i = 0; i < totalLen; i++) {
      out[i] = lpWarm(out[i] + hpCrackle(crackleBuf[i]));
    }
    return out;
  }

  function synthesizeOcean(totalLen, sampleRate, rng, channelIndex) {
    const out = new Float32Array(totalLen);
    const pink = createPinkGenerator(rng);
    const brown = createBrownGenerator(rng);
    const lpUndertow = createLowpass(115, sampleRate);
    const lpSurf1 = createLowpass(320, sampleRate);
    const lpSurf2 = createLowpass(1250, sampleRate);
    const hpSurf = createHighpass(65, sampleRate);
    const phaseShift = channelIndex * 0.55;

    // Dual slow ocean wave cycles baked orthogonally into stereo image
    for (let i = 0; i < totalLen; i++) {
      const t = i / sampleRate;
      const w1 = 0.5 - 0.5 * Math.cos(2 * Math.PI * 0.1 * t + phaseShift);
      const waveShape = Math.pow(w1, 1.55); // steep shoreward wash, gentle retreat
      const secondary = 0.5 + 0.5 * Math.sin(2 * Math.PI * 0.2 * t + phaseShift * 1.7 + 1.1);
      const foamEnv = Math.pow(w1, 2.4) * (0.65 + 0.35 * secondary);

      const p = pink();
      const b = brown();
      const undertow = lpUndertow(b) * (0.42 + 0.38 * waveShape);
      const body = hpSurf(lpSurf1(p * 0.7 + b * 0.4)) * (0.28 + 0.72 * waveShape);
      const foam = (lpSurf2(p) - lpSurf1(p)) * (0.08 + 0.62 * foamEnv);
      out[i] = undertow + body + foam;
    }
    return out;
  }

  function synthesizeCafe(totalLen, sampleRate, rng, channelIndex) {
    const out = new Float32Array(totalLen);
    const pink = createPinkGenerator(rng);
    const brown = createBrownGenerator(rng);
    const lpRoom = createLowpass(320, sampleRate);
    const bpFormant1 = createBandpass(480 + channelIndex * 55, 2.4, sampleRate);
    const bpFormant2 = createBandpass(1120 - channelIndex * 90, 2.6, sampleRate);
    const bpFormant3 = createBandpass(1980 + channelIndex * 110, 3.0, sampleRate);
    const lpWarm = createLowpass(6500, sampleRate);
    const phaseShift = channelIndex * 2.4;

    // Layer 1 & 2: warm acoustic room air + indistinct conversational formant murmur
    for (let i = 0; i < totalLen; i++) {
      const t = i / sampleRate;
      const cadenceA = 0.52 + 0.48 * Math.sin(2 * Math.PI * 0.37 * t + phaseShift);
      const cadenceB = 0.52 + 0.48 * Math.sin(2 * Math.PI * 0.61 * t + phaseShift * 0.7 + 1.3);
      const b = brown();
      const p = pink();
      const room = lpRoom(b * 0.45 + p * 0.25);
      const voiceA = bpFormant1(p) * 1.05 * cadenceA + bpFormant2(p) * 0.85 * cadenceA;
      const voiceB = bpFormant3(pink()) * 0.56 * cadenceB;
      out[i] = room * 0.52 + (voiceA + voiceB) * 1.15;
    }

    // Layer 3: sparse, soft distant ceramic cup & spoon harmonic tinkles
    const clinkCount = Math.max(3, Math.floor((totalLen / sampleRate) * 0.7));
    for (let c = 0; c < clinkCount; c++) {
      const idx = Math.floor(rng() * (totalLen - 4096));
      const stereoBias = rng() < 0.5 ? (channelIndex === 0 ? 0.9 : 0.35) : (channelIndex === 1 ? 0.9 : 0.35);
      const baseFreq = 2200 + rng() * 1400;
      addDampedGrain(out, totalLen, idx, 0.06 * stereoBias, baseFreq, 0.045, sampleRate);
      addDampedGrain(out, totalLen, idx, 0.032 * stereoBias, baseFreq * 2.13, 0.03, sampleRate);
    }
    for (let i = 0; i < totalLen; i++) out[i] = lpWarm(out[i]);
    return out;
  }

  function synthesizeForest(totalLen, sampleRate, rng, channelIndex) {
    const out = new Float32Array(totalLen);
    const pink = createPinkGenerator(rng);
    const brown = createBrownGenerator(rng);
    const lpGround = createLowpass(220, sampleRate);
    const bpCanopy = createBandpass(680 + channelIndex * 95, 0.8, sampleRate);
    const bpLeaves = createBandpass(2850 - channelIndex * 180, 1.2, sampleRate);
    const lpWarm = createLowpass(8500, sampleRate);
    const phaseShift = channelIndex * 1.4;

    // Layer 1 & 2: drifting woodland breeze through pine canopy + soft leaf rustle
    for (let i = 0; i < totalLen; i++) {
      const t = i / sampleRate;
      const breeze = 0.68 + 0.32 * Math.sin(2 * Math.PI * 0.13 * t + phaseShift);
      const leafGust = 0.45 + 0.55 * Math.pow(0.5 + 0.5 * Math.sin(2 * Math.PI * 0.21 * t + phaseShift + 0.8), 1.6);
      const p = pink();
      const b = brown();
      const earth = lpGround(b) * 0.19;
      const canopy = bpCanopy(p) * 1.12 * breeze;
      const leaves = bpLeaves(p) * 0.52 * leafGust;
      out[i] = earth + canopy + leaves;
    }

    // Layer 3: sparse distant melodic birdsong notes with gentle FM glide & Hanning envelope
    const chirpEvents = Math.max(3, Math.floor((totalLen / sampleRate) * 0.55));
    for (let e = 0; e < chirpEvents; e++) {
      const start = Math.floor(rng() * (totalLen - Math.floor(sampleRate * 0.4)));
      const stereo = (e % 2 === channelIndex) ? 0.85 : 0.35;
      const syllables = 2 + Math.floor(rng() * 2);
      const f0 = 2450 + rng() * 1450;
      for (let s = 0; s < syllables; s++) {
        const sStart = start + Math.floor(s * 0.11 * sampleRate);
        const sLen = Math.floor((0.055 + rng() * 0.03) * sampleRate);
        if (sStart + sLen >= totalLen) break;
        const glide = (rng() < 0.65 ? 1 : -1) * (220 + rng() * 340);
        let phase = 0;
        for (let k = 0; k < sLen; k++) {
          const u = k / sLen;
          const win = 0.5 * (1 - Math.cos(2 * Math.PI * u));
          const freq = f0 + glide * u;
          phase += (2 * Math.PI * freq) / sampleRate;
          out[sStart + k] += 0.042 * stereo * win * Math.sin(phase);
        }
      }
    }
    for (let i = 0; i < totalLen; i++) out[i] = lpWarm(out[i]);
    return out;
  }

  const SYNTHS = {
    rain: synthesizeRain,
    fireplace: synthesizeFireplace,
    ocean: synthesizeOcean,
    cafe: synthesizeCafe,
    forest: synthesizeForest,
  };

  function synthesizeTrackBuffer(id, sampleRate = 44100, seconds = DEFAULT_SECONDS) {
    const synth = SYNTHS[id] || synthesizeRain;
    const length = Math.max(2048, Math.floor(sampleRate * seconds));
    const overlap = Math.min(Math.floor(length * 0.25), Math.floor(sampleRate * 1.2));
    const rawLen = length + overlap;
    const trackSeed = (TRACKS.indexOf(id) + 1) * 13379;

    const channels = [0, 1].map(ch => {
      const rng = createRng(trackSeed + ch * 7919);
      const raw = synth(rawLen, sampleRate, rng, ch);
      const spliced = overlapSpliceLoop(raw, length, overlap);
      for (let i = 0; i < length; i++) {
        spliced[i] = softWarmth(spliced[i]);
      }
      return spliced;
    });

    return { left: channels[0], right: channels[1], sampleRate, length };
  }

  function buildAudioBuffer(ctx, id) {
    const sampleRate = ctx.sampleRate || 44100;
    const { left, right, length } = synthesizeTrackBuffer(id, sampleRate, DEFAULT_SECONDS);
    const buffer = ctx.createBuffer(2, length, sampleRate);
    buffer.getChannelData(0).set(left);
    if ((buffer.numberOfChannels ?? 2) > 1) {
      buffer.getChannelData(1).set(right);
    }
    return buffer;
  }

  function create(options = {}) {
    const env = typeof window !== 'undefined' ? window : globalThis;
    const setIntervalFn = options.setInterval || (fn => env.setInterval?.(fn, 1000) ?? null);
    const clearIntervalFn = options.clearInterval || (id => { if (id != null) env.clearInterval?.(id); });
    const createContext = options.createContext || (() => {
      const AudioCtx = env.AudioContext || env.webkitAudioContext;
      return AudioCtx ? new AudioCtx() : null;
    });
    const fetchFn = options.fetch !== undefined
      ? options.fetch
      : (typeof env.fetch === 'function' ? (...args) => env.fetch(...args) : null);

    let ctx = null;
    let masterGain = null;
    let fadeGain = null;
    let warmthFilter = null;
    let masterVolume = 0.75;
    let timerTotalSec = 0;
    let timerRemainingSec = 0;
    let timerHandle = null;
    const trackBuffers = new Map();
    const pendingLoads = new Map();
    const loadTokens = new Map();
    const activeNodes = new Map();
    const state = {};
    for (const id of TRACKS) state[id] = { enabled: false, volume: 0.6 };

    function ensureAudio() {
      if (!ctx) ctx = createContext();
      if (!ctx) return false;
      if (ctx.state === 'suspended' && typeof ctx.resume === 'function') {
        void Promise.resolve(ctx.resume()).catch(() => {});
      }
      if (!masterGain && typeof ctx.createGain === 'function') {
        fadeGain = ctx.createGain();
        fadeGain.gain.value = 1;
        masterGain = ctx.createGain();
        masterGain.gain.value = masterVolume;
        if (typeof ctx.createBiquadFilter === 'function') {
          warmthFilter = ctx.createBiquadFilter();
          warmthFilter.type = 'lowpass';
          warmthFilter.frequency.value = 11500;
          if (warmthFilter.Q) warmthFilter.Q.value = 0.7;
          masterGain.connect(warmthFilter);
          warmthFilter.connect(fadeGain);
        } else {
          masterGain.connect(fadeGain);
        }
        fadeGain.connect(ctx.destination);
      }
      return !!masterGain;
    }

    function setNodeGain(gainNode, value) {
      if (!gainNode?.gain) return;
      const now = ctx?.currentTime ?? 0;
      if (typeof gainNode.gain.setTargetAtTime === 'function') {
        gainNode.gain.setTargetAtTime(value, now, 0.12);
      } else {
        gainNode.gain.value = value;
      }
    }

    function playTrackBuffer(id, buffer, isRecorded) {
      if (!state[id].enabled || activeNodes.has(id) || !masterGain) return;
      if (ctx.state === 'suspended' && typeof ctx.resume === 'function') {
        void Promise.resolve(ctx.resume()).catch(() => {});
      }
      const gain = ctx.createGain();
      const targetVol = state[id].volume * (isRecorded ? 0.85 : 0.72);
      const now = ctx?.currentTime ?? 0;
      if (ctx.state === 'running' && now > 0 && typeof gain.gain?.setTargetAtTime === 'function') {
        gain.gain.value = 0.001;
        gain.gain.setTargetAtTime(targetVol, now, 0.14);
      } else if (gain.gain) {
        gain.gain.value = targetVol;
      }
      gain.connect(masterGain);

      const src = ctx.createBufferSource();
      src.buffer = buffer;
      src.loop = true;

      const cleanup = [];
      const attachLfo = (targetParam, hz, depthVal) => {
        if (typeof ctx.createOscillator !== 'function' || !targetParam) return;
        const lfo = ctx.createOscillator();
        const depth = ctx.createGain();
        lfo.frequency.value = hz;
        depth.gain.value = depthVal;
        lfo.connect(depth);
        depth.connect(targetParam);
        lfo.start(0);
        cleanup.push(() => { try { lfo.stop(); } catch (_) {} });
      };

      // Real stereo recordings already carry natural room/wave dynamics; only apply LFO filters on procedural fallback.
      if (!isRecorded && id === 'ocean' && typeof ctx.createBiquadFilter === 'function') {
        const surfFilter = ctx.createBiquadFilter();
        surfFilter.type = 'lowpass';
        surfFilter.frequency.value = 820;
        if (surfFilter.Q) surfFilter.Q.value = 0.75;
        const waveGain = ctx.createGain();
        waveGain.gain.value = 0.85;
        attachLfo(waveGain.gain, 0.085, 0.15);
        attachLfo(surfFilter.frequency, 0.085, 360);
        src.connect(surfFilter);
        surfFilter.connect(waveGain);
        waveGain.connect(gain);
      } else if (!isRecorded && (id === 'forest' || id === 'rain')) {
        const breathGain = ctx.createGain();
        breathGain.gain.value = 0.92;
        attachLfo(breathGain.gain, id === 'forest' ? 0.11 : 0.07, 0.08);
        src.connect(breathGain);
        breathGain.connect(gain);
      } else if (!isRecorded && id === 'fireplace') {
        const draftGain = ctx.createGain();
        draftGain.gain.value = 0.93;
        attachLfo(draftGain.gain, 0.29, 0.07);
        src.connect(draftGain);
        draftGain.connect(gain);
      } else {
        src.connect(gain);
      }

      src.start(0);
      cleanup.push(() => { try { src.stop(); } catch (_) {} });
      cleanup.push(() => { try { gain.disconnect(); } catch (_) {} });
      activeNodes.set(id, {
        gain,
        isRecorded: !!isRecorded,
        stop: () => cleanup.forEach(fn => fn()),
      });
    }

    function startTrackNodes(id, volume) {
      if (!ensureAudio()) return;
      if (activeNodes.has(id)) {
        const entry = activeNodes.get(id);
        setNodeGain(entry.gain, volume * (entry.isRecorded ? 0.85 : 0.72));
        return;
      }
      const cached = trackBuffers.get(id);
      if (cached) {
        playTrackBuffer(id, cached.buffer, cached.isRecorded);
        return;
      }

      const token = (loadTokens.get(id) || 0) + 1;
      loadTokens.set(id, token);
      const url = TRACK_FILES[id];
      if (url && typeof fetchFn === 'function' && typeof ctx.decodeAudioData === 'function') {
        let loader = pendingLoads.get(id);
        if (!loader) {
          loader = Promise.resolve(fetchFn(url))
            .then(res => {
              if (!res || (res.ok === false)) throw new Error('HTTP ' + (res?.status ?? 'error'));
              return res.arrayBuffer();
            })
            .then(arr => ctx.decodeAudioData(arr))
            .then(decoded => {
              pendingLoads.delete(id);
              const entry = { buffer: decoded, isRecorded: true };
              trackBuffers.set(id, entry);
              return entry;
            })
            .catch(() => {
              pendingLoads.delete(id);
              const entry = { buffer: buildAudioBuffer(ctx, id), isRecorded: false };
              trackBuffers.set(id, entry);
              return entry;
            });
          pendingLoads.set(id, loader);
        }
        loader.then(entry => {
          if (!state[id].enabled || loadTokens.get(id) !== token) return;
          playTrackBuffer(id, entry.buffer, entry.isRecorded);
        });
        return;
      }

      const fb = { buffer: buildAudioBuffer(ctx, id), isRecorded: false };
      trackBuffers.set(id, fb);
      playTrackBuffer(id, fb.buffer, false);
    }

    function stopTrackNodes(id) {
      loadTokens.set(id, (loadTokens.get(id) || 0) + 1);
      const entry = activeNodes.get(id);
      if (!entry) return;
      entry.stop();
      activeNodes.delete(id);
    }

    function setTrack(id, enabledOrOpts, volumeArg) {
      if (!TRACKS.includes(id)) return false;
      const current = state[id];
      let nextEnabled = current.enabled;
      let nextVolume = current.volume;
      if (enabledOrOpts && typeof enabledOrOpts === 'object') {
        if ('enabled' in enabledOrOpts) nextEnabled = !!enabledOrOpts.enabled;
        if ('volume' in enabledOrOpts) nextVolume = clamp01(enabledOrOpts.volume, nextVolume);
      } else {
        if (enabledOrOpts !== undefined) nextEnabled = !!enabledOrOpts;
        if (volumeArg !== undefined) nextVolume = clamp01(volumeArg, nextVolume);
      }
      current.enabled = nextEnabled;
      current.volume = nextVolume;
      if (nextEnabled) startTrackNodes(id, nextVolume);
      else stopTrackNodes(id);
      return true;
    }

    function setMasterVolume(value) {
      masterVolume = clamp01(value, masterVolume);
      setNodeGain(masterGain, masterVolume);
      return masterVolume;
    }

    function clearTimer() {
      if (timerHandle != null) {
        clearIntervalFn(timerHandle);
        timerHandle = null;
      }
      timerTotalSec = 0;
      timerRemainingSec = 0;
      setNodeGain(fadeGain, 1);
    }

    function tickTimer() {
      if (timerRemainingSec <= 0) return;
      timerRemainingSec -= 1;
      const fadeWindow = Math.min(60, timerTotalSec);
      if (fadeWindow > 0 && timerRemainingSec < fadeWindow) {
        setNodeGain(fadeGain, Math.max(0, timerRemainingSec / fadeWindow));
      }
      if (timerRemainingSec <= 0) {
        stopAll();
      }
    }

    function setTimerMinutes(minutes) {
      clearTimer();
      const mins = Number(minutes);
      if (!Number.isFinite(mins) || mins <= 0) return 0;
      timerTotalSec = Math.round(mins * 60);
      timerRemainingSec = timerTotalSec;
      timerHandle = setIntervalFn(tickTimer);
      return timerTotalSec;
    }

    function stopAll() {
      clearTimer();
      for (const id of TRACKS) {
        state[id].enabled = false;
        stopTrackNodes(id);
      }
    }

    function getState() {
      const tracks = {};
      for (const id of TRACKS) tracks[id] = { ...state[id] };
      return {
        masterVolume,
        timerRemainingSec,
        fadeFactor: fadeGain?.gain?.value ?? 1,
        tracks,
      };
    }

    return {
      setTrack,
      setMasterVolume,
      setTimerMinutes,
      tickTimer,
      stopAll,
      getState,
    };
  }

  return { create, TRACKS, TRACK_FILES, synthesizeTrackBuffer };
});
