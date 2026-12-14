"use client";

import { ArrowRight, BookOpen, Check, Copy, Download, LifeBuoy, RotateCw } from "lucide-react";
import Image from "next/image";
import Link from "next/link";
import { useEffect, useState } from "react";
import { buttonClasses } from "@/components/ui/Button";
import { track } from "@/lib/analytics";
import { formatBytes, releaseFileName, type InstallerRelease } from "@/lib/release-info";

const STEPS = [
  {
    title: "Open",
    body: (file: string, signed: boolean) =>
      `Open ${file} from your Downloads folder, or from your browser's downloads list.` +
      (signed
        ? ""
        : " If your browser stops the download, open its downloads list and choose Download suspicious file or Keep. If Windows shows \u201cWindows protected your PC\u201d, select More info, then Run anyway."),
    image: "/install/wizard-1-welcome.webp",
    alt: "The BuildBrief setup wizard's welcome screen",
  },
  {
    title: "Install",
    body: () => "Follow the BuildBrief installation wizard: accept the terms, choose your shortcuts and select Install. No administrator rights needed.",
    image: "/install/wizard-5-ready.webp",
    alt: "The Ready to install screen, summarising the install folder and shortcuts",
  },
  {
    title: "Create",
    body: () => "Launch BuildBrief, sign in or create a free account, and describe your first idea.",
    image: "/install/wizard-7-finish.webp",
    alt: "The final screen: BuildBrief is ready, with Launch BuildBrief ticked",
  },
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
    if (!already) {
      // The browser starting the transfer, not a finished download or install.
      track("installer_download_initiated", { platform: release.platform, version: release.version });
      window.location.assign(release.url);
    }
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

      <h2 className="mt-12 text-xl font-semibold tracking-tight">Install BuildBrief in three steps</h2>
      <ol className="mt-5 grid gap-4 md:grid-cols-3">
        {STEPS.map((step, i) => (
          <li key={step.title} className="overflow-hidden rounded-2xl border border-line bg-white/[0.02]">
            <Image src={step.image} alt={step.alt} width={497} height={333} className="w-full border-b border-line" sizes="(min-width: 768px) 300px, 100vw" />
            <div className="flex gap-3 p-4">
              <span className="flex h-7 w-7 shrink-0 items-center justify-center rounded-full bg-gradient-to-br from-electric to-violet text-xs font-semibold">
                {i + 1}
              </span>
              <span>
                <span className="block font-medium">{step.title}</span>
                <span className="mt-0.5 block text-sm text-silver">{step.body(file, release.signed)}</span>
              </span>
            </div>
          </li>
        ))}
      </ol>
      <p className="mt-3 text-xs text-silver">Screens from the BuildBrief setup wizard. On your PC, buttons follow your Windows style.</p>

      <div className="mt-10 grid gap-4 md:grid-cols-2">
        <section aria-labelledby="ty-release" className="rounded-2xl border border-line bg-surface p-5 text-sm">
          <h2 id="ty-release" className="font-semibold">This release</h2>
          <dl className="mt-3 grid grid-cols-[auto_1fr] gap-x-5 gap-y-1.5">
            <dt className="text-silver">Version</dt>
            <dd>
              {release.version}
              {release.channel === "beta" ? " (beta)" : ""}
            </dd>
            <dt className="text-silver">File</dt>
            <dd className="break-all">{file}</dd>
            <dt className="text-silver">Size</dt>
            <dd>{formatBytes(release.sizeBytes)}</dd>
            <dt className="text-silver">Signed</dt>
            <dd>{release.signed ? "Yes, by Lumine StarWorks" : "No"}</dd>
          </dl>
          <Link href={release.releaseNotesUrl} className="mt-3 inline-block text-white underline underline-offset-4">
            Release notes
          </Link>
        </section>
        <section aria-labelledby="ty-requirements" className="rounded-2xl border border-line bg-surface p-5 text-sm">
          <h2 id="ty-requirements" className="font-semibold">System requirements</h2>
          <ul className="mt-3 space-y-1.5 text-silver">
            <li>{release.minimumOs}, {release.architecture === "arm64" ? "ARM64" : "64-bit (x64)"}</li>
            <li>An internet connection to sign in, plan and build</li>
            <li>Microsoft Edge WebView2 Runtime (built into Windows 11; setup installs it if it&apos;s missing)</li>
            <li>About 10 MB of free space</li>
          </ul>
        </section>
      </div>

      <p className="mt-5 text-sm text-silver">
        {release.signed
          ? "BuildBrief is signed by Lumine StarWorks. If Windows asks before opening it, check that the publisher shows Lumine StarWorks."
          : "This early-access installer isn't code-signed yet, so Windows will probably show \u201cWindows protected your PC\u201d. Select More info, then Run anyway. A signed version will arrive as an update."}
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
