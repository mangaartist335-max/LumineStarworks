// The settings window. Every control here changes something real; values
// shown come from the shell, never from guesses.
import { formatBytes, formatWhen, percent } from "./lib/format.ts";
import { logoMark } from "./lib/brand.ts";
import {
  errorText,
  onEvent,
  shell,
  type AppPage,
  type ExportItem,
  type Link,
  type SettingsTab,
  type SettingsView,
  type UpdateProgress,
} from "./lib/ipc.ts";

const $ = <T extends HTMLElement = HTMLElement>(id: string) => document.getElementById(id) as T;
const TABS: SettingsTab[] = ["general", "workspace", "account", "updates", "about"];

$("side-mark").append(logoMark(26));
$("about-mark").append(logoMark(64));

function status(id: string, text: string, tone: "ok" | "error" | "" = "") {
  const node = $(id);
  node.textContent = text;
  if (tone) node.dataset.tone = tone;
  else delete node.dataset.tone;
}

// ── Tabs ────────────────────────────────────────────────────────────────
function selectTab(tab: SettingsTab, focus = false) {
  for (const name of TABS) {
    const button = $(`tab-${name}`);
    const selected = name === tab;
    button.setAttribute("aria-selected", String(selected));
    button.tabIndex = selected ? 0 : -1;
    $(`panel-${name}`).hidden = !selected;
    if (selected && focus) button.focus();
  }
  if (tab === "workspace") void renderExports();
  if (tab === "about") void renderAbout();
}

$("tabs").addEventListener("click", (event) => {
  const tab = (event.target as HTMLElement).closest<HTMLElement>("[data-tab]")?.dataset.tab as SettingsTab | undefined;
  if (tab) selectTab(tab);
});

$("tabs").addEventListener("keydown", (event) => {
  const current = TABS.findIndex((t) => $(`tab-${t}`).getAttribute("aria-selected") === "true");
  let next = current;
  if (event.key === "ArrowDown" || event.key === "ArrowRight") next = (current + 1) % TABS.length;
  else if (event.key === "ArrowUp" || event.key === "ArrowLeft") next = (current - 1 + TABS.length) % TABS.length;
  else if (event.key === "Home") next = 0;
  else if (event.key === "End") next = TABS.length - 1;
  else return;
  event.preventDefault();
  selectTab(TABS[next], true);
});

void onEvent<SettingsTab>("show-tab", (tab) => {
  if (TABS.includes(tab)) selectTab(tab, true);
});

// ── Switches ────────────────────────────────────────────────────────────
function setSwitch(id: string, on: boolean) {
  $(id).setAttribute("aria-checked", String(on));
}

function bindSwitch(id: string, statusId: string, apply: (on: boolean) => Promise<boolean>) {
  const node = $<HTMLButtonElement>(id);
  node.addEventListener("click", async () => {
    const wanted = node.getAttribute("aria-checked") !== "true";
    node.disabled = true;
    try {
      setSwitch(id, await apply(wanted));
      status(statusId, "Saved.", "ok");
    } catch (error) {
      status(statusId, errorText(error), "error");
    } finally {
      node.disabled = false;
    }
  });
}

let view: SettingsView;

function renderFolder() {
  $("export-dir").textContent = view.exportDir;
  $("export-default").hidden = !view.usingDefaultExportDir;
  $("reset-folder").hidden = view.usingDefaultExportDir;
}

async function load() {
  view = await shell.getSettings();
  if (view.prefs.reduceMotion) document.documentElement.dataset.motion = "reduce";

  setSwitch("autostart", view.launchAtLogin);
  setSwitch("reduce-motion", view.prefs.reduceMotion);
  setSwitch("reveal", view.prefs.revealAfterExport);
  setSwitch("auto-update", view.prefs.checkUpdatesAutomatically);
  $<HTMLInputElement>(view.prefs.reopenLastPage ? "resume-last" : "resume-dashboard").checked = true;
  renderFolder();

  const info = await shell.startupInfo();
  $("update-current").textContent = info.version;
  $("update-channel").textContent = info.channel === "beta" ? "Beta" : "Stable";
  $("updates-on").hidden = !view.updatesConfigured;
  $("updates-off").hidden = view.updatesConfigured;
  if (!view.updatesConfigured) {
    const about = await shell.aboutInfo();
    $("updates-off-site").hidden = !about.hasWebsite;
  }

  selectTab(view.initialTab && TABS.includes(view.initialTab) ? view.initialTab : "general");
}

