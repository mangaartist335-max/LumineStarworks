// MoneyBeats pitch shifter for the web Studio (an AudioWorklet).
//
// Changes pitch without changing tempo, so it combines with the browser's
// own speed control (which keeps pitch). Two steps, the way studio pitch
// shifters do it:
//
//  1. A phase-locked phase vocoder (after Laroche & Dolson) stretches the
//     song in time by the pitch factor without changing its pitch. Every
//     ~20 ms it finds each note's spectral peak and carries the peak's
//     phase on smoothly, locking the bins around it to the peak, so held
//     notes stay steady instead of wobbling. Drum hits take their phases
//     straight from the song so they stay punchy.
//  2. A windowed-sinc resampler plays the stretched sound back faster or
//     slower by the same factor, which brings the length back and moves
//     the pitch. Anything that would land above the audible range is
//     filtered out first, so high notes never fold back as harsh noise.
//
// At exactly 0 semitones the phases glide back to the song's own and the
// output is the untouched song (just delayed by ~85 ms), so moving the
// slider through 0 never skips, repeats or clicks. Left and right are
// packed into one complex FFT (left real, right imaginary), so stereo costs
// the same as mono. Works across the Studio's full range, from -12 to +12
// semitones (pitch factor 0.5 to 2.0).

const TWO_PI = 2 * Math.PI;

function princarg(x) {
  return x - TWO_PI * Math.round(x / TWO_PI);
}

// Resampler: 32-tap Kaiser-windowed sinc (about 75 dB of image rejection
// for sound kept below 85% of the Nyquist frequency), 256 sub-sample
// phases with linear interpolation between them.
const TAPS = 32;
const HALF = TAPS / 2;
const PHASES = 256;

function besselI0(x) {
  let sum = 1;
  let term = 1;
  for (let k = 1; k < 40; k++) {
    term *= (x / (2 * k)) * (x / (2 * k));
    sum += term;
    if (term < 1e-12 * sum) break;
  }
  return sum;
}

function buildKernel() {
  const beta = 7.3;
  const table = new Float64Array((PHASES + 1) * TAPS);
  const norm = besselI0(beta);
  for (let p = 0; p <= PHASES; p++) {
    const frac = p / PHASES;
    let sum = 0;
    for (let m = 0; m < TAPS; m++) {
      // Tap m reads sample (i0 - HALF + 1 + m); its distance from the
      // read position i0 + frac:
      const t = m - (HALF - 1) - frac;
      const x = t / HALF;
      const w = Math.abs(x) >= 1 ? 0 : besselI0(beta * Math.sqrt(1 - x * x)) / norm;
      const s = t === 0 ? 1 : Math.sin(Math.PI * t) / (Math.PI * t);
      table[p * TAPS + m] = s * w;
      sum += s * w;
    }
    for (let m = 0; m < TAPS; m++) table[p * TAPS + m] /= sum;
  }
  return table;
}

class ChannelState {
  constructor(bins) {
    // This frame's spectrum and the last one's (complex), with magnitudes.
    this.xr = new Float64Array(bins);
    this.xi = new Float64Array(bins);
    this.pr = new Float64Array(bins);
    this.pi = new Float64Array(bins);
    this.mag = new Float64Array(bins);
    this.prevMag = new Float64Array(bins);
    this.outRe = new Float64Array(bins);
    this.outIm = new Float64Array(bins);
    // For each bin, the peak whose region it belonged to (-1: none), this
    // frame and the one before, and each peak's synthesised phase.
    this.peakOf = new Int32Array(bins).fill(-1);
    this.prevPeakOf = new Int32Array(bins).fill(-1);
    this.peakPhase = new Float64Array(bins);
    this.prevPeakPhase = new Float64Array(bins);
    this.peaks = new Int32Array(bins);
  }
}

class MoneyBeatsPitchShifter extends AudioWorkletProcessor {
  static get parameterDescriptors() {
    return [
      {
        name: 'pitch',
        defaultValue: 1,
        minValue: 0.25,
        maxValue: 4,
        automationRate: 'k-rate',
      },
    ];
  }

