// Tests for the built-app checker and repair edits. Run with: npm test
import assert from "node:assert/strict";
import { findAppProblems } from "../lib/app-checks.ts";
import { applyEdits, parseEditBlocks } from "../lib/app-edits.ts";
import { buildBriefSchema } from "../lib/brief-schema.ts";
import { SAMPLE_BLUEPRINT } from "../lib/sample-blueprint.ts";

const wrap = (body) =>
  `<!DOCTYPE html>\n<html>\n<head><title>t</title></head>\n<body>\n${body}\n</body>\n</html>`;
let n = 0;
function t(name, fn) {
  fn();
  n++;
  console.log("ok -", name);
}

t("clean app has no problems", () => {
  const html = wrap(`<button id="go" onclick="start()">Go</button>
<div id="score"></div>
<script>
let points = 0;
function start(){ points++; document.getElementById("score").textContent = points; Math.max(1,2); }
const items = [{id: 1}]; items.forEach(i => { if (i.id === 1) {} });
</script>`);
  assert.deepEqual(findAppProblems(html), []);
});

t("syntax error found with the right line", () => {
  const html = wrap(`<div id="a"></div>\n<script>\nlet x = 1;\nlet y = ;\nfunction f() {}\n</script>`);
  const p = findAppProblems(html);
  assert.equal(p.length, 1);
  assert.equal(p[0].fatal, true);
  const docLine = html.split("\n").findIndex((l) => l.includes("let y = ;")) + 1;
  assert.match(p[0].message, new RegExp(`line ${docLine}`), p[0].message);
  assert.match(p[0].message, /let y = ;/);
});

t("duplicate let across scripts", () => {
  const p = findAppProblems(wrap(`<script>let score = 0;</script>\n<script>let score = 1;</script>`));
  assert.equal(p.length, 1);
  assert.match(p[0].message, /already been declared/);
});

t("var then let across scripts", () => {
  const p = findAppProblems(wrap(`<script>let level = 0;</script>\n<script>var level = 1;</script>`));
  assert.equal(p.length, 1);
});

t("let top is fatal", () => {
  const p = findAppProblems(wrap(`<script>let top = 10;</script>`));
  assert.equal(p.length, 1);
  assert.equal(p[0].fatal, true);
});

t("var history is flagged non-fatal", () => {
  const p = findAppProblems(wrap(`<script>var history = [];</script>`));
  assert.equal(p.length, 1);
  assert.equal(p[0].fatal, false);
});

t("handler calling function hidden in DOMContentLoaded", () => {
  const p = findAppProblems(
    wrap(`<button onclick="startGame()">Go</button>
<script>document.addEventListener("DOMContentLoaded", () => { function startGame(){} });</script>`)
  );
  assert.equal(p.length, 1);
  assert.match(p[0].message, /startGame/);
});

t("handler in template string calling module function", () => {
  const p = findAppProblems(
    wrap(
      '<div id="list"></div>\n<script type="module">function toggle(i){}; document.getElementById("list").innerHTML = `<li onclick="toggle(${1})">x</li>`;</script>'
    )
  );
  assert.equal(p.length, 1, JSON.stringify(p));
  assert.match(p[0].message, /toggle/);
});

t("window.fn exposure is fine", () => {
  const p = findAppProblems(
    wrap(`<button onclick="go()">Go</button>
<script>(function(){ function go(){} window.go = go; })();</script>`)
  );
  assert.deepEqual(p, []);
});

t("shadowed remove() handler", () => {
  const p = findAppProblems(
    wrap(`<ul id="l"></ul><script>function remove(i){}
document.getElementById("l").innerHTML = '<li><button onclick="remove(' + 1 + ')">x</button></li>';</script>`)
  );
  assert.equal(p.length, 1, JSON.stringify(p));
  assert.match(p[0].message, /built-in remove/);
});