bindSwitch("autostart", "general-status", (on) => shell.setLaunchAtLogin(on));
bindSwitch("reduce-motion", "general-status", async (on) => {
  const prefs = await shell.updateSetting({ key: "reduceMotion", value: on });
  if (prefs.reduceMotion) document.documentElement.dataset.motion = "reduce";
  else delete document.documentElement.dataset.motion;
  return prefs.reduceMotion;
});
bindSwitch("reveal", "workspace-status", async (on) => (await shell.updateSetting({ key: "revealAfterExport", value: on })).revealAfterExport);
bindSwitch("auto-update", "update-status", async (on) => (await shell.updateSetting({ key: "checkUpdatesAutomatically", value: on })).checkUpdatesAutomatically);

for (const id of ["resume-last", "resume-dashboard"]) {
  $<HTMLInputElement>(id).addEventListener("change", async () => {
    try {
      await shell.updateSetting({ key: "reopenLastPage", value: $<HTMLInputElement>("resume-last").checked });
      status("general-status", "Saved.", "ok");
    } catch (error) {
      status("general-status", errorText(error), "error");
    }
  });
}

// ── Workspace ───────────────────────────────────────────────────────────
$("change-folder").addEventListener("click", async () => {
  try {
    const picked = await shell.chooseExportFolder();
    if (picked) {
      view.exportDir = picked;
      view.usingDefaultExportDir = false;
      renderFolder();
      status("workspace-status", "New exports will be saved in this folder.", "ok");
    }
  } catch (error) {
    status("workspace-status", errorText(error), "error");
  }
});

$("reset-folder").addEventListener("click", async () => {
  try {
    view.exportDir = await shell.resetExportFolder();
    view.usingDefaultExportDir = true;
    renderFolder();
    status("workspace-status", "Back to the default folder.", "ok");
  } catch (error) {
    status("workspace-status", errorText(error), "error");
  }
});

$("open-folder").addEventListener("click", () =>
  shell.openExportsFolder().catch((error) => status("workspace-status", errorText(error), "error")),
);

function exportRow(item: ExportItem): HTMLLIElement {
  const li = document.createElement("li");
  const text = document.createElement("div");
  text.className = "export-text";
  const name = document.createElement("span");
  name.className = "export-name selectable";
  name.textContent = item.fileName;
  name.title = item.path;
  const meta = document.createElement("span");
  meta.className = "hint";
  meta.textContent = [formatBytes(item.sizeBytes), formatWhen(item.finishedAt), item.stillThere ? "" : "moved or deleted"]
    .filter(Boolean)
    .join(" · ");
  text.append(name, meta);
  const button = document.createElement("button");
  button.type = "button";
  button.className = "btn";
  button.textContent = "Show in folder";
  button.disabled = !item.stillThere;
  button.setAttribute("aria-label", `Show ${item.fileName} in File Explorer`);
  button.addEventListener("click", () =>
    shell.revealExport(item.id).catch((error) => status("workspace-status", errorText(error), "error")),
  );
  li.append(text, button);
  return li;
}

async function renderExports() {
  try {
    const items = await shell.listExports();
    $("exports").replaceChildren(...items.map(exportRow));
    $("exports-empty").hidden = items.length > 0;
    $("clear-exports").hidden = items.length === 0;
  } catch (error) {
    status("workspace-status", errorText(error), "error");
  }
}

$("clear-exports").addEventListener("click", async () => {
  await shell.clearExports();
  await renderExports();
  status("workspace-status", "List cleared. Your files are still in the folder.", "ok");
});