  constructor(options) {
    super();
    const o = (options && options.processorOptions) || {};
    // ~85 ms frames at 44.1/48 kHz: fine enough to separate bass notes.
    const size = o.fftSize || (sampleRate > 64000 ? 8192 : 4096);
    this.N = size;
    this.H = size / 2;
    this.hop = size / 4;
    this.maskN = size - 1;
    this.S = 4 * size;
    this.maskS = this.S - 1;

    this.win = new Float64Array(size);
    for (let i = 0; i < size; i++) {
      this.win[i] = 0.5 - 0.5 * Math.cos((TWO_PI * i) / size);
    }
    this.cos = new Float64Array(size / 2);
    this.sin = new Float64Array(size / 2);
    for (let i = 0; i < size / 2; i++) {
      this.cos[i] = Math.cos((TWO_PI * i) / size);
      this.sin[i] = Math.sin((TWO_PI * i) / size);
    }
    const bits = Math.round(Math.log2(size));
    this.rev = new Uint32Array(size);
    for (let i = 0; i < size; i++) {
      let r = 0;
      for (let b = 0; b < bits; b++) r |= ((i >> b) & 1) << (bits - 1 - b);
      this.rev[i] = r;
    }
    this.re = new Float64Array(size);
    this.im = new Float64Array(size);
    this.kernel = buildKernel();
    this.taps = new Float64Array(TAPS);

    // The latest N input samples.
    this.inL = new Float64Array(size);
    this.inR = new Float64Array(size);
    // The time-stretched sound, overlap-added frame by frame.
    this.stL = new Float64Array(this.S);
    this.stR = new Float64Array(this.S);
    this.next = 0; // where the next frame starts in the stretched sound
    this.complete = 0; // stretched samples before this are final
    this.readPos = 0; // where the resampler reads the stretched sound
    this.n = 0; // input samples so far
    this.lastFrameAt = -1;
    this.unityFrames = 0;
    this.left = new ChannelState(this.H + 1);
    this.right = new ChannelState(this.H + 1);
  }

  process(inputs, outputs, parameters) {
    const output = outputs[0];
    if (!output || output.length === 0) return true;
    const input = inputs[0];
    // A mono song feeds both speakers.
    const srcL = input && input.length > 0 ? input[0] : null;
    const srcR = input && input.length > 1 ? input[1] : srcL;
    const pitch = Math.min(2, Math.max(0.5, parameters.pitch[0]));
    const unity = Math.abs(pitch - 1) < 1e-4;
    const frames = output[0].length;
    const outL = output[0];
    const outR = output.length > 1 ? output[1] : null;
    const { stL, stR, maskS, kernel, taps } = this;

    // At 0 semitones, read whole samples: an exact delay, no filtering.
    if (unity) this.readPos = Math.round(this.readPos);

    for (let i = 0; i < frames; i++) {
      const w = this.n & this.maskN;
      this.inL[w] = srcL ? srcL[i] : 0;
      this.inR[w] = srcR ? srcR[i] : 0;

      const base = Math.floor(this.readPos);
      while (base + HALF >= this.complete) this.frame(pitch, unity);

      let yl;
      let yr;
      const frac = this.readPos - base;
      if (frac === 0) {
        yl = stL[base & maskS];
        yr = stR[base & maskS];
      } else {
        const f = frac * PHASES;
        const p0 = Math.floor(f);
        const t = f - p0;
        const a = p0 * TAPS;
        const b = a + TAPS;
        for (let m = 0; m < TAPS; m++) {
          taps[m] = kernel[a + m] + (kernel[b + m] - kernel[a + m]) * t;
        }
        yl = 0;
        yr = 0;
        const first = base - HALF + 1;
        for (let m = 0; m < TAPS; m++) {
          const idx = (first + m) & maskS;
          yl += stL[idx] * taps[m];
          yr += stR[idx] * taps[m];
        }
      }
      outL[i] = yl;
      if (outR) outR[i] = yr;
      this.readPos += unity ? 1 : pitch;
      this.n++;
    }
    for (let ch = 2; ch < output.length; ch++) output[ch].set(outL);
    return true;
  }

