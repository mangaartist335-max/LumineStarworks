// Static checks for a built app, run on the server before an app is saved.
// They look for the mistakes that most often stop a generated single-file
// app from working (a JavaScript syntax error, an onclick that calls a
// function the page can't see, a lookup for an element that doesn't exist)
// so BuildBrief can have Claude fix them before anyone sees the app.
//
// Deliberately conservative: a false alarm costs a repair round, so every
// check only fires on patterns that genuinely break in a browser.
//
// Pure Node (no "server-only") so it can be exercised directly in tests.
import vm from "node:vm";
import * as acorn from "acorn";

export interface AppProblem {
  /** A plain description for Claude, with the line number and code where known. */
  message: string;
  /** Stops a whole script from running (the app is likely blank or frozen). */
  fatal: boolean;
}

interface InlineScript {
  code: string;
  /** 1-based line in the HTML document where the script's code starts. */
  startLine: number;
  module: boolean;
}

const MAX_PROBLEMS = 12;
const SCRIPT_RE = /<script\b([^>]*)>([\s\S]*?)<\/script\s*>/gi;
const JS_TYPE_RE = /^(?:text\/javascript|application\/javascript|text\/ecmascript|application\/ecmascript|module)$/i;

// Names that can't be redeclared at the top level of a classic script:
// the browser's window/document/location/top are non-configurable, so a
// let/const/class/function with these names throws before the script runs.
const RESTRICTED_GLOBALS = new Set(["window", "document", "location", "top"]);
// Read-only window properties: `var history = []` silently keeps the
// browser's History object, so later `history.push(...)` throws.
const READONLY_GLOBALS = new Set(["window", "document", "location", "top", "history", "navigator", "closed", "name"]);

// Inside an on*="..." attribute, names resolve against the element, its form
// and the document BEFORE the page's globals. A page function called one of
// these never runs from an inline handler: remove() removes the button,
// clear() is document.clear(), open() wipes the whole page.
const SHADOWED_IN_HANDLERS = new Set([
  "after", "animate", "append", "before", "blur", "clear", "click", "close", "closest",
  "contains", "evaluate", "focus", "matches", "normalize", "open", "prepend", "remove",
  "replaceChildren", "replaceWith", "reset", "scroll", "scrollBy", "scrollTo", "select",
  "show", "submit", "write",
]);

// Event-handler attributes worth checking (not every word that starts with "on").
const HANDLER_EVENTS = [
  "click", "dblclick", "input", "change", "submit", "reset", "keydown", "keyup", "keypress",
  "mousedown", "mouseup", "mousemove", "mouseenter", "mouseleave", "mouseover", "mouseout",
  "pointerdown", "pointerup", "pointermove", "touchstart", "touchend", "touchmove", "focus",
  "blur", "load", "scroll", "wheel", "contextmenu", "dragstart", "dragend", "dragover",
  "dragenter", "dragleave", "drop", "toggle", "animationend", "transitionend",
].join("|");

// Names an inline handler can use without the page defining them.
const HANDLER_SCOPE_NAMES = new Set([
  // keywords and literals that can start an expression
  "this", "event", "return", "if", "void", "typeof", "new", "function", "var", "let", "const",
  "true", "false", "null", "undefined", "delete", "await", "async",
  // window and document APIs Node doesn't have
  "window", "self", "globalThis", "document", "alert", "confirm", "prompt", "print", "location",
  "history", "navigator", "localStorage", "sessionStorage", "requestAnimationFrame",
  "cancelAnimationFrame", "getComputedStyle", "matchMedia", "Audio", "Image", "Option",
  "speechSynthesis", "SpeechSynthesisUtterance", "CustomEvent", "Event", "scrollX", "scrollY",
  "innerWidth", "innerHeight", "screen", "Notification", "AudioContext", "webkitAudioContext",
  "HTMLElement", "Element", "Node", "FileReader", "Blob", "File", "FormData",
  // element, form and document properties
  "parentElement", "parentNode", "classList", "style", "dataset", "form", "value", "checked",
  "nextElementSibling", "previousElementSibling", "children", "firstElementChild",
  "lastElementChild", "textContent", "innerText", "innerHTML", "id", "className", "disabled",
  "selectedIndex", "options", "files", "elements", "querySelector", "querySelectorAll",
  "getElementById", "setAttribute", "getAttribute", "toggleAttribute", "insertAdjacentHTML",
  "showModal", "hidePopover", "showPopover", "togglePopover", "requestFullscreen",
]);

