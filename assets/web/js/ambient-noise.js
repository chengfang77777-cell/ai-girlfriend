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

  function clamp01(value, fallback) {
    const n = Number(value);
    if (!Number.isFinite(n)) return fallback;
    return Math.max(0, Math.min(1, n));
  }

  function createPinkNoiseBuffer(ctx, seconds = 3) {
    const sampleRate = ctx.sampleRate || 44100;
    const length = Math.max(1024, Math.floor(sampleRate * seconds));
    const buffer = ctx.createBuffer(1, length, sampleRate);
    const data = buffer.getChannelData(0);
    let b0 = 0, b1 = 0, b2 = 0, b3 = 0, b4 = 0, b5 = 0, b6 = 0;
    for (let i = 0; i < length; i++) {
      const white = Math.random() * 2 - 1;
      b0 = 0.99886 * b0 + white * 0.0555179;
      b1 = 0.99332 * b1 + white * 0.0750759;
      b2 = 0.96900 * b2 + white * 0.1538520;
      b3 = 0.86650 * b3 + white * 0.3104856;
      b4 = 0.55000 * b4 + white * 0.5329522;
      b5 = -0.7616 * b5 - white * 0.0168980;
      data[i] = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362) * 0.05;
      b6 = white * 0.115926;
    }
    return buffer;
  }

  function createCrackleBuffer(ctx, seconds = 4) {
    const sampleRate = ctx.sampleRate || 44100;
    const length = Math.max(1024, Math.floor(sampleRate * seconds));
    const buffer = ctx.createBuffer(1, length, sampleRate);
    const data = buffer.getChannelData(0);
    for (let i = 0; i < length; i++) {
      data[i] = Math.random() < 0.0018 ? (Math.random() * 2 - 1) * 0.75 : 0;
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

    let ctx = null;
    let masterGain = null;
    let fadeGain = null;
    let pinkBuffer = null;
    let crackleBuffer = null;
    let masterVolume = 0.75;
    let timerTotalSec = 0;
    let timerRemainingSec = 0;
    let timerHandle = null;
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
        masterGain.connect(fadeGain);
        fadeGain.connect(ctx.destination);
      }
      return !!masterGain;
    }

    function setNodeGain(gainNode, value) {
      if (!gainNode?.gain) return;
      const now = ctx?.currentTime ?? 0;
      if (typeof gainNode.gain.setTargetAtTime === 'function') {
        gainNode.gain.setTargetAtTime(value, now, 0.08);
      } else {
        gainNode.gain.value = value;
      }
    }

    function startTrackNodes(id, volume) {
      if (!ensureAudio()) return;
      if (activeNodes.has(id)) {
        setNodeGain(activeNodes.get(id).gain, volume * 0.65);
        return;
      }
      pinkBuffer ??= createPinkNoiseBuffer(ctx);
      const gain = ctx.createGain();
      gain.gain.value = volume * 0.65;
      gain.connect(masterGain);

      const src = ctx.createBufferSource();
      src.buffer = pinkBuffer;
      src.loop = true;

      const cleanup = [];
      const makeFilter = (type, freq, q = 1.0) => {
        const filter = ctx.createBiquadFilter();
        filter.type = type;
        filter.frequency.value = freq;
        if (filter.Q) filter.Q.value = q;
        return filter;
      };

      if (id === 'rain') {
        const bp = makeFilter('bandpass', 1100, 0.65);
        src.connect(bp);
        bp.connect(gain);
      } else if (id === 'fireplace') {
        const lp = makeFilter('lowpass', 220, 0.7);
        src.connect(lp);
        lp.connect(gain);
        crackleBuffer ??= createCrackleBuffer(ctx);
        const crackleSrc = ctx.createBufferSource();
        crackleSrc.buffer = crackleBuffer;
        crackleSrc.loop = true;
        const crackleBp = makeFilter('bandpass', 3200, 1.8);
        const crackleGain = ctx.createGain();
        crackleGain.gain.value = 0.25;
        crackleSrc.connect(crackleBp);
        crackleBp.connect(crackleGain);
        crackleGain.connect(gain);
        crackleSrc.start(0);
        cleanup.push(() => { try { crackleSrc.stop(); } catch (_) {} });
      } else if (id === 'ocean') {
        const lp = makeFilter('lowpass', 420, 0.8);
        const waveGain = ctx.createGain();
        waveGain.gain.value = 0.65;
        const lfo = ctx.createOscillator();
        const lfoDepth = ctx.createGain();
        lfo.frequency.value = 0.14;
        lfoDepth.gain.value = 0.35;
        lfo.connect(lfoDepth);
        lfoDepth.connect(waveGain.gain);
        src.connect(lp);
        lp.connect(waveGain);
        waveGain.connect(gain);
        lfo.start(0);
        cleanup.push(() => { try { lfo.stop(); } catch (_) {} });
      } else if (id === 'cafe') {
        const bp = makeFilter('bandpass', 620, 0.55);
        src.connect(bp);
        bp.connect(gain);
      } else {
        const bp = makeFilter('bandpass', 850, 0.75);
        const windGain = ctx.createGain();
        windGain.gain.value = 0.7;
        const lfo = ctx.createOscillator();
        const lfoDepth = ctx.createGain();
        lfo.frequency.value = 0.22;
        lfoDepth.gain.value = 0.22;
        lfo.connect(lfoDepth);
        lfoDepth.connect(windGain.gain);
        src.connect(bp);
        bp.connect(windGain);
        windGain.connect(gain);
        lfo.start(0);
        cleanup.push(() => { try { lfo.stop(); } catch (_) {} });
      }
      src.start(0);
      cleanup.push(() => { try { src.stop(); } catch (_) {} });
      cleanup.push(() => { try { gain.disconnect(); } catch (_) {} });
      activeNodes.set(id, { gain, stop: () => cleanup.forEach(fn => fn()) });
    }

    function stopTrackNodes(id) {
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

  return { create, TRACKS };
});
