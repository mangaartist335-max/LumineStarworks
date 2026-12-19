import type { Metadata } from "next";
import Link from "next/link";
import { InstallPanel } from "@/components/app/InstallPanel";
import { LegalShell } from "@/components/marketing/LegalShell";

export const metadata: Metadata = {
  title: "Install BuildBrief",
  description: "Install BuildBrief on your computer or phone in one click. Free, with no installer to download.",
  alternates: { canonical: "/install" },
};

export default function InstallPage() {
  return (
    <LegalShell title="Install BuildBrief" subtitle="One click, and BuildBrief gets its own icon and window on your computer or phone.">
      <InstallPanel />
      <h2>What you get</h2>
      <ul>
        <li>BuildBrief in its own window, with an icon on your desktop, Start menu, dock or home screen.</li>
        <li>The same account and projects as the website, always up to date. There&apos;s nothing to update by hand.</li>
        <li>No installer file, so no security warnings to click through.</li>
      </ul>
      <p>
        Prefer not to install? <Link href="/auth/sign-up">Use BuildBrief in your browser</Link> instead.
      </p>
    </LegalShell>
  );
}
