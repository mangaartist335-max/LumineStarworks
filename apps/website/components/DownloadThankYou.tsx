"use client";

import { ArrowRight, BookOpen, Check, Copy, Download, LifeBuoy, RotateCw } from "lucide-react";
import Link from "next/link";
import { useEffect, useState } from "react";
import { buttonClasses } from "@/components/ui/Button";
import { formatBytes, releaseFileName, type InstallerRelease } from "@/lib/release-info";

const STEPS = [
  { title: "Open the downloaded installer", body: (file: string) => `Find ${file} in your Downloads folder (or your browser's downloads list) and open it.` },
  { title: "Follow the BuildBrief installation wizard", body: () => "Accept the terms, choose your shortcuts and select Install. It takes less than a minute and doesn't need administrator rights." },
  { title: "Launch BuildBrief", body: () => "Leave “Launch BuildBrief” ticked at the end, or open it from the Start menu or your desktop." },
  { title: "Sign in and begin creating", body: () => "Use your BuildBrief account, or create a free one. Your projects are the same as on the web." },
];

/**
 * Starts the download once (the browser keeps this page open while the file
 * downloads) and explains what comes next. It never claims the download or
 * the installation finished: the browser and the wizard show that.
 */
export function DownloadThankYou({ release, appUrl }: { release: InstallerRelease | null; appUrl: string }) {
  const [copied, setCopied] = useState(false);
  const [started, setStarted] = useState(false);

  useEffect(() => {
    if (!release) return;
    const key = `buildbrief-download-${release.version}`;
    let already = false;
    try {
      already = window.sessionStorage.getItem(key) === "1";
      window.sessionStorage.setItem(key, "1");
    } catch {
      // Storage can be blocked; starting the download is what matters.
    }
    if (!already) window.location.assign(release.url);
    // Setting state after starting the download only changes the wording.
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setStarted(true);
  }, [release]);

  if (!release) {
    return (
      <div className="flex flex-wrap gap-3">
        <a href={appUrl} className={buttonClasses({ size: "lg" })}>
          Open BuildBrief in your browser
          <ArrowRight className="h-4 w-4" aria-hidden="true" />
        </a>
        <Link href="/download" className={buttonClasses({ variant: "secondary", size: "lg" })}>
          Back to downloads
        </Link>
      </div>
    );
  }

  const file = releaseFileName(release);
  const copy = async () => {
    try {
      await navigator.clipboard.writeText(release.sha256);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 2000);
    } catch {
      setCopied(false);
    }
  };

  return (
    <div>
      <div role="status" className="rounded-2xl border border-line bg-surface p-5 text-sm">
        <p className="flex items-center gap-2 font-medium text-white">
          <Download className="h-4 w-4 text-lavender" aria-hidden="true" />
          {started ? "Your download should start in a moment." : "Starting your download…"}
        </p>
        <p className="mt-1 text-silver">
          {file} · {formatBytes(release.sizeBytes)}. If nothing happens,{" "}
          <a href={release.url} rel="noopener" className="text-white underline underline-offset-4" data-testid="retry-download">
            download it again
          </a>
          .
        </p>
      </div>

      <h2 className="mt-10 text-xl font-semibold tracking-tight">Install BuildBrief</h2>
      <ol className="mt-5 grid gap-3">
        {STEPS.map((step, i) => (
          <li key={step.title} className="flex gap-4 rounded-2xl border border-line bg-white/[0.02] p-4">
            <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-gradient-to-br from-electric to-violet text-xs font-semibold">
              {i + 1}
            </span>
            <span>
              <span className="block font-medium">{step.title}</span>
              <span className="mt-0.5 block text-sm text-silver">{step.body(file)}</span>
            </span>
          </li>
        ))}
      </ol>

      <p className="mt-5 text-sm text-silver">
        {release.signed
          ? "BuildBrief is signed by Lumine StarWorks. If Windows asks before opening it, check that the publisher shows Lumine StarWorks."
          : "This installer isn't code-signed, so Windows may ask you to confirm before opening it."}
      </p>

      <div className="mt-8 grid gap-3 sm:grid-cols-2">
        <a href={release.url} rel="noopener" className="flex items-center gap-3 rounded-2xl border border-line bg-surface p-4 text-sm transition-colors hover:border-line-strong">
          <RotateCw className="h-4 w-4 text-lavender" aria-hidden="true" />
          Download again
        </a>
        <Link href="/support#installation" className="flex items-center gap-3 rounded-2xl border border-line bg-surface p-4 text-sm transition-colors hover:border-line-strong">
          <LifeBuoy className="h-4 w-4 text-lavender" aria-hidden="true" />
          Installation help
        </Link>
        <Link href="/docs" className="flex items-center gap-3 rounded-2xl border border-line bg-surface p-4 text-sm transition-colors hover:border-line-strong">
          <BookOpen className="h-4 w-4 text-lavender" aria-hidden="true" />
          Getting started guide
        </Link>
        <a href={appUrl} className="flex items-center gap-3 rounded-2xl border border-line bg-surface p-4 text-sm transition-colors hover:border-line-strong">
          <ArrowRight className="h-4 w-4 text-lavender" aria-hidden="true" />
          Use BuildBrief in your browser instead
        </a>
      </div>

      <div className="mt-8 rounded-2xl border border-line bg-white/[0.02] p-4 text-sm">
        <p className="text-silver">To check the file is genuine, compare its SHA-256 checksum with this one:</p>
        <p className="mt-2 flex items-start gap-2">
          <code className="min-w-0 font-mono text-xs break-all text-white/90" data-testid="thank-you-sha256">
            {release.sha256}
          </code>
          <button
            type="button"
            onClick={copy}
            aria-label="Copy SHA-256 checksum"
            className="shrink-0 rounded-md p-1 text-silver hover:bg-white/[0.07] hover:text-white"
          >
            {copied ? <Check className="h-3.5 w-3.5 text-success" aria-hidden="true" /> : <Copy className="h-3.5 w-3.5" aria-hidden="true" />}
          </button>
        </p>
      </div>
    </div>
  );
}