void onEvent("exports-changed", () => void renderExports());

// ── Account ─────────────────────────────────────────────────────────────
document.querySelectorAll<HTMLButtonElement>("[data-page]").forEach((button) =>
  button.addEventListener("click", () => void shell.openAppPage(button.dataset.page as AppPage)),
);

// ── Updates ─────────────────────────────────────────────────────────────
$("check-updates").addEventListener("click", async () => {
  const button = $<HTMLButtonElement>("check-updates");
  button.disabled = true;
  status("update-status", "Checking…");
  $("update-available").hidden = true;
  try {
    const result = await shell.checkForUpdate();
    if (result.state === "available") {
      $("update-title").textContent = `BuildBrief ${result.version} is available`;
      $("update-date").textContent = result.date ? `Released ${new Date(result.date).toLocaleDateString()}` : "";
      $("update-notes").textContent = result.notes ?? "";
      $("update-available").hidden = false;
      status("update-status", `You have ${result.currentVersion}.`);
    } else if (result.state === "upToDate") {
      status("update-status", `You're up to date (version ${result.currentVersion}).`, "ok");
    } else {
      status("update-status", "Updates aren't set up in this copy of BuildBrief.");
    }
  } catch (error) {
    status("update-status", errorText(error), "error");
  } finally {
    button.disabled = false;
  }
});

$("install-update").addEventListener("click", async () => {
  const button = $<HTMLButtonElement>("install-update");
  const bar = $("update-bar");
  button.disabled = true;
  bar.hidden = false;
  bar.dataset.indeterminate = "";
  status("update-status", "Downloading…");
  const stop = await onEvent<UpdateProgress>("update-progress", (progress) => {
    if (progress.phase === "installing") {
      status("update-status", "Verified. Installing… BuildBrief will restart in a moment.");
      bar.dataset.indeterminate = "";
      return;
    }
    const pct = percent(progress.downloaded, progress.total);
    if (pct === null) {
      status("update-status", `Downloading… ${formatBytes(progress.downloaded)}`);
    } else {
      delete bar.dataset.indeterminate;
      $("update-bar-fill").style.width = `${pct}%`;
      bar.setAttribute("aria-valuenow", String(pct));
      status("update-status", `Downloading… ${pct}%`);
    }
  });
  try {
    await shell.installUpdate();
  } catch (error) {
    status("update-status", errorText(error), "error");
    button.disabled = false;
    bar.hidden = true;
  } finally {
    stop();
  }
});

// ── About ───────────────────────────────────────────────────────────────
let aboutLoaded = false;
async function renderAbout() {
  if (aboutLoaded) return;
  try {
    const about = await shell.aboutInfo();
    aboutLoaded = true;
    $("about-version").textContent = `Version ${about.version} · ${about.channel === "beta" ? "Beta" : "Stable"} channel`;
    $("about-website").hidden = !about.hasWebsite;
    $("about-notes").hidden = !about.hasReleaseNotes;
    const rows: [string, string][] = [
      ["App ID", about.identifier],
      ["Version", about.version],
      ["WebView2 runtime", about.webviewVersion ?? "Unknown"],
      ["Tauri", about.tauriVersion],
    ];
    $("tech").replaceChildren(
      ...rows.flatMap(([term, value]) => {
        const dt = document.createElement("dt");
        dt.textContent = term;
        const dd = document.createElement("dd");
        dd.textContent = value;
        return [dt, dd];
      }),
    );
  } catch (error) {
    status("about-status", errorText(error), "error");
  }
}

document.querySelectorAll<HTMLButtonElement>("[data-link]").forEach((button) =>
  button.addEventListener("click", () =>
    shell.openLink(button.dataset.link as Link).catch((error) => status("about-status", errorText(error), "error")),
  ),
);
$("licenses").addEventListener("click", () =>
  shell.openLicenses().catch((error) => status("about-status", errorText(error), "error")),
);

load().catch((error) => status("general-status", errorText(error), "error"));
