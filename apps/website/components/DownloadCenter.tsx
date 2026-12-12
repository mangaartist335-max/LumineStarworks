"use client";

import { AnimatePresence, motion, useReducedMotion } from "motion/react";
import { ArrowRight, Check, Clock, Copy, Download, ExternalLink, Globe, Laptop, LifeBuoy, Monitor, ShieldAlert, ShieldCheck, Smartphone, Tablet } from "lucide-react";
import Link from "next/link";
import { useId, useRef, useState, useSyncExternalStore } from "react";
import { buttonClasses } from "@/components/ui/Button";
import type { PlatformEntry } from "@/config/platforms";
import { detectPlatform } from "@/lib/platform";
import { formatBytes, isPlatformId, releaseFileName, type InstallerRelease, type PlatformId } from "@/lib/release-info";
import { cn } from "@/lib/cn";

const ICONS: Record<PlatformId, typeof Monitor> = { windows: Monitor, macos: Laptop, web: Globe, android: Smartphone, ios: Tablet };

const noSubscribe = () => () => {};

function browserPlatform(): PlatformId {
  const nav = navigator as Navigator & { userAgentData?: { platform?: string } };
  return detectPlatform({ userAgent: nav.userAgent, uaDataPlatform: nav.userAgentData?.platform, maxTouchPoints: nav.maxTouchPoints });
}

function urlPlatform(): PlatformId | null {
  const value = new URLSearchParams(window.location.search).get("platform");
  return isPlatformId(value) ? value : null;
}

function formatDate(iso: string) {
  return new Date(`${iso}T00:00:00Z`).toLocaleDateString("en-US", { year: "numeric", month: "long", day: "numeric", timeZone: "UTC" });
}

/**
 * The platform picker and download panel. The visitor's platform is detected
 * in the browser to pre-select a tab; ?platform=… in the address wins. Native
 * downloads appear only for validated releases; otherwise the panel says
 * plainly that the installer isn't released and points to the web app.
 */
export function DownloadCenter({ platforms, appUrl, supportEmail }: { platforms: PlatformEntry[]; appUrl: string; supportEmail: string }) {
  // Read from the browser after hydration (the server renders the Web tab).
  const detected = useSyncExternalStore(noSubscribe, browserPlatform, () => null);
  const fromUrl = useSyncExternalStore(noSubscribe, urlPlatform, () => null);
  const [choice, setChoice] = useState<PlatformId | null>(null);
  const selected: PlatformId = choice ?? fromUrl ?? detected ?? "web";
  const tabsRef = useRef<(HTMLButtonElement | null)[]>([]);
  const baseId = useId();
  const reduce = useReducedMotion();

  const choose = (id: PlatformId, focus = false) => {
    setChoice(id);
    const url = new URL(window.location.href);
    url.searchParams.set("platform", id);
    window.history.replaceState(null, "", url);
    if (focus) tabsRef.current[platforms.findIndex((p) => p.id === id)]?.focus();
  };

  const index = platforms.findIndex((p) => p.id === selected);
  const entry = platforms[index] ?? platforms[0];

  return (
    <div className="glass glow-border rounded-3xl p-3 sm:p-5">
      <div
        role="tablist"
        aria-label="Choose your platform"
        className="grid grid-cols-2 gap-2 sm:grid-cols-5"
        onKeyDown={(event) => {
          const keys: Record<string, number> = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 };
          if (event.key in keys) {
            event.preventDefault();
            choose(platforms[(index + keys[event.key] + platforms.length) % platforms.length].id, true);
          } else if (event.key === "Home" || event.key === "End") {
            event.preventDefault();
            choose(platforms[event.key === "Home" ? 0 : platforms.length - 1].id, true);
          }
        }}
      >
        {platforms.map((p, i) => {
          const Icon = ICONS[p.id];
          const isSelected = p.id === selected;
          return (
            <button
              key={p.id}
              ref={(el) => {
                tabsRef.current[i] = el;
              }}
              id={`${baseId}-tab-${p.id}`}
              role="tab"
              type="button"
              aria-selected={isSelected}
              aria-controls={`${baseId}-panel`}
              tabIndex={isSelected ? 0 : -1}
              onClick={() => choose(p.id)}
              className={cn(
                "relative flex flex-col items-center gap-2 rounded-2xl border px-3 py-4 text-sm font-medium transition-colors",
                isSelected ? "border-lavender/50 bg-violet/10 text-white" : "border-line bg-white/[0.02] text-silver hover:border-line-strong hover:text-white",
                i === platforms.length - 1 && "col-span-2 sm:col-span-1",
              )}
            >
              <Icon className={cn("h-5 w-5", isSelected ? "text-lavender" : "")} aria-hidden="true" />
              {p.label}
              {detected === p.id ? <span className="text-[10px] font-normal text-success">Your device</span> : <span className="text-[10px] font-normal opacity-0" aria-hidden="true">·</span>}
            </button>
          );
        })}
      </div>

      <div id={`${baseId}-panel`} role="tabpanel" aria-labelledby={`${baseId}-tab-${entry.id}`} className="mt-3">
        <AnimatePresence mode="wait" initial={false}>
          <motion.div
            key={entry.id}
            initial={reduce ? { opacity: 0 } : { opacity: 0, y: 8 }}
            animate={{ opacity: 1, y: 0 }}
            exit={reduce ? { opacity: 0 } : { opacity: 0, y: -8 }}
            transition={{ duration: 0.2 }}
            className="rounded-2xl border border-line bg-midnight/60 p-5 sm:p-7"
          >
            <PlatformPanel entry={entry} appUrl={appUrl} supportEmail={supportEmail} />
          </motion.div>
        </AnimatePresence>
      </div>
    </div>
  );
}

