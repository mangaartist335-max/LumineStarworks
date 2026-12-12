// The official BuildBrief mark and the light-wave backdrop, built as SVG
// elements (no inline HTML strings, so the strict CSP stays intact).
const SVG = "http://www.w3.org/2000/svg";

function el<K extends keyof SVGElementTagNameMap>(tag: K, attrs: Record<string, string>): SVGElementTagNameMap[K] {
  const node = document.createElementNS(SVG, tag);
  for (const [key, value] of Object.entries(attrs)) node.setAttribute(key, value);
  return node;
}

let markCount = 0;

/** The "B" mark used across the app, website and installer. */
export function logoMark(size: number): SVGSVGElement {
  const id = `bb-mark-${++markCount}`;
  const svg = el("svg", { viewBox: "0 0 32 32", width: String(size), height: String(size), "aria-hidden": "true" });
  const defs = el("defs", {});
  const gradient = el("linearGradient", { id, x1: "0", y1: "0", x2: "32", y2: "32", gradientUnits: "userSpaceOnUse" });
  gradient.append(el("stop", { offset: "0%", "stop-color": "#5579EF" }), el("stop", { offset: "100%", "stop-color": "#8D5CF3" }));
  defs.append(gradient);
  svg.append(
    defs,
    el("rect", { width: "32", height: "32", rx: "9", fill: `url(#${id})` }),
    el("path", {
      fill: "white",
      d: "M10 21V11h5.2c2 0 3.4 1.1 3.4 2.9 0 1.2-.6 2-1.6 2.4 1.2.4 2 1.4 2 2.8 0 2-1.5 3-3.6 3H10Zm2.6-2.1h2.5c1 0 1.5-.4 1.5-1.2s-.5-1.2-1.5-1.2h-2.5v2.4Zm0-4.4h2.2c.9 0 1.4-.4 1.4-1.1s-.5-1.1-1.4-1.1h-2.2v2.2Z",
    }),
  );
  return svg;
}

/** Light waves bending toward a glowing horizon (same geometry as the website). */
export function waves(): SVGSVGElement {
  const svg = el("svg", { viewBox: "0 0 1440 860", preserveAspectRatio: "xMidYMid slice", class: "waves", "aria-hidden": "true" });
  const defs = el("defs", {});
  const gradient = el("linearGradient", { id: "wave-stroke", x1: "0", y1: "0", x2: "1440", y2: "0", gradientUnits: "userSpaceOnUse" });
  gradient.append(
    el("stop", { offset: "0%", "stop-color": "#5579EF", "stop-opacity": "0" }),
    el("stop", { offset: "30%", "stop-color": "#5579EF" }),
    el("stop", { offset: "70%", "stop-color": "#8D5CF3" }),
    el("stop", { offset: "100%", "stop-color": "#8D5CF3", "stop-opacity": "0" }),
  );
  defs.append(gradient);
  svg.append(defs);
  for (let i = 0; i < 9; i++) {
    const top = 96 + i * 30;
    const bottom = 760 - i * 30;
    const opacity = String(Math.min(0.18 + i * 0.05, 0.6));
    const upper = el("path", { d: `M -120 ${top} Q 720 ${top + 150 + i * 10} 1560 ${top}`, stroke: "url(#wave-stroke)", "stroke-width": "1.1", fill: "none", opacity, class: "wave" });
    const lower = el("path", { d: `M -120 ${bottom} Q 720 ${bottom - 150 - i * 10} 1560 ${bottom}`, stroke: "url(#wave-stroke)", "stroke-width": "1.1", fill: "none", opacity, class: "wave" });
    // CSSOM, not a style attribute: the pages' CSP forbids inline styles.
    upper.style.setProperty("--delay", `${i * -0.9}s`);
    lower.style.setProperty("--delay", `${i * -0.9 - 0.45}s`);
    svg.append(upper, lower);
  }
  return svg;
}
