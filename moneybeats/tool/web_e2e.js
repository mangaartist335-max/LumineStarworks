// End-to-end check of the MoneyBeats web app in a real browser (Chromium).
//
// It imports real MP3s through the browser's file chooser, plays them, checks
// the Studio's effects on the actual audio output (Web Audio), and reloads
// the page to make sure everything was saved.
//
//   npm install playwright          # once, anywhere
//   node moneybeats/tool/web_e2e.js http://localhost:3000/moneybeats
//
// Optional: a fixtures folder (default: moneybeats/test/fixtures) and a folder
// for screenshots (default: the system temp folder).
const fs = require('fs');
const os = require('os');
const path = require('path');
const { chromium } = require('playwright');

const URL = process.argv[2] || 'http://localhost:3000/moneybeats';
const FIXTURES = process.argv[3] || path.join(__dirname, '..', 'test', 'fixtures');
const SHOTS = process.argv[4] || fs.mkdtempSync(path.join(os.tmpdir(), 'moneybeats-shots-'));

// The fixtures plus a renamed copy, to check duplicates are spotted by content.
const FILES = fs.mkdtempSync(path.join(os.tmpdir(), 'moneybeats-files-'));
for (const name of fs.readdirSync(FIXTURES)) {
  if (name.endsWith('.mp3')) fs.copyFileSync(path.join(FIXTURES, name), path.join(FILES, name));
}
fs.copyFileSync(path.join(FIXTURES, 'tone_440.mp3'), path.join(FILES, 'A copy of the tone.mp3'));
let failures = 0;
const check = (ok, what, detail = '') => {
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${what}${detail ? '  (' + detail + ')' : ''}`);
  if (!ok) failures++;
};
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

async function screenTexts(page) {
  return page.evaluate(() => {
    const out = [];
    for (const e of document.querySelectorAll('flt-semantics')) {
      const label = (e.getAttribute('aria-label') || '').trim();
      if (label) out.push(label);
      const own = Array.from(e.childNodes).filter((n) => n.nodeType === 3).map((n) => n.textContent).join('').trim();
      if (own) out.push(own);
    }
    const host = document.querySelector('flt-semantics-host');
    if (host) out.push(...host.innerText.split('\n').map((t) => t.trim()).filter(Boolean));
    return out;
  });
}
async function enableSemantics(page) {
  await page.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
  await sleep(600);
}
// Where the smallest on-screen element whose label (or own text) matches
// [re] is, or null.
async function findOnScreen(page, re, bottomMargin = 0) {
  return page.evaluate(([source, margin]) => {
    const re = new RegExp(source);
    let found = null;
    for (const e of document.querySelectorAll('flt-semantics')) {
      const label = (e.getAttribute('aria-label') || '').trim();
      const own = Array.from(e.childNodes).filter((n) => n.nodeType === 3).map((n) => n.textContent).join('').trim();
      const first = (e.innerText || '').split('\n')[0].trim();
      if (re.test(label) || re.test(own) || re.test(first)) {
        const r = e.getBoundingClientRect();
        const area = r.width * r.height;
        const visible = r.width > 0 && r.height > 0 && r.top >= 0 && r.top + r.height / 2 < innerHeight - margin;
        if (visible && (!found || area < found.area)) found = { x: r.left + r.width / 2, y: r.top + r.height / 2, area };
      }
    }
    return found;
  }, [re.source, bottomMargin]);
}
// Clicks the smallest on-screen element whose label (or own text) matches [re].
async function tapText(page, re) {
  for (let attempt = 0; attempt < 20; attempt++) {
    const point = await findOnScreen(page, re);
    if (point) {
      await page.mouse.click(point.x, point.y);
      return;
    }
    await sleep(250);
  }
  throw new Error('Nothing on screen matches ' + re);
}
// Scrolls down until something matching [re] is on screen, clear of the
// mini player and the tab bar.
async function scrollTo(page, re) {
  for (let i = 0; i < 24; i++) {
    if (await findOnScreen(page, re, 220)) return;
    await page.mouse.move(210, 500);
    await page.mouse.wheel(0, 200);
    await sleep(300);
  }
  throw new Error('Scrolled but never found ' + re);
}
// Starts the song that's playing from the top again (the test tones are
// short, and the pitch checks need it still playing).
async function restart(page) {
  await page.evaluate(() => {
    const el = (window.__moneybeatsAudioElements || [])[0];
    if (el) el.currentTime = 0.1;
  });
  await sleep(500);
}
async function audio(page) {
  return page.evaluate(() => {
    const el = (window.__moneybeatsAudioElements || [])[0];
    return el ? { paused: el.paused, time: el.currentTime, rate: el.playbackRate, preservesPitch: el.preservesPitch, volume: el.volume, src: el.src.slice(0, 5) } : null;
  });
}
// Level (dB) at a frequency, averaged over a few reads.
async function levelAt(page, hz) {
  return page.evaluate(async (hz) => {
    const a = window.__moneybeatsAnalyser;
    if (!a) return null;
    const data = new Float32Array(a.frequencyBinCount);
    const bin = Math.round(hz / (a.context.sampleRate / a.fftSize));
    let total = 0;
    for (let i = 0; i < 8; i++) {
      a.getFloatFrequencyData(data);
      total += Math.max(data[bin - 1], data[bin], data[bin + 1]);
      await new Promise((r) => setTimeout(r, 60));
    }
    return total / 8;
  }, hz);
}
// The loudest frequency right now. The analyser smooths each read with the
// one before, so it reads a few times first to catch up with the present.
async function peakHz(page) {
  return page.evaluate(async () => {
    const a = window.__moneybeatsAnalyser;
    const data = new Float32Array(a.frequencyBinCount);
    for (let i = 0; i < 10; i++) {
      a.getFloatFrequencyData(data);
      await new Promise((r) => setTimeout(r, 50));
    }
    a.getFloatFrequencyData(data);
    let best = 0;
    for (let i = 5; i < data.length; i++) if (data[i] > data[best]) best = i;
    return best * a.context.sampleRate / a.fftSize;
  });
}
// RMS levels (dB) sampled for [ms]; returns [quiet10%, loud90%].
async function rmsSpread(page, ms) {
  return page.evaluate(async (ms) => {
    const a = window.__moneybeatsAnalyser;
    const buf = new Float32Array(a.fftSize);
    const levels = [];
    const end = performance.now() + ms;
    while (performance.now() < end) {
      a.getFloatTimeDomainData(buf);
      let sum = 0;
      for (let i = 0; i < 1024; i++) sum += buf[i] * buf[i];
      levels.push(10 * Math.log10(sum / 1024 + 1e-12));
      await new Promise((r) => setTimeout(r, 20));
    }
    levels.sort((x, y) => x - y);
    return [levels[Math.floor(levels.length * 0.1)], levels[Math.floor(levels.length * 0.9)]];
  }, ms);
}
// How steady the level is: the spread (dB) of 20 ms loudness readings over
// [ms]. A held note should barely move.
async function steadiness(page, ms) {
  return page.evaluate(async (ms) => {
    const a = window.__moneybeatsAnalyser;
    const win = Math.round(a.context.sampleRate * 0.02);
    const buf = new Float32Array(a.fftSize);
    const levels = [];
    const end = performance.now() + ms;
    while (performance.now() < end) {
      a.getFloatTimeDomainData(buf);
      let sum = 0;
      for (let i = buf.length - win; i < buf.length; i++) sum += buf[i] * buf[i];
      levels.push(10 * Math.log10(sum / win + 1e-12));
      await new Promise((r) => setTimeout(r, 25));
    }
    const mean = levels.reduce((x, y) => x + y, 0) / levels.length;
    return Math.sqrt(levels.reduce((x, y) => x + (y - mean) ** 2, 0) / levels.length);
  }, ms);
}
async function waitPlaying(page, ms = 10000) {
  const end = Date.now() + ms;
  let a = null;
  while (Date.now() < end) {
    a = await audio(page);
    if (a && !a.paused && a.time > 0.5) return a;
    await sleep(250);
  }
  return a;
}
async function playSong(page, title) {
  await tapText(page, /^Library$/);
  await sleep(1000);
  const before = (await audio(page))?.src;
  await tapText(page, new RegExp('^' + title));
  await sleep(500);
  return waitPlaying(page);
}

(async () => {
  const browser = await chromium.launch({ args: ['--autoplay-policy=no-user-gesture-required'] });
  const context = await browser.newContext({ viewport: { width: 420, height: 860 } });
  const page = await context.newPage();
  const errors = [];
  page.on('pageerror', (e) => errors.push(e.message));
  await page.goto(URL);
  await sleep(5000);
  await enableSemantics(page);
  check((await screenTexts(page)).some((t) => t.includes('beautifully offline')), 'empty library shows the welcome card');

  // 1. Import through the browser's file chooser.
  const chooserPromise = page.waitForEvent('filechooser');
  await page.getByRole('button', { name: /Import music/ }).first().click();
  const chooser = await chooserPromise;
  await chooser.setFiles(['tagged_with_art.mp3', 'tagged_png_art.mp3', 'Sunny Hills - Morning Walk.mp3',
    'two_tone.mp3', 'tone_440.mp3', 'tone_bursts.mp3', 'not_really.mp3', 'A copy of the tone.mp3'].map((f) => FILES + '/' + f));
  await sleep(6000);
  let texts = await screenTexts(page);
  const summary = texts.find((t) => t.startsWith('Added')) || '';
  check(summary.includes('Added 6 songs'), 'imports 6 MP3s', summary);
  check(summary.includes('1 was already in your library'), 'a renamed copy is detected as a duplicate', summary);
  check(summary.includes("1 file couldn't be imported"), 'a fake MP3 is rejected', summary);
  await page.screenshot({ path: SHOTS + '/web_e2e_home.png' });

  await tapText(page, /^Library$/);
  await sleep(1000);
  texts = await screenTexts(page);
  for (const title of ['Midnight Drive', 'Aurora', 'Morning Walk', 'Two Tone', 'Tone 440', 'Tone Bursts']) {
    check(texts.some((t) => t.startsWith(title)), `library lists "${title}"`);
  }
  check(texts.some((t) => t.includes('Neon Coast')), 'artist read from ID3 tags (Neon Coast)');
  check(texts.some((t) => t.includes('Sunny Hills')), 'artist read from the file name (Sunny Hills)');
  await page.screenshot({ path: SHOTS + '/web_e2e_library.png' });

  // 2. Playback.
  let a = await playSong(page, 'Two Tone');
  check(a && !a.paused && a.time > 0.5, 'a song plays from browser storage', JSON.stringify(a));
  check(a && a.src === 'blob:', 'audio streams from a blob URL (IndexedDB)');
  const bass0 = await levelAt(page, 100);
  const treble0 = await levelAt(page, 3000);
  check(bass0 > -60 && treble0 > -60, 'both test tones reach the Web Audio graph', `100 Hz ${bass0?.toFixed(1)} dB, 3 kHz ${treble0?.toFixed(1)} dB`);

  // 3. Studio.
  await tapText(page, /^Studio$/);
  await sleep(1500);
  texts = await screenTexts(page);
  check(texts.some((t) => t.includes('Audio Studio')), 'Audio Studio opens');
  check(!texts.some((t) => t.includes("Pitch shifting isn't available")), 'pitch shifting is offered on the web');
  await page.screenshot({ path: SHOTS + '/web_e2e_studio.png' });
  await page.mouse.move(210, 500);
  await page.mouse.wheel(0, 4000);
  await sleep(800);
  texts = await screenTexts(page);
  check(texts.some((t) => t.includes('Web Audio')), 'Studio names the Web Audio engine');
  await page.screenshot({ path: SHOTS + '/web_e2e_studio_bottom.png' });
  await page.mouse.wheel(0, -4000);
  await sleep(800);

  await tapText(page, /^Bass Boosted preset/);
  await sleep(1500);
  const bass1 = await levelAt(page, 100);
  const treble1 = await levelAt(page, 3000);
  const bassGain = (bass1 - treble1) - (bass0 - treble0);
  check(bassGain > 6, 'Bass Boosted raises bass vs treble', `+${bassGain.toFixed(1)} dB`);
  const peak = await page.evaluate(() => {
    const an = window.__moneybeatsAnalyser; const b = new Float32Array(an.fftSize); an.getFloatTimeDomainData(b);
    return Math.max(...b.map(Math.abs));
  });
  check(peak < 1.0, 'boosted output stays under full scale', `${(peak * 100).toFixed(0)}%`);

  await tapText(page, /^Original preset/);
  await sleep(800);

  // Speed keeps pitch: Nightcore (1.25x) on the 440 Hz tone.
  a = await playSong(page, 'Tone 440');
  check((await peakHz(page)) > 400 && (await peakHz(page)) < 480, 'the 440 Hz test tone plays at 440 Hz');
  await tapText(page, /^Studio$/);
  await sleep(800);
  await tapText(page, /^Nightcore preset/);
  await sleep(1500);
  await restart(page);
  a = await audio(page);
  const hz = await peakHz(page);
  check(a && Math.abs(a.rate - 1.25) < 0.001, 'Nightcore sets 1.25x speed', `rate ${a?.rate}`);
  // Nightcore is also 3 semitones up: 440 Hz x 2^(3/12) = 523 Hz.
  check(Math.abs(hz - 523.25) < 12, 'speed and pitch combine (Nightcore: 1.25x, +3 st)', `${hz.toFixed(1)} Hz`);
  await tapText(page, /^Original preset/);
  await sleep(800);

  // The whole pitch range, one tap each way, on the 440 Hz tone.
  await scrollTo(page, /^Highest/);
  texts = await screenTexts(page);
  check(texts.some((t) => /^Lowest/.test(t)) && texts.some((t) => /^Highest/.test(t)), 'the Studio offers one-tap lowest and highest pitch');
  const pitchSteps = [
    [/^Highest/, 880, 'Highest pitch takes the tone up an octave (+12 st)'],
    [/^Lowest/, 220, 'Lowest pitch takes the tone down an octave (-12 st)'],
    [/^Normal/, 440, 'Normal puts the tone back at 440 Hz'],
  ];
  for (const [chip, target, what] of pitchSteps) {
    await tapText(page, chip);
    await sleep(600);
    await restart(page);
    a = await audio(page);
    const heard = await peakHz(page);
    const atTarget = await levelAt(page, target);
    const atOriginal = target === 440 ? atTarget : await levelAt(page, 440);
    check(a && Math.abs(a.rate - 1) < 0.001 && Math.abs(heard - target) < 15, what, `${heard.toFixed(1)} Hz at ${a?.rate}x speed`);
    if (target !== 440) {
      check(atTarget - atOriginal > 20, `at ${target} Hz the shifted note is clean (the original note is gone)`, `${atTarget.toFixed(0)} dB vs ${atOriginal.toFixed(0)} dB at 440 Hz`);
      check(atTarget > -50, `the shifted tone stays loud at ${target} Hz`, `${atTarget.toFixed(1)} dB`);
      await restart(page);
      await sleep(400);
      const wobble = await steadiness(page, 1500);
      check(wobble < 0.5, `the shifted note holds a steady level at ${target} Hz (no wobble)`, `${wobble.toFixed(2)} dB spread`);
      await page.screenshot({ path: SHOTS + `/web_e2e_pitch_${target}.png` });
    }
  }
  await page.mouse.wheel(0, -4000);
  await sleep(600);

  // Reverb fills the gaps between bursts (each measured from the song's start).
  a = await playSong(page, 'Tone Bursts');
  const [dryQuiet, dryLoud] = await rmsSpread(page, 2500);
  await tapText(page, /^Studio$/);
  await sleep(800);
  await tapText(page, /^Deep Atmosphere preset/);
  await sleep(600);
  a = await playSong(page, 'Tone Bursts');
  const [wetQuiet, wetLoud] = await rmsSpread(page, 2500);
  check(wetQuiet - dryQuiet > 30, 'reverb fills the gaps between beeps', `gaps ${dryQuiet.toFixed(0)} dB dry, ${wetQuiet.toFixed(0)} dB wet; beeps ${dryLoud.toFixed(0)} / ${wetLoud.toFixed(0)} dB`);
  check(wetLoud - wetQuiet < 18, 'the reverb is clearly audible, not buried under the song', `tail ${(wetLoud - wetQuiet).toFixed(0)} dB under the beeps`);
  await tapText(page, /^Studio$/);
  await sleep(800);
  await tapText(page, /^Original preset/);
  await sleep(800);

  // Volume (the app's own Mute button) still works with Web Audio in the path.
  await playSong(page, 'Tone 440');
  const [, loudOn] = await rmsSpread(page, 700);
  await page.mouse.click(110, 746); // the mini player's title opens Now Playing
  await sleep(1200);
  texts = await screenTexts(page);
  check(texts.some((t) => /PLAYING FROM|Now Playing|Your library/i.test(t)) && texts.some((t) => /^Mute$/.test(t)), 'Now Playing opens from the mini player');
  await page.screenshot({ path: SHOTS + '/web_e2e_now_playing.png' });
  await tapText(page, /^Mute$/);
  await sleep(500);
  const [, loudMuted] = await rmsSpread(page, 700);
  check(loudOn > -40 && loudMuted < -80, 'muting from Now Playing silences the output', `${loudOn.toFixed(1)} dB → ${loudMuted.toFixed(1)} dB`);
  await tapText(page, /^Unmute$/);
  await sleep(500);
  const [, loudBack] = await rmsSpread(page, 700);
  check(Math.abs(loudBack - loudOn) < 3, 'unmuting restores the level', `${loudBack.toFixed(1)} dB`);
  await page.mouse.click(32, 28); // close Now Playing
  await sleep(1000);

  // 4. Reload: library, presets and playback survive.
  await tapText(page, /^Studio$/);
  await sleep(800);
  await tapText(page, /^Bass Boosted preset/);
  await sleep(1500);
  await page.reload();
  await sleep(5000);
  await enableSemantics(page);
  await tapText(page, /^Library$/);
  await sleep(1000);
  texts = await screenTexts(page);
  check(['Midnight Drive', 'Two Tone', 'Tone Bursts'].every((t) => texts.some((x) => x.startsWith(t))), 'library is still there after a reload');
  await tapText(page, /^Studio$/);
  await sleep(1500);
  texts = await screenTexts(page);
  await page.screenshot({ path: SHOTS + '/web_e2e_studio_reloaded.png' });
  check(texts.some((t) => t.includes('Preset: Bass Boosted') || t.includes('Bass Boosted preset, selected')), 'Studio sound is remembered after a reload', texts.filter((t) => /Preset|selected/.test(t)).join(' | ').slice(0, 160));
  a = await playSong(page, 'Midnight Drive');
  check(a && !a.paused && a.time > 0.5, 'songs play after a reload', JSON.stringify(a));

  // 5. Listening Activity: Midnight Drive (3 s) plays to its end and is
  // recorded as a completed session.
  await sleep(4500);
  await tapText(page, /^Activity$/);
  await sleep(2000);
  texts = await screenTexts(page);
  check(texts.some((t) => t.includes('Listening Activity')), 'the Activity tab opens');
  check(texts.some((t) => t.includes("TODAY'S LISTENING")), 'today\'s listening is shown');
  check(texts.some((t) => /^Songs completed: [1-9]/.test(t)), 'a completed song is counted', texts.find((t) => t.startsWith('Songs completed')));
  await page.screenshot({ path: SHOTS + '/web_e2e_activity.png' });
  await tapText(page, /^Listening history$/);
  await sleep(1500);
  texts = await screenTexts(page);
  check(texts.some((t) => t.startsWith('Midnight Drive')) && texts.some((t) => t === 'Completed'), 'history lists the completed listen');
  await page.screenshot({ path: SHOTS + '/web_e2e_history.png' });

  check(errors.length === 0, 'no page errors', errors.join(' | '));
  console.log(failures === 0 ? 'ALL WEB CHECKS PASSED' : `${failures} CHECK(S) FAILED`);
  console.log('Screenshots: ' + SHOTS);
  await browser.close();
  process.exit(failures === 0 ? 0 : 1);
})();
