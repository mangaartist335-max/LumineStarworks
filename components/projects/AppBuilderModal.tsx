"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import {
  AlertCircle,
  Download,
  Hammer,
  Loader2,
  Monitor,
  RotateCw,
  Smartphone,
  Sparkles,
  Wrench,
  X,
} from "lucide-react";
import { Button } from "@/components/ui/Button";
import { usePollForApp } from "@/lib/usePollForApp";
import { downloadTextFile } from "@/lib/markdown";
import { cn, slugify } from "@/lib/utils";
import type { ProjectRow } from "@/lib/types";
import { playSfx } from "@/lib/sfx";
import { withAudioBoost } from "@/lib/audio-boost";
import { APP_ERROR_MESSAGE_TYPE, prepareAppPreview } from "@/lib/app-runtime";

const BUILD_STEPS = [
  "Reading your blueprint…",
  "Sketching the screens…",
  "Picking colours and layout…",
  "Wiring up the features…",
  "Adding sample data…",
  "Polishing the details…",
  "Almost there…",
];

const FIX_STEPS = [
  "Finding what went wrong…",
  "Fixing it…",
  "Double-checking everything…",
  "Almost there…",
];

const MAX_REPORTED_ERRORS = 6;

// The built app is untrusted generated code. It runs in an iframe sandbox
// WITHOUT allow-same-origin, so it gets an opaque origin: it can't read
// BuildBrief's cookies, storage or session, or reach into this page.
const SANDBOX = "allow-scripts allow-forms allow-modals allow-pointer-lock";

type Device = "phone" | "desktop";
type Job = "build" | "fix";

