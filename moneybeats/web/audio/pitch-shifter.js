// MoneyBeats pitch shifter for the web Studio (an AudioWorklet).
//
// Changes pitch without changing tempo, so it combines with the browser's
// own speed control (which keeps pitch). It's the classic delay-line
// approach: two read heads sweep through a short buffer at the new rate,
// each fading in and out with a Hann window, half a window apart, so their
// gains always add up to one. Works across the Studio's full range,
// from -12 to +12 semitones (pitch factor 0.5 to 2.0).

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

  constructor() {
    super();
    // ~80 ms grains: smooth enough for music at both ends of the range.
    this.window = Math.round(sampleRate * 0.08);
    let size = 1;
    while (size < this.window * 4) size <<= 1;
    this.size = size;
    this.mask = size - 1;
    this.buffers = [];
    this.write = 0;
    this.phase = 0;
  }

  read(buffer, position) {
    const i = Math.floor(position);
    const frac = position - i;
    const a = buffer[i & this.mask];
    const b = buffer[(i + 1) & this.mask];
    return a + (b - a) * frac;
  }

  process(inputs, outputs, parameters) {
    const input = inputs[0];
    const output = outputs[0];
    if (!output || output.length === 0) return true;
    const frames = output[0].length;
    const channels = output.length;
    while (this.buffers.length < channels) {
      this.buffers.push(new Float32Array(this.size));
    }
    // A mono song feeds both speakers.
    const sources = [];
    for (let ch = 0; ch < channels; ch++) {
      sources.push(
        input && input.length > 0 ? input[Math.min(ch, input.length - 1)] : null,
      );
    }

    const pitch = parameters.pitch[0];
    const bypass = Math.abs(pitch - 1) < 1e-4;
    const W = this.window;
    const step = (1 - pitch) / W;

    for (let i = 0; i < frames; i++) {
      const w = this.write;
      for (let ch = 0; ch < channels; ch++) {
        const src = sources[ch];
        this.buffers[ch][w] = src ? src[i] : 0;
      }
      if (bypass) {
        for (let ch = 0; ch < channels; ch++) {
          output[ch][i] = this.buffers[ch][w];
        }
      } else {
        const pA = this.phase;
        const pB = pA >= 0.5 ? pA - 0.5 : pA + 0.5;
        const gainA = 0.5 - 0.5 * Math.cos(2 * Math.PI * pA);
        const gainB = 1 - gainA;
        const readA = w - 1 - pA * W + this.size;
        const readB = w - 1 - pB * W + this.size;
        for (let ch = 0; ch < channels; ch++) {
          const buffer = this.buffers[ch];
          output[ch][i] =
            this.read(buffer, readA) * gainA + this.read(buffer, readB) * gainB;
        }
        let next = pA + step;
        if (next >= 1) next -= 1;
        if (next < 0) next += 1;
        this.phase = next;
      }
      this.write = (w + 1) & this.mask;
    }
    return true;
  }
}

registerProcessor('moneybeats-pitch-shifter', MoneyBeatsPitchShifter);
