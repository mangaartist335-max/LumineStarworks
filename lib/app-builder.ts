import "server-only";
import Anthropic from "@anthropic-ai/sdk";
import {
  BriefGenerationError,
  MODEL,
  anthropicErrorMessage,
  client,
  isRetryable,
  maxTokensFor,
  sleep,
} from "@/lib/anthropic";
import { findAppProblems, problemScore } from "@/lib/app-checks";
import { applyEdits, parseEditBlocks } from "@/lib/app-edits";
import type { BuildBrief, ProjectType } from "@/lib/types";

export interface BuildAppParams {
  name: string;
  projectType: ProjectType;
  idea: string;
  brief: BuildBrief;
}

const SYSTEM_PROMPT = `You are an expert front-end engineer and game developer. You turn a product blueprint into a polished, working, single-file web app that someone can play with immediately.

Hard requirements (the app runs inside a locked-down sandboxed iframe, so these are not optional):
- Output ONE complete HTML document and nothing else: start with <!DOCTYPE html> and end with </html>. No markdown, no code fences, no explanations before or after.
- Everything inline: all CSS in <style>, all JavaScript in <script>. Plain modern JavaScript, no build step, no frameworks.
- No external resources at all: no CDN scripts, no web fonts, no remote images, no fetch/XHR/WebSocket calls. Use system fonts, CSS, inline SVG and emoji for visuals.
- Storage may be blocked. Keep state in memory, and if you persist with localStorage, wrap every access in try/catch so the app still works without it.
- No login screens and no real backend. Seed the app with realistic, specific sample data so it feels alive on first load, and make adding, editing and deleting work in memory.

Quality bar:
- Implement every High-priority MVP feature for real (working buttons, forms, state changes, navigation between screens). Medium-priority ones if they fit. Never leave TODOs, placeholder text, "coming soon" stubs or dead buttons.
- It should look like a real, modern product: a cohesive colour palette, good spacing, rounded corners, clear hierarchy, hover/active states, smooth small transitions, and a friendly empty state where relevant.
- Fully responsive. For a mobile app, design a phone-sized app layout (max-width around 440px, centred) with bottom or top navigation. For a website or SaaS, a responsive layout that works from phone to desktop.
- For a game: a playable game on <canvas> or the DOM with a title screen, clear instructions, score/progress, win or game-over state, and a restart button. Support keyboard AND touch/click controls. Use requestAnimationFrame for animation.
- Sound effects: add short, pleasant sound effects synthesized with the Web Audio API (oscillators with gain envelopes, no audio files). Create the AudioContext lazily on the first click/tap/keypress (browsers block audio before a user gesture), make them clearly audible (individual sound peaks around 0.5–0.8; prefer triangle, square or sawtooth waves, which carry better than sine), include a visible mute/unmute toggle, and wrap audio code in try/catch so the app still works without sound. Games: sounds for the main action, scoring, combos or power-ups, taking damage, game over and winning. Apps: subtle sounds for key moments like adding, completing, deleting and success.
- Make it feel finished: a clear app header with an emoji or inline-SVG logo, colours defined once as CSS variables, comfortable tap targets (at least 44px), readable contrast, and animations that respect prefers-reduced-motion.
- Keep the code tidy and reasonably compact (aim for well under 1,500 lines) so it finishes in one go.

Reliability (the app must work the first time, with zero console errors):
- Put all JavaScript in ONE <script> block at the end of <body>, so every element already exists when it runs.
- Wire events with addEventListener (or event delegation for lists you render). If you ever use inline onclick attributes, the functions they call must be global, and must not be named remove, clear, open, close, submit, reset, focus, blur, click, select, before, after, append or prepend (inside on* attributes those names resolve to built-in element/document methods).
- Never name top-level variables or functions top, name, history, location, status, parent, self, length or event: they collide with built-in window properties.
- Every element you look up (getElementById / querySelector) must exist in the HTML or be created before it's used.
- Before you finish, trace the main flows once in your head: every function you call is defined, every id you look up exists, and nothing runs before the data it needs.`;

function bulletList(items: string[]): string {
  return items.map((item) => `- ${item}`).join("\n");
}

function buildUserPrompt({ name, projectType, idea, brief }: BuildAppParams): string {
  return [
    `Build a working web version of "${name}" (project type: ${projectType}).`,
    `Original idea:\n${idea}`,
    `Overview:\n${brief.projectOverview}`,
    `Product goal:\n${brief.productGoal}`,
    `Target user:\n${brief.targetUser}`,
    `MVP features:\n${bulletList(
      brief.mvpFeatures.map((f) => `[${f.priority}] ${f.name}: ${f.description}`)
    )}`,
    `Screens:\n${bulletList(
      brief.screens.map(
        (s) =>
          `${s.name}: ${s.purpose}` +
          (s.components.length ? ` | components: ${s.components.join(", ")}` : "") +
          (s.interactions.length ? ` | interactions: ${s.interactions.join("; ")}` : "")
      )
    )}`,
    `User flow:\n${bulletList(brief.userFlow)}`,
    `UI components:\n${bulletList(brief.uiComponents.map((c) => `${c.name}: ${c.description}`))}`,
    `Definition of done:\n${bulletList(brief.definitionOfDone)}`,
    "The tech stack in the blueprint is for the eventual production build; ignore it here and build the single self-contained HTML file described in your instructions. Output only the HTML document now.",
  ].join("\n\n");
}