export function AppBuilderModal({
  open,
  onClose,
  onBuilt,
  project,
}: {
  open: boolean;
  onClose: () => void;
  onBuilt?: () => void;
  project: ProjectRow;
}) {
  const { polling, start, stop } = usePollForApp();
  const [html, setHtml] = useState<string | null>(project.app_html);
  const [error, setError] = useState<string | null>(
    project.app_status === "failed" ? project.app_error : null
  );
  const [isBuilding, setIsBuilding] = useState(project.app_status === "building");
  const [starting, setStarting] = useState(false);
  const [device, setDevice] = useState<Device>(
    project.project_type === "Mobile App" ? "phone" : "desktop"
  );
  const [previewKey, setPreviewKey] = useState(0);
  const [job, setJob] = useState<Job>("build");
  // Errors the app reported while being used, since the preview last loaded.
  const [appErrors, setAppErrors] = useState<string[]>([]);
  const [notice, setNotice] = useState<string | null>(null);
  const [canUpgrade, setCanUpgrade] = useState(false);
  const iframeRef = useRef<HTMLIFrameElement>(null);

  const reloadPreview = useCallback(() => {
    setAppErrors([]);
    setPreviewKey((k) => k + 1);
  }, []);

  const watch = useCallback(
    (current: Job) => {
      start(project.id, {
        onDone: (built, unfinished) => {
          if (unfinished) {
            playSfx("error");
            setNotice(unfinished);
          } else {
            playSfx(current === "fix" ? "success" : "fanfare");
            setNotice(null);
            onBuilt?.();
          }
          setHtml(built);
          setError(null);
          setIsBuilding(false);
          reloadPreview();
        },
        onFailed: (message) => {
          playSfx("error");
          setError(message);
          setIsBuilding(false);
        },
      });
    },
    [project.id, start, onBuilt, reloadPreview]
  );

  // Errors come from the app inside the sandboxed preview. Only messages from
  // that exact frame count, and they're only ever shown or sent back to the
  // server as plain text.
  useEffect(() => {
    function onMessage(event: MessageEvent) {
      if (!iframeRef.current || event.source !== iframeRef.current.contentWindow) return;
      const data = event.data as { type?: unknown; message?: unknown } | null;
      if (data?.type !== APP_ERROR_MESSAGE_TYPE || typeof data.message !== "string") return;
      const message = data.message.trim().slice(0, 500);
      if (!message) return;
      setAppErrors((list) =>
        list.includes(message) || list.length >= MAX_REPORTED_ERRORS ? list : [...list, message]
      );
    }
    window.addEventListener("message", onMessage);
    return () => window.removeEventListener("message", onMessage);
  }, []);

  // Pick up a build that's already running whenever the window opens.
  useEffect(() => {
    if (open && isBuilding && !polling) watch(job);
  }, [open, isBuilding, polling, watch, job]);

  useEffect(() => stop, [stop]);

  useEffect(() => {
    if (!open) return;
    function onKey(e: KeyboardEvent) {
      if (e.key === "Escape") onClose();
    }
    document.addEventListener("keydown", onKey);
    document.body.style.overflow = "hidden";
    return () => {
      document.removeEventListener("keydown", onKey);
      document.body.style.overflow = "";
    };
  }, [open, onClose]);

  async function startJob(next: Job) {
    setStarting(true);
    setError(null);
    setNotice(null);
    playSfx("start");
    try {
      const res = await fetch(`/api/projects/${project.id}/build-app`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(next === "fix" ? { fixErrors: appErrors } : {}),
      });
      const data = await res.json().catch(() => ({}));
      setCanUpgrade(!res.ok && !!data.upgrade);
      if (!res.ok) throw new Error(data.error || "Couldn't start the build. Please try again.");
      setJob(next);
      setIsBuilding(true);
      watch(next);
    } catch (err) {
      playSfx("error");
      setError(err instanceof Error ? err.message : "Couldn't start the build. Please try again.");
    } finally {
      setStarting(false);
    }
  }

  const handleBuild = () => startJob("build");
  const handleFix = () => startJob("fix");

  function handleDownload() {
    if (!html) return;
    playSfx("success");
    downloadTextFile(`${slugify(project.name) || "app"}.html`, withAudioBoost(html), "text/html");
  }

  if (!open || typeof document === "undefined") return null;

  const showPreview = !!html && !isBuilding;

  return createPortal(
    <div className="fixed inset-0 z-50 flex items-center justify-center p-2 sm:p-4">
      <div className="absolute inset-0 bg-black/75 backdrop-blur-sm" onClick={onClose} />
      {/* min-w-0: never wider than the screen, even with a very long project name. */}
      <div className="relative flex h-full max-h-[94vh] w-full min-w-0 max-w-6xl flex-col overflow-hidden rounded-xl border border-border-strong bg-surface shadow-2xl">
        {/* One row on every screen: the name shortens with "…" before any button moves. */}
        <div className="flex items-center gap-1.5 border-b border-border px-3 py-3 sm:gap-2 sm:px-5">
          <div className="mr-auto flex min-w-0 flex-1 items-center gap-2">
            <Hammer className="h-4 w-4 shrink-0 text-accent" aria-hidden="true" />
            <h2 className="truncate text-base font-semibold">{project.name}</h2>
          </div>

          {showPreview && (
            <>
              <div className="hidden rounded-lg border border-border p-0.5 sm:flex">
                <DeviceButton active={device === "phone"} onClick={() => setDevice("phone")} label="Phone">
                  <Smartphone className="h-4 w-4" />
                </DeviceButton>
                <DeviceButton active={device === "desktop"} onClick={() => setDevice("desktop")} label="Desktop">
                  <Monitor className="h-4 w-4" />
                </DeviceButton>
              </div>
              <Button variant="ghost" size="sm" onClick={reloadPreview} title="Restart the app" aria-label="Restart the app">
                <RotateCw className="h-4 w-4" aria-hidden="true" />
                <span className="hidden sm:inline">Restart</span>
              </Button>
              <Button variant="secondary" size="sm" onClick={handleDownload} title="Download the app" aria-label="Download the app">
                <Download className="h-4 w-4" aria-hidden="true" />
                <span className="hidden sm:inline">Download</span>
              </Button>
              <Button size="sm" onClick={handleBuild} disabled={starting}>
                {starting ? <Loader2 className="h-4 w-4 animate-spin" /> : <Sparkles className="h-4 w-4" />}
                Rebuild
              </Button>
            </>
          )}

          <button
            type="button"
            onClick={onClose}
            className="flex h-8 w-8 shrink-0 items-center justify-center rounded-md text-muted hover:bg-surface-hover hover:text-foreground"
            aria-label="Close"
          >
            <X className="h-4 w-4" aria-hidden="true" />
          </button>
        </div>

        {error && showPreview && (
          <ErrorBox message={error} upgrade={canUpgrade} className="mx-4 mt-3 sm:mx-5" />
        )}
        {notice && showPreview && !error && (
          <NoticeBox message={notice} onDismiss={() => setNotice(null)} className="mx-4 mt-3 sm:mx-5" />
        )}
        {showPreview && appErrors.length > 0 && (
          <FixBanner errors={appErrors} starting={starting} onFix={handleFix} className="mx-4 mt-3 sm:mx-5" />
        )}

        <div className="relative min-h-0 flex-1 bg-background">
          {isBuilding ? (
            <BuildingState
              key={job}
              steps={job === "fix" ? FIX_STEPS : BUILD_STEPS}
              title={job === "fix" ? "Fixing your app" : undefined}
            />
          ) : showPreview ? (
            <div className="flex h-full items-center justify-center p-3 sm:p-5">
              <div
                className={cn(
                  "h-full overflow-hidden bg-white shadow-xl",
                  device === "phone"
                    ? "aspect-[9/19] max-w-full rounded-[2rem] border-[6px] border-neutral-800"
                    : "w-full rounded-lg border border-border"
                )}
              >
                <iframe
                  key={previewKey}
                  ref={iframeRef}
                  title={`${project.name} app preview`}
                  srcDoc={html ? prepareAppPreview(html) : ""}
                  sandbox={SANDBOX}
                  referrerPolicy="no-referrer"
                  className="h-full w-full border-0 bg-white"
                />
              </div>
            </div>
          ) : (
            <IdleState
              projectName={project.name}
              error={error}
              upgrade={canUpgrade}
              starting={starting}
              onBuild={handleBuild}
            />
          )}
        </div>
      </div>
    </div>,
    document.body
  );
}

