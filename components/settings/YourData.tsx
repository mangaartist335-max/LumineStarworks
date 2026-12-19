import { Download } from "lucide-react";
import { SITE } from "@/lib/site";

/** Settings → Your data: download a copy, and how to ask for anything else. */
export function YourData() {
  return (
    <div id="your-data" className="mt-6 scroll-mt-6 rounded-xl border border-border bg-surface p-6">
      <h2 className="text-sm font-semibold text-foreground">Your data</h2>
      <p className="mt-1.5 text-sm text-muted">
        Download a copy of everything BuildBrief stores about you: your account details, projects
        (with their blueprints and built apps) and usage history, as a JSON file.
      </p>
      <a
        href="/api/account/export"
        download
        className="mt-4 inline-flex h-10 items-center gap-2 rounded-lg border border-border bg-surface px-4 text-sm font-medium text-foreground transition-colors hover:border-border-strong hover:bg-surface-hover"
      >
        <Download className="h-4 w-4" aria-hidden="true" />
        Download my data
      </a>
      <p className="mt-4 text-sm text-muted">
        Want something corrected, or have a question about your information? Email{" "}
        <a href={`mailto:${SITE.supportEmail}?subject=Privacy%20request`} className="text-accent underline">
          {SITE.supportEmail}
        </a>
        . See our <a href="/privacy" className="text-accent underline">Privacy Policy</a> for your rights.
      </p>
    </div>
  );
}