t("this.remove() and builtins are fine", () => {
  const p = findAppProblems(
    wrap(
      `<button onclick="this.remove()">x</button><button onclick="alert('hi')">y</button><button onclick="event.stopPropagation()">z</button><script>let a=1;</script>`
    )
  );
  assert.deepEqual(p, []);
});

t("missing element id", () => {
  const p = findAppProblems(
    wrap(`<div id="board"></div><script>document.getElementById("scoreBoard").textContent = "0";</script>`)
  );
  assert.equal(p.length, 1);
  assert.match(p[0].message, /#scoreBoard/);
});

t("ids built dynamically are not flagged", () => {
  const p = findAppProblems(
    wrap(
      '<div id="tabs"></div><script>const name1="home"; document.getElementById("tabs").innerHTML = `<div id="${name1}-panel"></div>`; document.getElementById("home-panel");</script>'
    )
  );
  assert.deepEqual(p, []);
});

t("data-id templates don't switch off the id check", () => {
  const p = findAppProblems(
    wrap(
      '<div id="list"></div><script>const t={id:1}; document.getElementById("list").innerHTML = `<li data-id="${t.id}">x</li>`; document.getElementById("nope");</script>'
    )
  );
  assert.equal(p.length, 1, JSON.stringify(p));
});

t("querySelector #id present in markup", () => {
  const p = findAppProblems(wrap(`<canvas id="game"></canvas><script>const c = document.querySelector("#game");</script>`));
  assert.deepEqual(p, []);
});

t("json script and external src ignored", () => {
  const p = findAppProblems(
    wrap(`<script type="application/json">{not js</script><script src="x.js"></script><script>let ok = 1;</script>`)
  );
  assert.deepEqual(p, []);
});

t("module with top-level await compiles", () => {
  const p = findAppProblems(wrap(`<script type="module">const r = await Promise.resolve(1); console.log(r);</script>`));
  assert.deepEqual(p, []);
});

t("words starting with on are not handlers", () => {
  const p = findAppProblems(wrap(`<p>x</p><script>const one = "Hello. World"; let once = 'Yes.';</script>`));
  assert.deepEqual(p, []);
});

t("edit blocks parse and apply, with fuzzy indentation and a deletion", () => {
  const html = "<script>\n  function a() {\n    return 1;\n  }\n  let junk = 2;\n</script>";
  const reply = [
    "Sure!",
    "<<<<<<< FIND",
    "function a() {",
    "  return 1;",
    "}",
    "=======",
    "  function a() {",
    "    return 2;",
    "  }",
    ">>>>>>> REPLACE",
    "<<<<<<< FIND",
    "  let junk = 2;",
    "=======",
    ">>>>>>> REPLACE",
    "<<<<<<< FIND",
    "not in file",
    "=======",
    "x",
    ">>>>>>> REPLACE",
  ].join("\n");
  const edits = parseEditBlocks(reply);
  assert.equal(edits.length, 3);
  const r = applyEdits(html, edits);
  assert.equal(r.applied, 2);
  assert.equal(r.skipped, 1);
  assert.equal(r.html, "<script>\n  function a() {\n    return 2;\n  }\n\n</script>");
});

t("ambiguous find is skipped", () => {
  const r = applyEdits("a;\nb;\na;", parseEditBlocks("<<<<<<< FIND\na;\n=======\nc;\n>>>>>>> REPLACE"));
  assert.equal(r.applied, 0);
});

t("replacement with $ signs stays literal", () => {
  const r = applyEdits("let p = 1;", parseEditBlocks("<<<<<<< FIND\nlet p = 1;\n=======\nlet p = `$${'$&'}`;\n>>>>>>> REPLACE"));
  assert.equal(r.html, "let p = `$${'$&'}`;");
});

t("the public sample blueprint has exactly the format the AI produces", () => {
  const parsed = buildBriefSchema.safeParse(SAMPLE_BLUEPRINT);
  assert.ok(parsed.success, parsed.success ? "" : JSON.stringify(parsed.error.issues.slice(0, 3)));
});

console.log(`\n${n} tests passed`);
