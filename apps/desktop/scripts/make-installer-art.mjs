// Renders the installer artwork (welcome/finish sidebar and page header) from
// the official BuildBrief mark and palette, at 2x for high-DPI screens, then
// converts it to the 24-bit BMP files NSIS needs.
//
//   node scripts/make-installer-art.mjs
//
// Needs Playwright (Chromium) and ImageMagick. The results are committed in
// installer/assets/, so Windows builds don't need either tool.
import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, rmSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const out = join(root, "installer", "assets");
mkdirSync(out, { recursive: true });

const font = readFileSync(join(root, "node_modules/geist/dist/fonts/geist-sans/Geist-Variable.woff2")).toString("base64");

const MARK = `<svg viewBox="0 0 32 32" xmlns="http://www.w3.org/2000/svg"><defs><linearGradient id="g" x1="0" y1="0" x2="32" y2="32" gradientUnits="userSpaceOnUse"><stop offset="0%" stop-color="#5579EF"/><stop offset="100%" stop-color="#8D5CF3"/></linearGradient></defs><rect width="32" height="32" rx="9" fill="url(#g)"/><path fill="white" d="M10 21V11h5.2c2 0 3.4 1.1 3.4 2.9 0 1.2-.6 2-1.6 2.4 1.2.4 2 1.4 2 2.8 0 2-1.5 3-3.6 3H10Zm2.6-2.1h2.5c1 0 1.5-.4 1.5-1.2s-.5-1.2-1.5-1.2h-2.5v2.4Zm0-4.4h2.2c.9 0 1.4-.4 1.4-1.1s-.5-1.1-1.4-1.1h-2.2v2.2Z"/></svg>`;

function wavePaths(width, height, count, spread) {
  let paths = "";
  for (let i = 0; i < count; i++) {
    const y = height * 0.12 + i * spread;
    const o = Math.min(0.14 + i * 0.05, 0.55).toFixed(2);
    paths += `<path d="M -40 ${y} Q ${width / 2} ${y + 70 + i * 6} ${width + 40} ${y}" stroke="url(#w)" stroke-width="1.4" fill="none" opacity="${o}"/>`;
  }
  return `<svg viewBox="0 0 ${width} ${height}" width="${width}" height="${height}" xmlns="http://www.w3.org/2000/svg" style="position:absolute;inset:0"><defs><linearGradient id="w" x1="0" y1="0" x2="${width}" y2="0" gradientUnits="userSpaceOnUse"><stop offset="0%" stop-color="#5579EF" stop-opacity="0"/><stop offset="35%" stop-color="#5579EF"/><stop offset="70%" stop-color="#8D5CF3"/><stop offset="100%" stop-color="#8D5CF3" stop-opacity="0"/></linearGradient></defs>${paths}</svg>`;
}

const base = `
  @font-face { font-family: Geist; src: url(data:font/woff2;base64,${font}) format("woff2"); font-weight: 100 900; }
  * { margin: 0; box-sizing: border-box; }
  body { font-family: Geist, sans-serif; -webkit-font-smoothing: antialiased; }
  .art { position: relative; overflow: hidden; color: white; }
`;

const pages = {
  // Welcome and finish pages: 164 x 314 logical pixels.
  welcome: {
    width: 328,
    height: 628,
    html: `<style>${base}
      .art { width: 328px; height: 628px; background: linear-gradient(180deg, #101321 0%, #0B0B10 70%); }
      .glow { position: absolute; left: 50%; top: 40%; width: 420px; height: 420px; transform: translate(-50%,-50%); border-radius: 50%;
              background: radial-gradient(closest-side, rgba(141,92,243,.55), rgba(85,121,239,.18) 55%, transparent); filter: blur(18px); }
      .mark { position: absolute; left: 50%; top: 34%; width: 128px; height: 128px; transform: translate(-50%,-50%);
              filter: drop-shadow(0 18px 40px rgba(116,68,227,.7)); }
      .name { position: absolute; left: 0; right: 0; top: 47%; text-align: center; font-size: 40px; font-weight: 650; letter-spacing: -1.2px; }
      .tag { position: absolute; left: 0; right: 0; top: 55%; text-align: center; font-size: 19px; color: #A0A0B8; }
      .by { position: absolute; left: 0; right: 0; bottom: 34px; text-align: center; font-size: 17px; color: #A99AF8; letter-spacing: 2.4px; text-transform: uppercase; font-weight: 500; }
    </style>
    <div class="art">${wavePaths(328, 628, 9, 22)}<div class="glow"></div><div class="mark">${MARK}</div>
      <div class="name">BuildBrief</div><div class="tag">Describe it. Plan it. Play it.</div><div class="by">Lumine StarWorks</div></div>`,
  },
  // Page header (top right of each step): 150 x 57 logical pixels.
  header: {
    width: 300,
    height: 114,
    html: `<style>${base}
      .art { width: 300px; height: 114px; background: #101321; }
      .glow { position: absolute; right: 30px; top: 50%; width: 220px; height: 160px; transform: translateY(-50%); border-radius: 50%;
              background: radial-gradient(closest-side, rgba(141,92,243,.45), rgba(85,121,239,.12) 60%, transparent); filter: blur(10px); }
      .mark { position: absolute; right: 26px; top: 50%; width: 66px; height: 66px; transform: translateY(-50%); filter: drop-shadow(0 8px 18px rgba(116,68,227,.6)); }
    </style>
    <div class="art">${wavePaths(300, 114, 4, 16)}<div class="glow"></div><div class="mark">${MARK}</div></div>`,
  },
};

const browser = await chromium.launch();
try {
  for (const [name, spec] of Object.entries(pages)) {
    const page = await browser.newPage({ viewport: { width: spec.width, height: spec.height }, deviceScaleFactor: 1 });
    await page.setContent(`<!doctype html><html><body>${spec.html}</body></html>`);
    await page.evaluate(() => document.fonts.ready);
    const png = join(out, `${name}.png`);
    await page.locator(".art").screenshot({ path: png });
    // NSIS wants an uncompressed 24-bit BMP.
    execFileSync("convert", [png, "-alpha", "off", "-type", "TrueColor", `BMP3:${join(out, `${name}.bmp`)}`]);
    rmSync(png);
    console.log(`installer/assets/${name}.bmp (${spec.width}x${spec.height})`);
    await page.close();
  }
} finally {
  await browser.close();
}