  // Analyses the latest N input samples and adds one stretched frame.
  frame(pitch, unity) {
    const { N, H, re, im, win } = this;
    // The input moved on this much since the last frame; the frame is
    // laid down one fixed hop later, which stretches time by the factor.
    const now = this.n;
    const advance = this.lastFrameAt < 0 ? this.hop : Math.max(1, now - this.lastFrameAt);
    this.lastFrameAt = now;

    const start = (now + 1) & this.maskN;
    for (let k = 0; k < N; k++) {
      const idx = (start + k) & this.maskN;
      re[k] = this.inL[idx] * win[k];
      im[k] = this.inR[idx] * win[k];
    }
    this.fft(false);

    // Unpack the two real spectra: L = (Z[k] + conj Z[N-k]) / 2,
    // R = (Z[k] - conj Z[N-k]) / 2j.
    const L = this.left;
    const Rt = this.right;
    for (let k = 0; k <= H; k++) {
      const nk = (N - k) & this.maskN;
      const zr = re[k];
      const zi = im[k];
      const cr = re[nk];
      const ci = -im[nk];
      const lr = 0.5 * (zr + cr);
      const li = 0.5 * (zi + ci);
      const rr = 0.5 * (zi - ci);
      const ri = -0.5 * (zr - cr);
      L.xr[k] = lr;
      L.xi[k] = li;
      L.mag[k] = Math.hypot(lr, li);
      Rt.xr[k] = rr;
      Rt.xi[k] = ri;
      Rt.mag[k] = Math.hypot(rr, ri);
    }

    // At 0 semitones the phases glide back to the song's own over a few
    // frames, then match it exactly.
    this.unityFrames = unity ? this.unityFrames + 1 : 0;
    const glide = unity ? Math.min(1, 0.25 * this.unityFrames) : 0;
    this.stretch(L, advance, glide);
    this.stretch(Rt, advance, glide);

    // Keep everything below 85% of the Nyquist frequency once it's been
    // replayed at the new speed (nothing to filter at 0 semitones).
    let top = H;
    if (!unity) top = Math.floor((0.85 * H) / Math.max(1, pitch));
    const fade = 16;

    // Pack the stretched spectra back: Z = YL + j YR.
    re.fill(0);
    im.fill(0);
    for (let k = 0; k <= Math.min(H, top); k++) {
      const g = top < H && k > top - fade ? (top - k) / fade : 1;
      const ylr = L.outRe[k] * g;
      let yli = L.outIm[k] * g;
      const yrr = Rt.outRe[k] * g;
      let yri = Rt.outIm[k] * g;
      if (k === 0 || k === H) {
        yli = 0;
        yri = 0;
      }
      re[k] = ylr - yri;
      im[k] = yli + yrr;
      if (k > 0 && k < H) {
        re[N - k] = ylr + yri;
        im[N - k] = yrr - yli;
      }
    }
    this.fft(true);

    // Hann analysis and synthesis at 75% overlap add up to 1.5.
    const { stL, stR, maskS } = this;
    const at = this.next;
    for (let k = N - this.hop; k < N; k++) {
      stL[(at + k) & maskS] = 0;
      stR[(at + k) & maskS] = 0;
    }
    const scale = 1 / (N * 1.5);
    for (let k = 0; k < N; k++) {
      const idx = (at + k) & maskS;
      const g = win[k] * scale;
      stL[idx] += re[k] * g;
      stR[idx] += im[k] * g;
    }
    this.next = at + this.hop;
    this.complete = this.next;
  }