function PlatformPanel({ entry, appUrl, supportEmail }: { entry: PlatformEntry; appUrl: string; supportEmail: string }) {
  const release = entry.release;
  return (
    <div className="grid gap-8 lg:grid-cols-[1.2fr_1fr]">
      <div>
        <h2 className="text-2xl font-semibold tracking-tight">{entry.title}</h2>
        <p className="mt-2 text-silver">{entry.summary}</p>

        {release ? (
          <InstallerDownload release={release} appUrl={appUrl} supportEmail={supportEmail} />
        ) : (
          <div className="mt-6 space-y-3">
            {entry.id !== "web" ? (
              <div className="flex gap-3 rounded-2xl border border-line bg-white/[0.03] p-4 text-sm">
                <Clock className="mt-0.5 h-4 w-4 shrink-0 text-warning" aria-hidden="true" />
                <div>
                  <p className="font-medium text-white">{entry.nativeStatus === "coming-soon" ? "Native app: coming soon" : "No separate app needed"}</p>
                  <p className="mt-0.5 text-silver">{entry.nativeNote}</p>
                </div>
              </div>
            ) : null}
            <div className="flex flex-col gap-2 sm:flex-row">
              <a href={appUrl} className={buttonClasses({ size: "lg" })}>
                Open BuildBrief{entry.id === "web" ? "" : " in your browser"}
                <ArrowRight className="h-4 w-4" aria-hidden="true" />
              </a>
              <a href={`${appUrl}/auth/sign-up`} className={buttonClasses({ variant: "secondary", size: "lg" })}>
                Create a free account
              </a>
            </div>
          </div>
        )}
      </div>

      <div className="rounded-2xl border border-line bg-white/[0.02] p-5">
        <h3 className="text-sm font-semibold text-lavender">{entry.id === "web" ? "Get started" : release ? "Or use the web app" : "Install from your browser"}</h3>
        <ol className="mt-3 space-y-3">
          {entry.webSteps.map((step, i) => (
            <li key={step} className="flex gap-3 text-sm">
              <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-white/[0.07] text-xs font-semibold">{i + 1}</span>
              <span className="pt-0.5 text-white/90">{step}</span>
            </li>
          ))}
        </ol>
        <p className="mt-4 text-xs text-silver">
          Need help?{" "}
          <Link href="/support#installation" className="text-white underline decoration-white/30 underline-offset-4 hover:decoration-white">
            Installation help
          </Link>
        </p>
      </div>
    </div>
  );
}

