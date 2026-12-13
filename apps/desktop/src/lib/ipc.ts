// Typed calls into the BuildBrief desktop shell (src-tauri/src/commands.rs).
import { invoke } from "@tauri-apps/api/core";
import { listen, type UnlistenFn } from "@tauri-apps/api/event";

export type Connection =
  | { state: "online"; millis: number }
  | { state: "serverTrouble"; status: number }
  | { state: "offline"; reason: string };

export interface StartupInfo {
  version: string;
  channel: "stable" | "beta";
  appHost: string;
  reduceMotion: boolean;
}

export interface Prefs {
  exportDir: string | null;
  revealAfterExport: boolean;
  reopenLastPage: boolean;
  checkUpdatesAutomatically: boolean;
  reduceMotion: boolean;
  zoom: number;
  lastPath: string | null;
}

export type PrefChange =
  | { key: "revealAfterExport"; value: boolean }
  | { key: "reopenLastPage"; value: boolean }
  | { key: "checkUpdatesAutomatically"; value: boolean }
  | { key: "reduceMotion"; value: boolean };

export type SettingsTab = "general" | "workspace" | "account" | "updates" | "about";

export interface SettingsView {
  prefs: Prefs;
  exportDir: string;
  defaultExportDir: string;
  usingDefaultExportDir: boolean;
  launchAtLogin: boolean;
  updatesConfigured: boolean;
  initialTab: SettingsTab | null;
}

export interface ExportItem {
  id: number;
  fileName: string;
  path: string;
  sizeBytes: number | null;
  finishedAt: number;
  stillThere: boolean;
}

export type UpdateStatus =
  | { state: "notConfigured" }
  | { state: "upToDate"; currentVersion: string }
  | { state: "available"; currentVersion: string; version: string; notes: string | null; date: string | null };

export type UpdateProgress =
  | { phase: "downloading"; downloaded: number; total: number | null }
  | { phase: "installing" };

export interface AboutInfo {
  version: string;
  channel: "stable" | "beta";
  tauriVersion: string;
  webviewVersion: string | null;
  identifier: string;
  hasWebsite: boolean;
  hasReleaseNotes: boolean;
}

export type AppPage = "dashboard" | "newProject" | "account" | "billing" | "pricing" | "support";
export type Link = "website" | "docs" | "releaseNotes" | "support" | "privacy" | "terms" | "webView2Download";

export const shell = {
  startupInfo: () => invoke<StartupInfo>("startup_info"),
  checkConnection: () => invoke<Connection>("check_connection"),
  openWorkspace: () => invoke<void>("open_workspace"),
  openSettings: (tab?: SettingsTab) => invoke<void>("open_settings", { tab: tab ?? null }),
  getSettings: () => invoke<SettingsView>("get_settings"),
  updateSetting: (change: PrefChange) => invoke<Prefs>("update_setting", { change }),
  setLaunchAtLogin: (enabled: boolean) => invoke<boolean>("set_launch_at_login", { enabled }),
  chooseExportFolder: () => invoke<string | null>("choose_export_folder"),
  resetExportFolder: () => invoke<string>("reset_export_folder"),
  openExportsFolder: () => invoke<void>("open_exports_folder"),
  listExports: () => invoke<ExportItem[]>("list_exports"),
  revealExport: (id: number) => invoke<void>("reveal_export", { id }),
  clearExports: () => invoke<void>("clear_exports"),
  openAppPage: (page: AppPage) => invoke<void>("open_app_page", { page }),
  openLink: (link: Link) => invoke<void>("open_link", { link }),
  checkForUpdate: () => invoke<UpdateStatus>("check_for_update"),
  installUpdate: () => invoke<void>("install_update"),
  aboutInfo: () => invoke<AboutInfo>("about_info"),
  openLicenses: () => invoke<void>("open_licenses"),
};

export function onEvent<T>(name: string, handler: (payload: T) => void): Promise<UnlistenFn> {
  return listen<T>(name, (event) => handler(event.payload));
}

/** Commands reject with a plain string message from the shell. */
export function errorText(error: unknown): string {
  if (typeof error === "string") return error;
  if (error instanceof Error) return error.message;
  return "Something went wrong.";
}