function DeviceButton({
  active,
  onClick,
  label,
  children,
}: {
  active: boolean;
  onClick: () => void;
  label: string;
  children: React.ReactNode;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={label}
      aria-pressed={active}
      title={label}
      className={cn(
        "flex h-7 w-8 items-center justify-center rounded-md transition-colors",
        active ? "bg-surface-hover text-foreground" : "text-muted hover:text-foreground"
      )}
    >
      {children}
    </button>
  );
}

function ErrorBox({
  message,
  upgrade,
  className,
}: {
  message: string;
  upgrade?: boolean;
  className?: string;
}) {
  return (
    <div
      className={cn(
        "flex items-start gap-2 rounded-lg border border-danger/30 bg-danger/10 px-3.5 py-2.5 text-left text-sm text-danger",
        className
      )}
    >
      <AlertCircle className="mt-0.5 h-4 w-4 shrink-0" />
      <span>
        {message}
        {upgrade && (
          <>
            {" "}
            <a href="/pricing" className="font-medium underline underline-offset-2">
              See plans
            </a>
          </>
        )}
      </span>
    </div>
  );
}

function NoticeBox({
  message,
  onDismiss,
  className,
}: {
  message: string;
  onDismiss: () => void;
  className?: string;
}) {
  return (
    <div
      className={cn(
        "flex items-start gap-2 rounded-lg border border-warning/30 bg-warning/10 px-3.5 py-2.5 text-left text-sm text-foreground",
        className
      )}
    >
      <AlertCircle className="mt-0.5 h-4 w-4 shrink-0 text-warning" />
      <span className="flex-1">{message}</span>
      <button
        type="button"
        onClick={onDismiss}
        className="-m-1 flex h-6 w-6 shrink-0 items-center justify-center rounded text-muted hover:text-foreground"
        aria-label="Dismiss"
      >
        <X className="h-3.5 w-3.5" />
      </button>
    </div>
  );
}

