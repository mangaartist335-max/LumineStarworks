import type { Metadata } from "next";
import Link from "next/link";
import { LegalShell } from "@/components/marketing/LegalShell";
import { PLANS, formatPrice } from "@/lib/plans";
import { SITE } from "@/lib/site";

export const metadata: Metadata = {
  title: "Refund & Cancellation Policy — BuildBrief",
  description: "How BuildBrief billing, renewal, cancellation and refunds work.",
};

// The refund rule below ("no refunds for partial months, except where the
// law requires it") is the owner's business decision to confirm; see
// PRODUCTION_READINESS.md. Statutory rights must always be honoured.
export default function RefundsPage() {
  const email = SITE.supportEmail;
  return (
    <LegalShell title="Refund & Cancellation Policy" subtitle={`Last updated ${SITE.policyUpdated}`}>
      <h2>What you pay</h2>
      <ul>
        <li>
          <strong>Free</strong> costs nothing and needs no card.
        </li>
        <li>
          <strong>Pro</strong> is {formatPrice(PLANS.pro)} per month and <strong>Pro+</strong> is{" "}
          {formatPrice(PLANS.pro_plus)} per month, in US dollars.
        </li>
        <li>
          Any taxes are shown on Stripe&apos;s checkout page before you confirm. There are no
          set-up fees or cancellation fees. Stripe may offer to charge you in your local currency
          at the amount it shows you, and your bank may charge its own foreign-exchange fee.
        </li>
      </ul>

      <h2>Billing and renewal</h2>
      <ul>
        <li>You&apos;re charged when you subscribe, then again on the same date each month.</li>
        <li>Your plan renews automatically until you cancel.</li>
        <li>
          Your renewal date is shown in Settings → Plan &amp; billing, and your invoices are in
          Manage billing.
        </li>
        <li>
          Switching from Pro to Pro+ applies straight away, and you pay only the difference for the
          rest of the month. Switching down applies straight away too, with any unused amount
          credited to your next invoices.
        </li>
      </ul>

      <h2>How to cancel</h2>
      <ol className="ml-5 list-decimal space-y-2">
        <li>Open BuildBrief on the website and go to Settings → Plan &amp; billing.</li>
        <li>Choose <strong>Manage billing</strong>, then <strong>Cancel subscription</strong>.</li>
      </ol>
      <p>
        That&apos;s it: no emails or calls needed. Your plan stays active until the end of the period
        you&apos;ve paid for, then your account moves to Free and you&apos;re not charged again. Your
        projects stay yours. Deleting your account also cancels your plan.
      </p>

      <h2>Refunds</h2>
      <ul>
        <li>
          Cancelling stops future payments. We don&apos;t refund the unused part of a month that has
          already started, except where the law requires it.
        </li>
        <li>
          <strong>Your legal rights always apply.</strong> For example, if you&apos;re a consumer in
          the European Union or the United Kingdom, you can usually withdraw from a new subscription
          within 14 days and get a refund (minus a fair amount for any service you&apos;ve already
          used). Consumer laws in your province, state or country may give you other rights, and
          nothing in this policy limits them.
        </li>
        <li>
          If you think you were charged by mistake (for example twice, or after you cancelled), tell
          us as soon as possible so we can look into it.
        </li>
      </ul>

      <h2>Asking for a refund</h2>
      <p>
        Email <a href={`mailto:${email}`}>{email}</a> from the email address you use for BuildBrief,
        tell us the date of the charge and why you&apos;re asking. Approved refunds go back to the
        original payment method through Stripe; your bank decides how long it takes to show up.
      </p>

      <p>
        See also our <Link href="/terms">Terms of Service</Link>.
      </p>
    </LegalShell>
  );
}
