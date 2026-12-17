"use client";

import { useState } from "react";
import { Check, Download } from "lucide-react";
import { InstallSteps } from "@/components/app/InstallSteps";
import { Button, ButtonLink } from "@/components/ui/Button";
import { playSfx } from "@/lib/sfx";
import { useInstallPrompt } from "@/lib/use-install-prompt";

/** The big one-click install button on /install, with steps for browsers that need them. */
export function InstallPanel() {
  const { installed, justInstalled, canPrompt, install } = useInstallPrompt();
  const [showSteps, setShowSteps] = useState(false);

  if (installed || justInstalled) {
    return (
      <div className="rounded-2xl border border-success/30 bg-success/10 p-6 text-center">
        <Check className="mx-auto h-8 w-8 text-success" aria-hidden="true" />
        <p className="mt-3 text-lg font-semibold">BuildBrief is on your device.</p>
        <p className="!mt-1 text-sm text-muted">Open it from your home screen, Start menu or dock any time.</p>
        <ButtonLink href="/dashboard" size="lg" className="mt-5 !text-white !no-underline">
          Open BuildBrief
        </ButtonLink>
      </div>
    );
  }

  async function handleClick() {
    playSfx("tap");
    if (canPrompt) {
      if (await install()) playSfx("success");
      return;
    }
    setShowSteps(true);
  }

  return (
    <div className="rounded-2xl border border-border bg-surface p-6 text-center">
      <Button size="lg" onClick={handleClick} className="w-full sm:w-auto">
        <Download className="h-5 w-5" aria-hidden="true" />
        Install BuildBrief
      </Button>
      <p className="mt-3 text-sm text-muted">Free · No download to run · Opens in its own window</p>
      {showSteps ? (
        <div className="mt-6 text-left" aria-live="polite">
          <p className="mb-4 text-sm text-muted">Your browser needs one extra tap:</p>
          <InstallSteps />
        </div>
      ) : null}
    </div>
  );
}