const MAX_ATTEMPTS = 2;

// Everything for one build has to finish inside the route's 300-second
// window (maxDuration), with a little room left to save the result.
const BUILD_BUDGET_MS = 280_000;
// Only start a follow-up request when there's realistically time to finish it.
const MIN_CONTINUE_MS = 75_000;
const MIN_REPAIR_MS = 35_000;
const REPAIR_MAX_TOKENS = 12_000;
const MAX_REPAIR_ROUNDS = 2;

const OUT_OF_TIME_MESSAGE =
  "The build ran out of time. Please try again: each build comes out a little different, and most finish in a couple of minutes.";
const TOO_BIG_MESSAGE =
  "The app got too big to finish in one go. Try building again: each build comes out a little different.";

interface ClaudeRequest {
  model: string;
  system: string;
  messages: Anthropic.MessageParam[];
  maxTokens: number;
  deadline: number;
}

const timeLeft = (deadline: number) => deadline - Date.now();

async function requestClaude({ model, system, messages, maxTokens, deadline }: ClaudeRequest): Promise<Anthropic.Message> {
  const anthropic = client();
  let lastError: unknown;
  for (let attempt = 0; attempt < MAX_ATTEMPTS; attempt++) {
    const remaining = timeLeft(deadline);
    if (remaining < 5_000) throw new BriefGenerationError(OUT_OF_TIME_MESSAGE);
    const signal = AbortSignal.timeout(remaining);
    try {
      const stream = anthropic.messages.stream(
        { model, max_tokens: maxTokens, system, messages },
        { signal }
      );
      return await stream.finalMessage();
    } catch (error) {
      if (signal.aborted) throw new BriefGenerationError(OUT_OF_TIME_MESSAGE, { cause: error });
      lastError = error;
      console.error("[app-builder.request]", {
        attempt: attempt + 1,
        message: error instanceof Error ? error.message : String(error),
        status: (error as { status?: unknown })?.status,
      });
      if (attempt >= MAX_ATTEMPTS - 1 || !isRetryable(error)) break;
      await sleep(1500);
    }
  }
  const detail = anthropicErrorMessage(lastError);
  throw new BriefGenerationError(
    detail
      ? `Claude request failed: ${detail}`
      : "Claude didn't respond. Please try building again.",
    { cause: lastError }
  );
}

function textOf(message: Anthropic.Message): string {
  return message.content
    .filter((block): block is Anthropic.TextBlock => block.type === "text")
    .map((block) => block.text)
    .join("");
}

function assertNotRefused(message: Anthropic.Message) {
  if (message.stop_reason === "refusal") {
    throw new BriefGenerationError(
      "Claude declined to build this app. Try adjusting the idea and rebuilding."
    );
  }
}

const CONTINUE_PROMPT =
  "You ran out of room. Continue the HTML document from exactly where you stopped: output only the remaining text, starting with the very next character. Don't repeat anything, and don't add explanations or code fences.";