function FixBanner({
  errors,
  starting,
  onFix,
  className,
}: {
  errors: string[];
  starting: boolean;
  onFix: () => void;
  className?: string;
}) {
  const [showDetails, setShowDetails] = useState(false);
  return (
    <div
      role="status"
      className={cn(
        "animate-fade-up rounded-lg border border-accent/30 bg-accent/10 px-3.5 py-2.5 text-sm",
        className
      )}
    >
      <div className="flex flex-wrap items-center gap-x-3 gap-y-2">
        <Wrench className="h-4 w-4 shrink-0 text-accent" />
        <p className="min-w-0 flex-1">
          <span className="font-medium text-foreground">Something in this app isn&apos;t working right.</span>{" "}
          <span className="text-muted">BuildBrief can fix it for you in about a minute.</span>{" "}
          <button
            type="button"
            onClick={() => setShowDetails((v) => !v)}
            className="text-xs text-muted-foreground underline-offset-2 hover:text-foreground hover:underline"
          >
            {showDetails ? "Hide details" : "Details"}
          </button>
        </p>
        <Button size="sm" onClick={onFix} disabled={starting}>
          {starting ? <Loader2 className="h-4 w-4 animate-spin" /> : <Sparkles className="h-4 w-4" />}
          Fix it for me
        </Button>
      </div>
      {showDetails && (
        <ul className="mt-2 space-y-1 border-t border-accent/20 pt-2 font-mono text-xs text-muted">
          {errors.map((e) => (
            <li key={e} className="break-words">
              {e}
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}

function IdleState({
  projectName,
  error,
  upgrade,
  starting,
  onBuild,
}: {
  projectName: string;
  error: string | null;
  upgrade: boolean;
  starting: boolean;
  onBuild: () => void;
}) {
  return (
    <div className="flex h-full flex-col items-center justify-center overflow-y-auto px-6 py-10 text-center">
      <div className="mb-5 flex h-14 w-14 items-center justify-center rounded-2xl accent-gradient text-white">
        <Hammer className="h-6 w-6" />
      </div>
      <h3 className="text-xl font-semibold sm:text-2xl">
        {error ? "Let's give it another go" : `Turn ${projectName} into a working app`}
      </h3>
      <p className="mt-2 max-w-md text-sm text-muted">
        BuildBrief builds a real, clickable version of your idea from your plan. Try it
        right here, then download it as a single file that opens in any browser.
      </p>
      <ul className="mt-5 space-y-1.5 text-left text-sm text-muted">
        <li>✨ Your MVP features, working for real</li>
        <li>🎨 A polished design with sample content</li>
        <li>🔊 Sound effects, with a mute button</li>
        <li>📦 One file you can share or keep building on</li>
      </ul>
      {error && <ErrorBox message={error} upgrade={upgrade} className="mt-6 max-w-md" />}
      <Button size="lg" className="mt-7" onClick={onBuild} disabled={starting}>
        {starting ? <Loader2 className="h-4 w-4 animate-spin" /> : <Sparkles className="h-4 w-4" />}
        {error ? "Try again" : "Build my app"}
      </Button>
      <p className="mt-3 text-xs text-muted">Usually takes a minute or two.</p>
      <p className="mt-4 max-w-md text-xs text-muted">
        Built by AI from your blueprint, so each build comes out a little different. It&apos;s a
        working prototype: test it before sharing it with real users or real data.
      </p>
    </div>
  );
}

function BuildingState({ steps, title }: { steps: string[]; title?: string }) {
  const [step, setStep] = useState(0);
  const [seconds, setSeconds] = useState(0);
  const startedRef = useRef<number | null>(null);

  useEffect(() => {
    const id = setInterval(() => {
      if (startedRef.current === null) startedRef.current = Date.now();
      const elapsed = Math.floor((Date.now() - startedRef.current) / 1000);
      setSeconds(elapsed);
      setStep(Math.min(Math.floor(elapsed / 12), steps.length - 1));
    }, 1000);
    return () => clearInterval(id);
  }, [steps.length]);

  return (
    <div className="flex h-full flex-col items-center justify-center px-6 text-center">
      <div className="mb-6 flex h-14 w-14 items-center justify-center rounded-full border border-border-strong bg-surface">
        <Loader2 className="h-6 w-6 animate-spin text-accent" />
      </div>
      {title && <p className="mb-1 text-xs font-medium uppercase tracking-wider text-accent">{title}</p>}
      <p key={step} className="animate-fade-up text-base font-medium text-foreground">
        {steps[step]}
      </p>
      <div className="mt-5 h-1.5 w-64 overflow-hidden rounded-full bg-surface-hover">
        <div
          className="h-full rounded-full accent-gradient transition-all duration-1000"
          style={{ width: `${Math.min(95, 8 + seconds * 0.8)}%` }}
        />
      </div>
      <p className="mt-4 text-sm text-muted-foreground">
        Building your app usually takes a minute or two. You can close this window: the build
        keeps going and will be here when you come back.
      </p>
    </div>
  );
}
