// Targeted repairs for built apps. Rather than asking Claude to rewrite a
// whole app (slow, and it can drift), BuildBrief asks for small
// find-and-replace blocks and applies them here:
//
//   <<<<<<< FIND
//   exact text from the current file
//   =======
//   replacement text
//   >>>>>>> REPLACE
//
// Pure functions, so they can be tested without calling Claude.

export interface AppEdit {
  find: string;
  replace: string;
}

export interface ApplyEditsResult {
  html: string;
  applied: number;
  skipped: number;
}

const BLOCK_RE = /<{5,9} ?FIND[^\n]*\n([\s\S]*?)\n={5,9}[ \t]*\n([\s\S]*?)>{5,9} ?REPLACE/g;

export function parseEditBlocks(text: string): AppEdit[] {
  const edits: AppEdit[] = [];
  const normalized = text.replace(/\r\n/g, "\n");
  for (const m of normalized.matchAll(BLOCK_RE)) {
    const find = m[1];
    // The replacement runs up to the marker line; drop that line's newline.
    const replace = m[2].endsWith("\n") ? m[2].slice(0, -1) : m[2];
    if (find.trim()) edits.push({ find, replace });
  }
  return edits;
}

function escapeRe(text: string) {
  return text.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

/** Where `find` occurs exactly once, or null when it's missing or ambiguous. */
function locate(html: string, find: string): { start: number; end: number } | null {
  const first = html.indexOf(find);
  if (first !== -1) {
    if (html.indexOf(find, first + 1) !== -1) return null;
    return { start: first, end: first + find.length };
  }
  // Models sometimes get indentation or trailing spaces slightly wrong:
  // retry matching line by line with flexible surrounding whitespace.
  const lines = find.split("\n").map((line) => line.trim());
  while (lines.length && !lines[0]) lines.shift();
  while (lines.length && !lines[lines.length - 1]) lines.pop();
  if (!lines.length) return null;
  const pattern = lines.map((line) => `[ \\t]*${escapeRe(line)}[ \\t]*`).join("\\r?\\n");
  const matches = [...html.matchAll(new RegExp(pattern, "g"))];
  if (matches.length !== 1) return null;
  const start = matches[0].index ?? 0;
  return { start, end: start + matches[0][0].length };
}

export function applyEdits(html: string, edits: AppEdit[]): ApplyEditsResult {
  let current = html;
  let applied = 0;
  let skipped = 0;
  for (const edit of edits) {
    const at = locate(current, edit.find);
    if (!at) {
      skipped++;
      continue;
    }
    current = current.slice(0, at.start) + edit.replace + current.slice(at.end);
    applied++;
  }
  return { html: current, applied, skipped };
}