/** Joins a continuation onto the first part, dropping any repeated overlap. */
export function joinContinuation(first: string, rest: string): string {
  const next = rest.replace(/^\s*```(?:html)?[ \t]*\n/i, "");
  const maxOverlap = Math.min(400, first.length, next.length);
  for (let size = maxOverlap; size >= 12; size--) {
    if (first.endsWith(next.slice(0, size))) return first + next.slice(size);
  }
  return first + next;
}

// ---- Targeted repairs ------------------------------------------------------

const REPAIR_SYSTEM_PROMPT = `You fix bugs in single-file HTML apps. The app runs inside a sandboxed iframe or phone web view: no network, and storage may be unavailable.

Reply ONLY with edit blocks in exactly this format:

<<<<<<< FIND
exact lines copied from the current file
=======
the replacement lines
>>>>>>> REPLACE

Rules:
- FIND must be copied character for character from the file (same indentation) and match exactly one place. Add a nearby line or two if needed to make it unique, but keep it short.
- Use as many blocks as you need, in file order, without overlapping.
- Fix the root cause of every listed problem, and anything else you spot that would make the app throw or stop working. Change nothing else: keep the design, features, content and sounds exactly as they are.
- No explanations, no markdown, nothing outside the blocks.`;

/**
 * One repair round: Claude replies with small find/replace edits, which are
 * applied here. Returns null when nothing could be applied.
 */
async function repairOnce(
  html: string,
  problems: string[],
  deadline: number,
  model: string
): Promise<string | null> {
  const message = await requestClaude({
    model,
    system: REPAIR_SYSTEM_PROMPT,
    maxTokens: REPAIR_MAX_TOKENS,
    deadline,
    messages: [
      {
        role: "user",
        content: `Problems to fix:\n${problems.map((p) => `- ${p}`).join("\n")}\n\nThe current file:\n<file>\n${html}\n</file>\n\nReply with the edit blocks now.`,
      },
    ],
  });
  assertNotRefused(message);
  const edits = parseEditBlocks(textOf(message));
  const result = applyEdits(html, edits);
  console.info("[app-builder.repair]", { edits: edits.length, applied: result.applied, skipped: result.skipped });
  if (!result.applied || result.html === html) return null;
  return extractHtmlDocument(result.html) ?? null;
}

/**
 * Checks the app for problems that would break it in a browser and, while
 * time allows, has Claude fix them. Never makes an app worse: a repair that
 * leaves more serious problems than before is thrown away.
 */
async function polishApp(html: string, deadline: number, model: string): Promise<string> {
  let current = html;
  let problems = findAppProblems(current);
  for (let round = 0; round < MAX_REPAIR_ROUNDS && problems.length; round++) {
    if (timeLeft(deadline) < MIN_REPAIR_MS) break;
    console.info("[app-builder.checks]", { round, problems: problems.map((p) => p.message.split("\n")[0]) });
    let repaired: string | null;
    try {
      repaired = await repairOnce(current, problems.map((p) => p.message), deadline, model);
    } catch (error) {
      console.error("[app-builder.polish]", error instanceof Error ? error.message : error);
      break;
    }
    if (!repaired) break;
    const after = findAppProblems(repaired);
    if (problemScore(after) > problemScore(problems)) break;
    current = repaired;
    problems = after;
  }
  if (problems.length) {
    console.warn("[app-builder.checks.remaining]", problems.map((p) => p.message.split("\n")[0]));
  }
  return current;
}

/** Adds the app's own line of code to a reported error, when it names one. */
function describeRuntimeError(error: string, lines: string[]): string {
  const line = Number(/\(line (\d+)\)\s*$/.exec(error)?.[1]);
  const code = line >= 1 && line <= lines.length ? lines[line - 1].trim() : "";
  return code ? `${error}\n  Line ${line}: ${code.slice(0, 200)}` : error;
}

// ---- Entry points ----------------------------------------------------------

/**
 * `model` overrides ANTHROPIC_MODEL for this build (Pro+ builds with the
 * premium model when one is configured).
 */
export async function buildAppHtml(params: BuildAppParams, model: string = MODEL): Promise<string> {
  const deadline = Date.now() + BUILD_BUDGET_MS;
  const prompt = buildUserPrompt(params);
  const maxTokens = maxTokensFor(model);
  const first = await requestClaude({
    model,
    system: SYSTEM_PROMPT,
    maxTokens,
    deadline,
    messages: [{ role: "user", content: prompt }],
  });
  assertNotRefused(first);

  let text = textOf(first);
  if (first.stop_reason === "max_tokens") {
    // Ran out of room: ask for the rest instead of starting over.
    if (!text || timeLeft(deadline) < MIN_CONTINUE_MS) throw new BriefGenerationError(TOO_BIG_MESSAGE);
    const rest = await requestClaude({
      model,
      system: SYSTEM_PROMPT,
      maxTokens,
      deadline,
      messages: [
        { role: "user", content: prompt },
        { role: "assistant", content: first.content },
        { role: "user", content: CONTINUE_PROMPT },
      ],
    });
    assertNotRefused(rest);
    if (rest.stop_reason === "max_tokens") throw new BriefGenerationError(TOO_BIG_MESSAGE);
    text = joinContinuation(text, textOf(rest));
  }

  const html = extractHtmlDocument(text);
  if (!html) {
    throw new BriefGenerationError(
      "Claude's reply didn't contain a complete app. Please try building again."
    );
  }
  return polishApp(html, deadline, model);
}

/**
 * Fixes problems someone ran into while using their app (errors reported by
 * the preview), plus anything the static checks find, without rebuilding.
 */
export async function fixAppHtml(
  html: string,
  reportedErrors: string[],
  model: string = MODEL
): Promise<string> {
  const deadline = Date.now() + BUILD_BUDGET_MS;
  const lines = html.split("\n");
  const problems = [
    ...reportedErrors.map((error) => `While using the app, the browser reported: ${describeRuntimeError(error, lines)}`),
    ...findAppProblems(html).map((p) => p.message),
  ];
  const repaired = await repairOnce(html, problems, deadline, model);
  if (!repaired) {
    throw new BriefGenerationError(
      "BuildBrief couldn't find a safe fix this time. Your app is unchanged: try the fix again, or use Rebuild for a fresh version."
    );
  }
  return polishApp(repaired, deadline, model);
}

/**
 * Pulls the HTML document out of the reply, ignoring any code fences or
 * chatter around it (backticks inside the app itself are left alone).
 */
export function extractHtmlDocument(text: string): string | null {
  const lower = text.toLowerCase();
  let start = lower.indexOf("<!doctype html");
  if (start === -1) start = lower.indexOf("<html");
  const end = lower.lastIndexOf("</html>");
  if (start === -1 || end === -1 || end < start) return null;
  const html = text.slice(start, end + "</html>".length).trim();
  return html.toLowerCase().startsWith("<!doctype") ? html : `<!DOCTYPE html>\n${html}`;
}
