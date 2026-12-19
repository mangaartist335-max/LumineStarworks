"use client";

import { useEffect, useState, useSyncExternalStore } from "react";
import Link from "next/link";
import { Button } from "@/components/ui/Button";
import { Modal } from "@/components/ui/Modal";
import {
  OPTIONAL_TECHNOLOGIES,
  onConsentChange,
  onOpenCookiePreferences,
  openCookiePreferences,
  readConsent,
  usesOptionalTechnologies,
  writeConsent,
  type ConsentCategory,
  type ConsentState,
} from "@/lib/consent";

const CATEGORIES = Object.keys(OPTIONAL_TECHNOLOGIES) as ConsentCategory[];

function subscribe(callback: () => void) {
  return onConsentChange(callback);
}

/** The visitor's saved choice (decidedAt is null until they choose). */
function useConsent(): ConsentState | null {
  return useSyncExternalStore(
    subscribe,
    () => {
      const state = readConsent();
      return `${state.analytics}|${state.marketing}|${state.decidedAt ?? ""}`;
    },
    () => null
  ) === null
    ? null
    : readConsent();
}

/**
 * Cookie preferences: a dialog anyone can open from the footer, plus a
 * small first-visit banner that only appears when BuildBrief actually uses
 * an optional technology (today it uses none, so no banner interrupts).
 */
export function CookieConsent() {
  const consent = useConsent();
  const [open, setOpen] = useState(false);
  const [draft, setDraft] = useState<Pick<ConsentState, ConsentCategory>>({
    analytics: false,
    marketing: false,
  });

  useEffect(
    () =>
      onOpenCookiePreferences(() => {
        const current = readConsent();
        setDraft({ analytics: current.analytics, marketing: current.marketing });
        setOpen(true);
      }),
    []
  );

  function save(choice: Pick<ConsentState, ConsentCategory>) {
    writeConsent(choice);
    setOpen(false);
  }

  const showBanner = consent !== null && consent.decidedAt === null && usesOptionalTechnologies() && !open;

  return (
    <>
      {showBanner && (
        <div
          role="region"
          aria-label="Cookie choices"
          className="fixed inset-x-3 bottom-3 z-40 mx-auto max-w-xl rounded-xl border border-border-strong bg-surface p-4 shadow-2xl sm:inset-x-6"
        >
          <p className="text-sm text-foreground">
            We use essential cookies to keep you signed in. With your permission we&apos;d also use
            optional ones. <Link href="/cookies" className="text-accent underline">Cookie Policy</Link>
          </p>
          <div className="mt-3 flex flex-wrap gap-2">
            <Button size="sm" variant="secondary" onClick={() => save({ analytics: false, marketing: false })}>
              Reject optional
            </Button>
            <Button size="sm" variant="secondary" onClick={() => save({ analytics: true, marketing: true })}>
              Accept all
            </Button>
            <Button size="sm" variant="ghost" onClick={openCookiePreferences}>
              Customize
            </Button>
          </div>
        </div>
      )}

      <Modal open={open} onClose={() => setOpen(false)} title="Cookie preferences">
        <div className="space-y-4 text-sm">
          <p className="text-muted">
            Choose which optional technologies BuildBrief may use on this device. You can change this
            any time from <strong className="text-foreground">Cookie preferences</strong> at the bottom
            of every page. Details are in our{" "}
            <Link href="/cookies" className="text-accent underline" onClick={() => setOpen(false)}>
              Cookie Policy
            </Link>
            .
          </p>

          <fieldset className="rounded-lg border border-border p-3.5">
            <legend className="sr-only">Essential</legend>
            <div className="flex items-start justify-between gap-3">
              <div>
                <p className="font-medium text-foreground">Essential</p>
                <p className="mt-0.5 text-muted">
                  Keeps you signed in, remembers settings you choose (like sound) and makes the app
                  work offline. BuildBrief can&apos;t work without these.
                </p>
              </div>
              <span className="shrink-0 rounded-full bg-background-elevated px-2 py-0.5 text-xs text-muted">
                Always on
              </span>
            </div>
          </fieldset>

          {CATEGORIES.map((category) => {
            const info = OPTIONAL_TECHNOLOGIES[category];
            const id = `consent-${category}`;
            return (
              <div key={category} className="rounded-lg border border-border p-3.5">
                <div className="flex items-start justify-between gap-3">
                  <div>
                    <label htmlFor={id} className="font-medium text-foreground">
                      {info.label}
                    </label>
                    <p id={`${id}-desc`} className="mt-0.5 text-muted">
                      {info.description}{" "}
                      {info.inUse.length
                        ? `Used: ${info.inUse.join(", ")}.`
                        : "BuildBrief doesn't use any of these today; your choice is saved in case that changes."}
                    </p>
                  </div>
                  <input
                    id={id}
                    type="checkbox"
                    role="switch"
                    aria-describedby={`${id}-desc`}
                    checked={draft[category]}
                    onChange={(e) => setDraft((d) => ({ ...d, [category]: e.target.checked }))}
                    className="mt-1 h-5 w-5 shrink-0 cursor-pointer accent-[var(--accent)]"
                  />
                </div>
              </div>
            );
          })}

          <div className="flex flex-wrap justify-end gap-2 pt-1">
            <Button variant="secondary" onClick={() => save({ analytics: false, marketing: false })}>
              Reject optional
            </Button>
            <Button variant="secondary" onClick={() => save({ analytics: true, marketing: true })}>
              Accept all
            </Button>
            <Button onClick={() => save(draft)}>Save choices</Button>
          </div>
        </div>
      </Modal>
    </>
  );
}

/**
 * Renders its children only after the visitor has agreed to that category.
 * Wrap any future analytics or marketing script in this.
 */
export function WhenConsented({ category, children }: { category: ConsentCategory; children: React.ReactNode }) {
  const consent = useConsent();
  if (!consent || !consent[category]) return null;
  return <>{children}</>;
}

/** A footer link that opens the preferences dialog. */
export function CookiePreferencesButton({ className }: { className?: string }) {
  return (
    <button type="button" onClick={openCookiePreferences} className={className}>
      Cookie preferences
    </button>
  );
}
