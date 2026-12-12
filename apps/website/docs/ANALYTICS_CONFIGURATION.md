# Analytics

**Status: built, off by default.** Nothing is sent until the owner turns it on.

## Turning it on

1. In Vercel, open the website project → Analytics → Enable Web Analytics. It's cookieless, with no cross-site tracking.
2. Add the environment variable `NEXT_PUBLIC_ANALYTICS=vercel` and redeploy.
3. **Owner/legal:** mention website analytics in the privacy policy before enabling it. Vercel Web Analytics doesn't use cookies, but your policy should still describe it.

## Events (website, browser-side)

| Event | When | Properties |
| --- | --- | --- |
| `landing_viewed` | A landing page loads (once per session per page) | `page` |
| `playground_opened` | The first "Generate blueprint" in a session | `source` (path) |
| `example_selected` | An example card is picked | `example` |
| `demo_completed` | The demo reaches Play | `example` |
| `download_clicked` | A download button is clicked | `platform`, `source` |
| `installer_download_initiated` | The thank-you page asks the browser to start the transfer (once per session per version) | `platform`, `version` |
| `web_app_opened` | "Open Web App" or "Start free" is clicked | `source` |

UTM parameters (`utm_source`, `utm_medium`, `utm_campaign`, `utm_content`, `utm_term`) from the landing URL are kept for the session and attached to these events.

## Privacy rules (enforced in `lib/analytics.ts`, unit tested)

- Only the events above, and only the listed properties. Anything else is dropped.
- Values are cleaned to short identifiers (lowercase letters, digits, `.`, `_`, `-`, max 64 characters). Free text, prompts, searches, emails, passwords and project content are **never** sent.
- Page-view URLs lose every query parameter except `utm_*`, and the `#fragment`.
- "Download initiated" means the browser was asked to download. It doesn't prove the download finished or that BuildBrief was installed, and reports must not say so.

## Backend-authoritative events (not counted by the website)

Registration completed, first project created, checkout initiated and subscription activated belong to the BuildBrief app's server: Supabase sign-ups, the projects table, and Stripe webhooks with `subscriptions`. Count them there (or in Stripe), not from browser clicks. Adding server-side event export is a Phase 4 task.
