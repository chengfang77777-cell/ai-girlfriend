// Formant-aware audio lip sync engine: loudness drives jaw envelope, 4-band speech formants drive vowel shapes.
// The browser and Node regression tests intentionally use the same implementation.
(function(root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  else root.LipSync = api;
})(typeof window !== 'undefined' ? window : globalThis, function() {
  'use strict';

  const NAMES = Object.freeze(['aa', 'ih', 'oh', 'ou', 'ee']);
  // Tune here for speech/VRM responsiveness. RMS is measured on normalized PCM, times in seconds.
  const DEFAULT_CONFIG = Object.freeze({
    gateOpenRms: 0.013,
    gateCloseRms: 0.006,
    gateHoldSeconds: 0.032,
    fullScaleRms: 0.14,
    loudnessExponent: 0.65,
    attackSeconds: 0.022,
    releaseSeconds: 0.055,
    silenceReleaseSeconds: 0.038,
    shapeSeconds: 0.032,
    maxWeight: 0.78,
    caps: Object.freeze({ aa: 0.74, ih: 0.56, oh: 0.66, ou: 0.58, ee: 0.56 }),
  });

  const clamp = (value, min, max) => Math.max(min, Math.min(max, value));
  const approach = (value, target, dt, seconds) =>
    value + (target - value) * (1 - Math.exp(-dt / seconds));
  const emptyWeights = () => ({ aa: 0, ih: 0, oh: 0, ou: 0, ee: 0 });

  function createDriver(options = {}) {
    const config = { ...DEFAULT_CONFIG, ...options,
      caps: { ...DEFAULT_CONFIG.caps, ...options.caps } };
    const weights = emptyWeights();
    const shape = emptyWeights();
    const targetShape = emptyWeights();
    let envelope = 0;
    let gateOpen = false;
    let belowGateSeconds = 0;
    let shapeInitialized = false;

    function reset() {
      envelope = 0;
      gateOpen = false;
      belowGateSeconds = 0;
      shapeInitialized = false;
      for (const name of NAMES) weights[name] = shape[name] = targetShape[name] = 0;
    }

    function update(waveform, spectrumDb, sampleRate, deltaSeconds) {
      // Clamp only long stalls; normal 30/60/120 Hz updates follow identical time constants.
      const dt = clamp(Number.isFinite(deltaSeconds) ? deltaSeconds : 0, 0, 0.1);
      let mean = 0;
      let sumSquares = 0;
      for (const sample of waveform) mean += sample;
      mean = waveform.length ? mean / waveform.length : 0;
      for (const sample of waveform) sumSquares += (sample - mean) ** 2;
      const rms = waveform.length ? Math.sqrt(sumSquares / waveform.length) : 0;

      if (rms >= config.gateOpenRms) {
        gateOpen = true;
        belowGateSeconds = 0;
      } else if (rms < config.gateCloseRms) {
        belowGateSeconds += dt;
        if (belowGateSeconds >= config.gateHoldSeconds) gateOpen = false;
      } else {
        belowGateSeconds = 0;
      }

      const silent = !gateOpen || rms < config.gateCloseRms;
      const level = clamp((rms - config.gateCloseRms) /
        (config.fullScaleRms - config.gateCloseRms), 0, 1);
      const targetEnvelope = silent ? 0 : level ** config.loudnessExponent;
      const seconds = silent ? config.silenceReleaseSeconds :
        (targetEnvelope > envelope ? config.attackSeconds : config.releaseSeconds);
      envelope = approach(envelope, targetEnvelope, dt, seconds);
      if (silent && envelope < 0.0005) envelope = 0;

      if (!silent) {
        // Accumulate 4 speech-formant bands + upper sibilant band from linear FFT magnitudes.
        // Multi-band ratios distinguish vowels (/a/, /i/, /u/, /e/, /o/) far more accurately
        // than collapsing harmonics into a single spectral centroid.
        let eLow = 0;
        let eLowMid = 0;
        let eHighMid = 0;
        let eHigh = 0;
        let eSib = 0;
        let bandTotal = 0;
        const binSize = sampleRate / (2 * spectrumDb.length);
        for (let i = 1; i < spectrumDb.length; i++) {
          const frequency = i * binSize;
          if (frequency < 150 || frequency > 6500 || !Number.isFinite(spectrumDb[i])) continue;
          const amplitude = 10 ** (spectrumDb[i] / 20);
          bandTotal += amplitude;
          if (frequency < 500) eLow += amplitude;
          else if (frequency < 1100) eLowMid += amplitude;
          else if (frequency < 2200) eHighMid += amplitude;
          else if (frequency < 3800) eHigh += amplitude;
          else eSib += amplitude;
        }

        if (bandTotal > 1e-9) {
          const low = eLow / bandTotal;
          const lowMid = eLowMid / bandTotal;
          const highMid = eHighMid / bandTotal;
          const high = eHigh / bandTotal;
          const sib = eSib / bandTotal;
          // Heavy sibilants (s/sh/x/z/c) slightly restrain jaw drop so teeth stay closer.
          const jawScale = 1 - clamp((sib - 0.35) / 0.45, 0, 0.55);

          targetShape.ou = 0.72 * low + 0.14 * lowMid;
          targetShape.oh = (0.24 * low + 0.44 * lowMid) * (0.7 + 0.3 * jawScale);
          targetShape.aa = (0.12 * low + 0.74 * lowMid + 0.24 * highMid) * jawScale;
          targetShape.ee = 0.08 * low + 0.56 * highMid + 0.28 * high;
          targetShape.ih = 0.22 * highMid + 0.76 * high + 0.42 * sib;
        } else {
          targetShape.aa = 0.45;
          targetShape.oh = 0.22;
          targetShape.ih = 0.15;
          targetShape.ou = 0.10;
          targetShape.ee = 0.08;
        }

        const shapeSum = NAMES.reduce((sum, name) => sum + targetShape[name], 0);
        for (const name of NAMES) {
          const target = shapeSum > 1e-9 ? targetShape[name] / shapeSum : 0.2;
          shape[name] = shapeInitialized ? approach(shape[name], target, dt, config.shapeSeconds) : target;
        }
        shapeInitialized = true;
      }

      // Smooth the normalized shape independently from amplitude; this preserves the
      // combined budget even while moving between vowels. Caps may only reduce it.
      for (const name of NAMES) {
        weights[name] = Math.min(config.caps[name], shape[name] * envelope * config.maxWeight);
      }
      return weights;
    }

    return { update, reset, weights };
  }

  return { createDriver, DEFAULT_CONFIG, NAMES };
});
