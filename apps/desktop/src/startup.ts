// The startup screen. Each step shown is real work done by the shell:
// preferences are loaded, BuildBrief's servers are contacted, then the
// workspace opens. No artificial delays.
import { connectionMessage, retryDelay } from "./lib/format.ts";
import { logoMark, waves } from "./lib/brand.ts";
import { errorText, shell, type Connection } from "./lib/ipc.ts";

type Step = "prefs" | "connect" | "open";
const ORDER: Step[] = ["prefs", "connect", "open"];

const $ = <T extends HTMLElement>(id: string) => document.getElementById(id) as T;

document.querySelector(".backdrop")?.append(waves());
$("mark").append(logoMark(88));

function setStep(step: Step | "done") {
  const index = step === "done" ? ORDER.length : ORDER.indexOf(step);
  for (const [i, name] of ORDER.entries()) {
    const li = document.querySelector<HTMLLIElement>(`li[data-step="${name}"]`);
    if (li) li.dataset.state = i < index ? "done" : i === index ? "active" : "waiting";
  }
  const bar = document.querySelector<HTMLElement>(".bar");
  if (bar) {
    bar.dataset.step = String(index);
    bar.setAttribute("aria-valuenow", String(index));
  }
}

let attempt = 0;
let countdown: number | undefined;

function clearCountdown() {
  if (countdown !== undefined) window.clearInterval(countdown);
  countdown = undefined;
}

function showProblem(title: string, body: string, detail = "") {
  $("progress").hidden = true;
  $("problem").hidden = false;
  $("problem-title").textContent = title;
  $("problem-body").textContent = body;
  $("problem-detail").textContent = detail;

  // Try again automatically, waiting a little longer each time.
  clearCountdown();
  let left = retryDelay(attempt);
  const note = $("retry-note");
  const tick = () => {
    note.textContent = `Trying again in ${left} second${left === 1 ? "" : "s"}…`;
    if (left <= 0) {
      clearCountdown();
      void start();
    }
    left -= 1;
  };
  tick();
  countdown = window.setInterval(tick, 1000);
  attempt += 1;
}

function hideProblem() {
  clearCountdown();
  $("problem").hidden = true;
  $("progress").hidden = false;
}

async function start() {
  hideProblem();
  try {
    setStep("prefs");
    const info = await shell.startupInfo();
    if (info.reduceMotion) document.documentElement.dataset.motion = "reduce";
    $("version").textContent = `Version ${info.version}${info.channel === "beta" ? " (beta)" : ""}`;

    setStep("connect");
    const connection: Connection = await shell.checkConnection();
    const message = connectionMessage(connection);
    if (message) {
      const detail = connection.state === "offline" ? connection.reason : "";
      showProblem(message.title, message.body, detail);
      return;
    }

    setStep("open");
    await shell.openWorkspace();
    setStep("done");
  } catch (error) {
    showProblem("BuildBrief couldn't start", "Something unexpected happened while starting up. Trying again usually fixes it.", errorText(error));
  }
}

$("retry").addEventListener("click", () => {
  attempt = 0;
  void start();
});
$("open-exports").addEventListener("click", () => void shell.openExportsFolder().catch(() => undefined));
$("open-settings").addEventListener("click", () => void shell.openSettings("general").catch(() => undefined));

// Reconnected: no need to wait for the countdown.
window.addEventListener("online", () => {
  if (!$("problem").hidden) {
    attempt = 0;
    void start();
  }
});

void start();
