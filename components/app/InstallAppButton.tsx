"use client";

import { useState } from "react";
import { Smartphone } from "lucide-react";
import { InstallSteps } from "@/components/app/InstallSteps";
import { Modal } from "@/components/ui/Modal";
import { playSfx } from "@/lib/sfx";
import { useInstallPrompt } from "@/lib/use-install-prompt";

/** "Install app": the browser's install prompt where supported, otherwise simple steps. */
export function InstallAppButton() {
  const { installed, canPrompt, install } = useInstallPrompt();
  const [helpOpen, setHelpOpen] = useState(false);

  if (installed) return null;

  async function handleClick() {
    playSfx("tap");
    if (canPrompt) {
      if (await install()) playSfx("success");
      return;
    }
    setHelpOpen(true);
  }

  return (
    <>
      <button
        type="button"
        onClick={handleClick}
        className="flex w-full items-center gap-2.5 rounded-lg px-3 py-2 text-sm text-muted transition-colors hover:bg-surface hover:text-foreground"
      >
        <Smartphone className="h-4 w-4" />
        Install app
      </button>
      <Modal open={helpOpen} onClose={() => setHelpOpen(false)} title="Install BuildBrief">
        <p className="text-sm text-muted">
          Add BuildBrief to your home screen and it opens full-screen with its own icon, just
          like an app.
        </p>
        <div className="mt-5">
          <InstallSteps />
        </div>
      </Modal>
    </>
  );
}
