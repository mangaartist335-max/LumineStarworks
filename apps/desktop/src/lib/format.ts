// Small, pure helpers for the bundled pages (unit tested in tests/unit).
import type { Connection } from "./ipc.ts";

export function formatBytes(bytes: number | null | undefined): string {
  if (bytes == null || !Number.isFinite(bytes) || bytes < 0) return "";
  if (bytes < 1024) return `${bytes} B`;
  const units = ["KB", "MB", "GB"];
  let value = bytes / 1024;
  let unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit += 1;
  }
  return `${value >= 10 ? Math.round(value) : value.toFixed(1)} ${units[unit]}`;
}

/** "just now", "5 minutes ago", "yesterday", or a date. `now` in ms. */
export function formatWhen(unixSeconds: number, now = Date.now()): string {
  const diff = Math.max(0, Math.round(now / 1000 - unixSeconds));
  if (diff < 45) return "just now";
  const minutes = Math.round(diff / 60);
  if (minutes < 60) return `${minutes} minute${minutes === 1 ? "" : "s"} ago`;
  const hours = Math.round(diff / 3600);
  if (hours < 24) return `${hours} hour${hours === 1 ? "" : "s"} ago`;
  const days = Math.round(diff / 86400);
  if (days === 1) return "yesterday";
  if (days < 7) return `${days} days ago`;
  return new Date(unixSeconds * 1000).toLocaleDateString(undefined, { year: "numeric", month: "short", day: "numeric" });
}

export interface ConnectionMessage {
  title: string;
  body: string;
}

/** What to tell the person when the workspace can't be opened. */
export function connectionMessage(connection: Connection): ConnectionMessage | null {
  switch (connection.state) {
    case "online":
      return null;
    case "serverTrouble":
      return {
        title: "BuildBrief is having a moment",
        body: `BuildBrief's servers didn't respond properly (error ${connection.status}). This is usually short-lived. Your projects are safe.`,
      };
    case "offline":
      return {
        title: "You're offline",
        body: "BuildBrief needs an internet connection to sign in, plan and build. Your desktop settings and exported files are still here.",
      };
  }
}

/** Seconds to wait before automatic retry number `attempt` (0-based). */
export function retryDelay(attempt: number): number {
  const steps = [10, 20, 30, 60];
  return steps[Math.min(Math.max(0, attempt), steps.length - 1)];
}

/** Percent for a progress bar, or null when the total is unknown. */
export function percent(done: number, total: number | null | undefined): number | null {
  if (!total || total <= 0) return null;
  return Math.max(0, Math.min(100, Math.round((done / total) * 100)));
}