function InstallerDownload({ release, appUrl, supportEmail }: { release: InstallerRelease; appUrl: string; supportEmail: string }) {
  const [started, setStarted] = useState(false);
  const [copied, setCopied] = useState(false);
  const fileName = releaseFileName(release);

  const copyChecksum = async () => {
    try {
      await navigator.clipboard.writeText(release.sha256);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 2000);
    } catch {
      setCopied(false);
    }
  };

  return (
    <div className="mt-6">
      <a
        href={release.url}
        download={fileName}
        rel="noopener"
        onClick={() => setStarted(true)}
        className={buttonClasses({ size: "lg" })}
        data-testid="installer-download"
      >
        <Download className="h-4 w-4" aria-hidden="true" />
        Download {fileName}
      </a>
      <p className="mt-2 text-xs text-silver">
        Version {release.version} · {formatBytes(release.sizeBytes)} · {release.architecture}
        {release.channel === "beta" ? " · Beta" : ""}
      </p>

      {started ? (
        <div role="status" className="mt-5 rounded-2xl border border-success/30 bg-success/[0.07] p-4 text-sm">
          <p className="font-medium text-white">
            Downloading BuildBrief {release.version} for Windows ({fileName})
          </p>
          <ol className="mt-2 list-decimal space-y-1 pl-5 text-silver">
            <li>Open {fileName} from your Downloads folder.</li>
            <li>Follow the BuildBrief setup wizard.</li>
            <li>Launch BuildBrief and sign in, or create a free account.</li>
          </ol>
          <p className="mt-3 text-silver">
            Download didn&apos;t start?{" "}
            <a href={release.url} download={fileName} rel="noopener" className="text-white underline underline-offset-4">
              Try again
            </a>
            {" · "}
            <Link href="/support#installation" className="text-white underline underline-offset-4">
              Help center
            </Link>
            {" · "}
            <a href={appUrl} className="text-white underline underline-offset-4">
              Continue in your browser
            </a>
          </p>
        </div>
      ) : null}

      <dl className="mt-6 grid grid-cols-[auto_1fr] gap-x-6 gap-y-2.5 rounded-2xl border border-line bg-white/[0.02] p-4 text-sm">
        <dt className="text-silver">Version</dt>
        <dd>{release.version}</dd>
        <dt className="text-silver">Released</dt>
        <dd>{formatDate(release.releaseDate)}</dd>
        <dt className="text-silver">File size</dt>
        <dd>{formatBytes(release.sizeBytes)}</dd>
        <dt className="text-silver">Works on</dt>
        <dd>{release.minimumOs}</dd>
        <dt className="text-silver">Processor</dt>
        <dd>{release.architecture === "x64" ? "64-bit (x64)" : release.architecture === "arm64" ? "ARM64" : "Universal"}</dd>
        <dt className="text-silver">Format</dt>
        <dd>{release.format === "msi" ? "Windows Installer (.msi)" : "Setup wizard (.exe)"}</dd>
        <dt className="text-silver">Code signing</dt>
        <dd className="flex items-center gap-1.5">
          {release.signed ? (
            <>
              <ShieldCheck className="h-4 w-4 text-success" aria-hidden="true" />
              Signed
            </>
          ) : (
            <>
              <ShieldAlert className="h-4 w-4 text-warning" aria-hidden="true" />
              Not code-signed (Windows may show a SmartScreen warning)
            </>
          )}
        </dd>
        <dt className="text-silver">SHA-256</dt>
        <dd className="min-w-0">
          <span className="flex items-start gap-2">
            <code className="min-w-0 font-mono text-xs break-all text-white/90">{release.sha256}</code>
            <button
              type="button"
              onClick={copyChecksum}
              aria-label="Copy SHA-256 checksum"
              className="shrink-0 rounded-md p-1 text-silver hover:bg-white/[0.07] hover:text-white"
            >
              {copied ? <Check className="h-3.5 w-3.5 text-success" aria-hidden="true" /> : <Copy className="h-3.5 w-3.5" aria-hidden="true" />}
            </button>
          </span>
        </dd>
        <dt className="text-silver">Release notes</dt>
        <dd>
          <Link href={release.releaseNotesUrl} className="inline-flex items-center gap-1 text-white underline underline-offset-4">
            What&apos;s new
            <ExternalLink className="h-3 w-3" aria-hidden="true" />
          </Link>
        </dd>
      </dl>
      <p className="mt-3 flex items-center gap-1.5 text-xs text-silver">
        <LifeBuoy className="h-3.5 w-3.5" aria-hidden="true" />
        Problems installing? Email{" "}
        <a href={`mailto:${supportEmail}`} className="text-white underline underline-offset-4">
          {supportEmail}
        </a>
      </p>
    </div>
  );
}