  // Carries each spectral peak's phase on by one fixed hop, using the
  // frequency measured over the (shorter or longer) input advance, and
  // turns the bins around it by the same amount so they stay locked to it.
  // [glide] (0 to 1) pulls the phases back to the song's own.
  stretch(c, advance, glide) {
    const { N, H, hop } = this;
    const { xr, xi, pr, pi, mag, prevMag, outRe, outIm, peaks } = c;
    outRe.fill(0);
    outIm.fill(0);
    c.peakOf.fill(-1);

    let maxMag = 0;
    let total = 0;
    let rise = 0;
    for (let k = 0; k <= H; k++) {
      const m = mag[k];
      if (m > maxMag) maxMag = m;
      total += m;
      const d = m - prevMag[k];
      if (d > 0) rise += d;
    }

    if (maxMag > 1e-9) {
      // A sudden burst of new energy across the spectrum: a drum hit or
      // another attack.
      const onset = rise > 0.35 * total;
      const floor = maxMag * 1e-5;

      let count = 0;
      for (let k = 1; k < H; k++) {
        const m = mag[k];
        if (
          m > floor &&
          m > mag[k - 1] &&
          m >= mag[k + 1] &&
          (k < 2 || m > mag[k - 2]) &&
          (k + 2 > H || m >= mag[k + 2])
        ) {
          peaks[count++] = k;
        }
      }

      let lo = 0;
      for (let i = 0; i < count; i++) {
        const k = peaks[i];
        // The region ends at the quietest bin before the next peak.
        let hi = H;
        if (i + 1 < count) {
          const nextPeak = peaks[i + 1];
          let low = Infinity;
          for (let j = k + 1; j < nextPeak; j++) {
            if (mag[j] < low) {
              low = mag[j];
              hi = j;
            }
          }
          if (hi === H) hi = k;
        }

        // The peak's true frequency from its phase change since last time.
        const omega = (TWO_PI * k) / N;
        const turned = Math.atan2(
          xi[k] * pr[k] - xr[k] * pi[k],
          xr[k] * pr[k] + xi[k] * pi[k],
        );
        const freq = omega + princarg(turned - omega * advance) / advance;
        const own = Math.atan2(xi[k], xr[k]);

        const before = c.prevPeakOf[k];
        let phase;
        if (before < 0 || (onset && mag[k] > 2 * prevMag[k])) {
          phase = own;
        } else {
          phase = c.prevPeakPhase[before] + hop * freq;
          if (glide > 0) phase += glide * princarg(own - phase);
        }
        phase = princarg(phase);
        c.peakPhase[k] = phase;

        // Turn the whole region by the peak's phase change.
        const rot = phase - own;
        const cr = Math.cos(rot);
        const sr = Math.sin(rot);
        for (let j = lo; j <= hi; j++) {
          c.peakOf[j] = k;
          outRe[j] = xr[j] * cr - xi[j] * sr;
          outIm[j] = xr[j] * sr + xi[j] * cr;
        }
        lo = hi + 1;
      }
    }

    prevMag.set(mag);
    pr.set(xr);
    pi.set(xi);
    const peakOf = c.prevPeakOf;
    c.prevPeakOf = c.peakOf;
    c.peakOf = peakOf;
    const peakPhase = c.prevPeakPhase;
    c.prevPeakPhase = c.peakPhase;
    c.peakPhase = peakPhase;
  }

  // In-place radix-2 FFT of re/im (unscaled; inverse when asked).
  fft(inverse) {
    const { N, re, im, rev } = this;
    for (let i = 0; i < N; i++) {
      const j = rev[i];
      if (j > i) {
        let t = re[i];
        re[i] = re[j];
        re[j] = t;
        t = im[i];
        im[i] = im[j];
        im[j] = t;
      }
    }
    const sign = inverse ? 1 : -1;
    for (let size = 2; size <= N; size <<= 1) {
      const half = size >> 1;
      const step = N / size;
      for (let startAt = 0; startAt < N; startAt += size) {
        for (let k = 0; k < half; k++) {
          const tr = this.cos[k * step];
          const ti = sign * this.sin[k * step];
          const a = startAt + k;
          const b = a + half;
          const xr = re[b] * tr - im[b] * ti;
          const xi = re[b] * ti + im[b] * tr;
          re[b] = re[a] - xr;
          im[b] = im[a] - xi;
          re[a] += xr;
          im[a] += xi;
        }
      }
    }
  }
}

registerProcessor('moneybeats-pitch-shifter', MoneyBeatsPitchShifter);
