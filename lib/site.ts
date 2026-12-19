// Public site and business details, used by the legal pages, footer and
// support page (and linked from the mobile app and App Store listing).
//
// Only put verified facts here. Anything left empty is shown as "not yet
// provided" or simply left out; see PRODUCTION_READINESS.md for what the
// owner still needs to supply.
export const SITE = {
  name: "BuildBrief",
  url: "https://buildbrief-beta.vercel.app",
  /** The business that makes and operates BuildBrief. */
  company: "Lumine StarWorks",
  // Public contact address, shown on the Support, Privacy and Terms pages.
  supportEmail: "mangaartist335@gmail.com",
  /**
   * Business mailing address, if the owner chooses to publish one. The owner
   * chose "email only for now" (December 6, 2026); add a PO box or mailbox
   * address here when there is one.
   */
  businessAddress: "",
  /** Province whose laws govern the Terms (owner's decision, December 6, 2026). */
  governingLaw: "Ontario",
  policyUpdated: "December 6, 2026",
  /**
   * Minimum age to create an account, confirmed by the owner (December 6,
   * 2026). 16 avoids parental-consent rules for younger users (for example
   * COPPA under 13 in the US and Quebec's under-14 rule). Shown at sign-up
   * and in the Terms and Privacy Policy.
   */
  minimumAge: 16,
  /** Bump when the Terms or Privacy Policy change in a meaningful way. */
  termsVersion: "2026-12-06",
};
