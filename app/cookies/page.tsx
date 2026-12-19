import type { Metadata } from "next";
import Link from "next/link";
import { LegalShell } from "@/components/marketing/LegalShell";
import { CookiePreferencesButton } from "@/components/legal/CookieConsent";
import { SITE } from "@/lib/site";

export const metadata: Metadata = {
  title: "Cookie Policy — BuildBrief",
  description: "The cookies and browser storage BuildBrief uses, and why.",
};

const WEBSITE: { name: string; kind: string; purpose: string; duration: string }[] = [
  {
    name: "sb-…-auth-token (may be split into …-auth-token.0, .1)",
    kind: "Cookie (BuildBrief)",
    purpose: "Keeps you signed in.",
    duration: "Up to 400 days; removed when you sign out",
  },
  {
    name: "sb-…-auth-token-code-verifier",
    kind: "Cookie (BuildBrief)",
    purpose: "Secures the email links for confirming your account and resetting your password.",
    duration: "Only during that sign-in step",
  },
  {
    name: "buildbrief:sfx",
    kind: "Local storage",
    purpose: "Remembers whether you turned sound effects on or off.",
    duration: "Until you clear it",
  },
  {
    name: "buildbrief:consent",
    kind: "Local storage",
    purpose: "Remembers your cookie preferences.",
    duration: "Until you clear it",
  },
  {
    name: "buildbrief:new-project-draft",
    kind: "Local storage",
    purpose: "Saves an idea you haven't submitted yet, so you don't lose it.",
    duration: "Until you submit it or clear it",
  },
  {
    name: "buildbrief-static-…",
    kind: "Service worker cache",
    purpose: "Stores the website's own program files and the offline screen so it loads quickly and works as an installed app.",
    duration: "Until the next update",
  },
];

export default function CookiesPage() {
  return (
    <LegalShell title="Cookie Policy" subtitle={`Last updated ${SITE.policyUpdated}`}>
      <p>
        This policy explains the cookies and similar browser storage BuildBrief uses. The short
        version: <strong>we only use what&apos;s essential</strong> to keep you signed in, remember
        choices you make and run the app. We don&apos;t use analytics, advertising or social media
        tracking, and we don&apos;t let other companies track you on BuildBrief.
      </p>

      <h2>Essential (always on)</h2>
      <p>
        These are needed for BuildBrief to work or to remember something you asked for, so they
        don&apos;t require consent. You can still delete them in your browser settings, but you&apos;ll
        be signed out and your settings will reset.
      </p>
      <div className="overflow-x-auto">
        <table>
          <thead>
            <tr>
              <th scope="col">Name</th>
              <th scope="col">Type</th>
              <th scope="col">What it&apos;s for</th>
              <th scope="col">How long</th>
            </tr>
          </thead>
          <tbody>
            {WEBSITE.map((row) => (
              <tr key={row.name}>
                <td className="font-mono text-xs text-foreground">{row.name}</td>
                <td>{row.kind}</td>
                <td>{row.purpose}</td>
                <td>{row.duration}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <h2>Optional (off unless you agree)</h2>
      <p>
        BuildBrief doesn&apos;t use any optional cookies or trackers today: no analytics, no
        advertising, no marketing pixels. If we ever add one, it will stay off until you agree, and
        you&apos;ll be asked before it loads.
      </p>
      <p>
        You can review or change your choices at any time: <CookiePreferencesButton className="text-accent underline" />.
      </p>

      <h2>Payments</h2>
      <p>
        When you subscribe, you pay on Stripe&apos;s own checkout page (checkout.stripe.com), where
        Stripe uses its own cookies for security and fraud prevention under Stripe&apos;s privacy and
        cookie policies.
      </p>

      <h2>Apps that BuildBrief builds</h2>
      <p>
        Apps you build and play inside BuildBrief run in a sealed-off viewer. Anything they try to
        save is kept in memory only and disappears when you close or restart them.
      </p>

      <h2>In the mobile app</h2>
      <p>
        The BuildBrief app doesn&apos;t use cookies. It keeps your sign-in session in your phone&apos;s
        secure storage, and saves copies of your projects and your settings (theme, text size,
        sound, vibration) on the device so it works offline. Signing out or deleting the app removes
        them.
      </p>

      <h2>Questions</h2>
      <p>
        Email <a href={`mailto:${SITE.supportEmail}`}>{SITE.supportEmail}</a>. See also our{" "}
        <Link href="/privacy">Privacy Policy</Link>.
      </p>
    </LegalShell>
  );
}