function lineAt(text: string, index: number): number {
  let line = 1;
  for (let i = 0; i < index; i++) if (text.charCodeAt(i) === 10) line++;
  return line;
}

function codeAtLine(lines: string[], line: number | null): string {
  if (!line || line < 1 || line > lines.length) return "";
  const code = lines[line - 1].trim();
  return code ? `\n  Line ${line}: ${code.length > 200 ? `${code.slice(0, 200)}…` : code}` : "";
}

function extractInlineScripts(html: string): InlineScript[] {
  const scripts: InlineScript[] = [];
  for (const match of html.matchAll(SCRIPT_RE)) {
    const attrs = match[1] ?? "";
    if (/\bsrc\s*=/i.test(attrs)) continue;
    const type = /\btype\s*=\s*["']?([^"'\s>]+)/i.exec(attrs)?.[1] ?? "";
    if (type && !JS_TYPE_RE.test(type)) continue; // JSON, templates, shaders…
    const codeStart = (match.index ?? 0) + match[0].indexOf(">") + 1;
    scripts.push({
      code: match[2] ?? "",
      startLine: lineAt(html, codeStart),
      module: /^module$/i.test(type),
    });
  }
  return scripts;
}

/** Compiles (never runs) a script with V8, the same engine as Chrome. */
function findSyntaxError(script: InlineScript): { line: number | null; message: string } | null {
  let source = script.code;
  let lineOffset = script.startLine - 1;
  if (script.module) {
    // vm can't compile ES modules without flags. Inline modules can't import
    // anything in the sandbox anyway, so check the body as strict async code.
    if (/^\s*(?:import|export)\b/m.test(source)) return null;
    source = `(async function(){"use strict";\n${source}\n})`;
    lineOffset -= 1;
  }
  try {
    new vm.Script(source, { filename: "app.html", lineOffset });
    return null;
  } catch (error) {
    if (!(error instanceof Error) || error.name !== "SyntaxError") return null;
    const line = /app\.html:(\d+)/.exec(String(error.stack))?.[1];
    return { line: line ? Number(line) : null, message: error.message };
  }
}

interface Declarations {
  lexical: Map<string, number>;
  varLike: Map<string, number>;
}

function patternNames(node: acorn.Pattern | null | undefined, out: string[]) {
  if (!node) return;
  switch (node.type) {
    case "Identifier":
      out.push(node.name);
      break;
    case "ObjectPattern":
      for (const prop of node.properties) {
        patternNames(prop.type === "RestElement" ? prop.argument : prop.value, out);
      }
      break;
    case "ArrayPattern":
      for (const el of node.elements) patternNames(el, out);
      break;
    case "RestElement":
      patternNames(node.argument, out);
      break;
    case "AssignmentPattern":
      patternNames(node.left, out);
      break;
  }
}

/** Top-level declarations of a classic script, or null if acorn can't parse it. */
function topLevelDeclarations(script: InlineScript): Declarations | null {
  let program: acorn.Program;
  try {
    program = acorn.parse(script.code, { ecmaVersion: "latest", sourceType: "script", locations: true });
  } catch {
    return null;
  }
  const decls: Declarations = { lexical: new Map(), varLike: new Map() };
  for (const node of program.body) {
    const line = script.startLine + node.loc!.start.line - 1;
    if (node.type === "VariableDeclaration") {
      const names: string[] = [];
      for (const d of node.declarations) patternNames(d.id, names);
      const target = node.kind === "var" ? decls.varLike : decls.lexical;
      for (const name of names) if (!target.has(name)) target.set(name, line);
    } else if (node.type === "FunctionDeclaration" && node.id) {
      decls.varLike.set(node.id.name, line);
    } else if (node.type === "ClassDeclaration" && node.id) {
      decls.lexical.set(node.id.name, line);
    }
  }
  return decls;
}

interface ScriptScan {
  /** Names the page defines globally (top-level declarations and window.x = …). */
  globals: Set<string>;
  /** Code that couldn't be analysed (it has a syntax error); it may define more. */
  unanalysed: string;
  /** False when globals are created too dynamically to follow. */
  traceable: boolean;
}

function checkScripts(html: string, lines: string[], problems: AppProblem[]): ScriptScan {
  const scripts = extractInlineScripts(html);
  const globals = new Set<string>();
  const seenLexical = new Map<string, number>();
  const seenVar = new Map<string, number>();
  let unanalysed = "";

  for (const script of scripts) {
    const syntax = findSyntaxError(script);
    if (syntax) {
      unanalysed += `\n${script.code}`;
      problems.push({
        fatal: true,
        message: `JavaScript syntax error${syntax.line ? ` on line ${syntax.line}` : ""}: ${syntax.message}. The browser skips this whole <script>, so nothing in it runs.${codeAtLine(lines, syntax.line)}`,
      });
      continue;
    }
    if (script.module) continue; // module declarations aren't global
    const decls = topLevelDeclarations(script);
    if (!decls) {
      unanalysed += `\n${script.code}`;
      continue;
    }

    for (const [name, line] of decls.lexical) {
      if (RESTRICTED_GLOBALS.has(name)) {
        problems.push({
          fatal: true,
          message: `A top-level let/const/class named "${name}" on line ${line} clashes with the browser's built-in window.${name}, so the browser throws "Identifier '${name}' has already been declared" and the script never runs. Rename it.${codeAtLine(lines, line)}`,
        });
      }
      const earlier = seenLexical.get(name) ?? seenVar.get(name);
      if (earlier !== undefined) {
        problems.push({
          fatal: true,
          message: `"${name}" is declared at the top level of two different <script> blocks (lines ${earlier} and ${line}). Browsers share one global scope between scripts, so the second script throws "Identifier '${name}' has already been declared" and never runs. Keep one declaration.${codeAtLine(lines, line)}`,
        });
      }
    }
    for (const [name, line] of decls.varLike) {
      if (READONLY_GLOBALS.has(name)) {
        problems.push({
          fatal: RESTRICTED_GLOBALS.has(name),
          message: `A top-level var/function named "${name}" on line ${line} collides with the browser's read-only window.${name}, so it doesn't hold the app's value. Rename it.${codeAtLine(lines, line)}`,
        });
      }
      const earlier = seenLexical.get(name);
      if (earlier !== undefined) {
        problems.push({
          fatal: true,
          message: `"${name}" is declared with let/const/class on line ${earlier} and again with var/function on line ${line} in another <script>. The browser throws "Identifier '${name}' has already been declared" and the second script never runs.${codeAtLine(lines, line)}`,
        });
      }
    }
    for (const [name, line] of decls.lexical) {
      if (!seenLexical.has(name)) seenLexical.set(name, line);
      globals.add(name);
    }
    for (const [name, line] of decls.varLike) {
      if (!seenVar.has(name)) seenVar.set(name, line);
      globals.add(name);
    }
  }

  // window.foo = … anywhere makes foo global too.
  for (const m of html.matchAll(/\b(?:window|globalThis|self)\s*\.\s*([A-Za-z_$][\w$]*)\s*=(?!=)/g)) {
    globals.add(m[1]);
  }
  for (const m of html.matchAll(/\b(?:window|globalThis|self)\s*\[\s*["'`]([A-Za-z_$][\w$]*)["'`]\s*\]\s*=(?!=)/g)) {
    globals.add(m[1]);
  }
  // Object.assign(window, { a, b }) is too dynamic to follow: skip the
  // handler checks rather than raise false alarms.
  const traceable = !/Object\.assign\(\s*(?:window|globalThis|self)\b/.test(html);
  return { globals, unanalysed, traceable };
}

function checkInlineHandlers(html: string, scan: ScriptScan, problems: AppProblem[]) {
  const { globals, unanalysed } = scan;
  const mightBeDefined = (name: string) =>
    !!unanalysed && new RegExp(`(?<![\\w$])${escapeRe(name)}(?![\\w$])`).test(unanalysed);
  // on*="name(" or on*="name." in markup and inside JS strings/templates.
  const handlerRe = new RegExp(
    `\\son(?:${HANDLER_EVENTS})\\s*=\\s*\\\\?["'\`]\\s*(?:return\\s+)?([A-Za-z_$][\\w$]*)\\s*[(.]`,
    "gi"
  );
  const missing = new Map<string, number>();
  const shadowed = new Map<string, number>();
  for (const m of html.matchAll(handlerRe)) {
    const name = m[1];
    const line = lineAt(html, m.index ?? 0);
    if (SHADOWED_IN_HANDLERS.has(name)) {
      if (globals.has(name) && !shadowed.has(name)) shadowed.set(name, line);
      continue;
    }
    if (globals.has(name) || HANDLER_SCOPE_NAMES.has(name) || mightBeDefined(name)) continue;
    if (name in globalThis) continue; // Math, JSON, parseInt, setTimeout, console…
    if (!missing.has(name)) missing.set(name, line);
  }
  const lines = html.split("\n");
  for (const [name, line] of shadowed) {
    problems.push({
      fatal: false,
      message: `An inline on* handler calls ${name}(), but inside on* attributes that name resolves to the browser's built-in ${name}() (on the element or document), not the app's function, so the app's ${name} never runs. Rename the function (for example ${name}Item) and update every call.${codeAtLine(lines, line)}`,
    });
  }
  for (const [name, line] of missing) {
    problems.push({
      fatal: false,
      message: `An inline on* handler uses ${name}, but no global named ${name} exists (functions declared inside DOMContentLoaded, an IIFE, a class or a module aren't visible to inline handlers), so clicking it throws a ReferenceError. Make it global (e.g. window.${name} = ${name}) or attach the listener with addEventListener.${codeAtLine(lines, line)}`,
    });
  }
}

function escapeRe(text: string) {
  return text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

function checkElementLookups(html: string, problems: AppProblem[]) {
  // Ids built at runtime (id="${x}", el.id = name, 'id="' + x) can't be
  // followed statically, so leave those documents alone.
  const dynamicIds =
    /(?<![\w-])id\s*=\s*\\?["'`]?\s*\$\{/.test(html) ||
    /(?<![\w-])id\s*=\s*\\?["']\s*["'`]\s*\+/.test(html) ||
    /\.id\s*=(?!=)\s*(?!["'`])/.test(html) ||
    /\.id\s*=(?!=)\s*["'`][^"'`\n]*["'`]\s*\+/.test(html) ||
    /setAttribute\(\s*["']id["']\s*,\s*(?!["'`])/.test(html);
  if (dynamicIds) return;

  const lookupRe =
    /(?:getElementById\(\s*(["'`])([\w-]+)\1\s*\)|querySelector(?:All)?\(\s*(["'`])#([\w-]+)\3\s*\))/g;
  const lookups = new Map<string, { count: number; line: number }>();
  for (const m of html.matchAll(lookupRe)) {
    const id = m[2] ?? m[4];
    const entry = lookups.get(id);
    if (entry) entry.count++;
    else lookups.set(id, { count: 1, line: lineAt(html, m.index ?? 0) });
  }

  const lines = html.split("\n");
  const missing: { id: string; line: number }[] = [];
  for (const [id, { count, line }] of lookups) {
    const mentions = html.match(new RegExp(`(?<![\\w-])${escapeRe(id)}(?![\\w-])`, "g"))?.length ?? 0;
    if (mentions <= count) missing.push({ id, line });
  }
  for (const { id, line } of missing.slice(0, 4)) {
    problems.push({
      fatal: false,
      message: `The code looks up the element #${id}, but no element with id "${id}" exists anywhere in the page, so the lookup returns null and anything using it throws. Add the element or fix the id.${codeAtLine(lines, line)}`,
    });
  }
}

/** Problems that would stop this app from working in a browser. */
export function findAppProblems(html: string): AppProblem[] {
  const problems: AppProblem[] = [];
  const lines = html.split("\n");
  const scan = checkScripts(html, lines, problems);
  if (scan.traceable) checkInlineHandlers(html, scan, problems);
  checkElementLookups(html, problems);
  return problems.slice(0, MAX_PROBLEMS);
}

/** Lower is better: one fatal problem outweighs several minor ones. */
export function problemScore(problems: AppProblem[]): number {
  return problems.reduce((sum, p) => sum + (p.fatal ? 10 : 1), 0);
}
