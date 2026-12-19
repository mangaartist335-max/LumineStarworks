# Performance report (Phase 3)

Measured on 12 December 2026 with **Lighthouse 13.6** against a local production build (`next start`). Lighthouse simulates a mid-range phone on slow 4G for mobile scores. These are lab numbers from a shared cloud machine, not real-visitor data. The homepage was measured four times on mobile and scored 94, 92, 99 and 100, so expect a few points of variation.

| Page | Mobile performance | Mobile LCP | Desktop performance | CLS | Accessibility · Best practices · SEO |
| --- | --- | --- | --- | --- | --- |
| `/` | 99 (median of 4; range 92–100) | 0.9 s (one run 3.3 s) | 100 | 0 | 100 · 100 · 100 |
| `/playground` | 100 | 0.8 s | 100 | 0 | 100 · 100 · 100 |
| `/download` | 98 | 0.8 s | 100 | 0 | 100 · 100 · 100 |
| `/create-apps` (landing template) | 100 | 1.1 s | 100 | 0 | 100 · 100 · 100 |
| `/showcase` | 92 | 3.3 s | 100 | 0 | 100 · 100 · 100 |
| `/download/thank-you` | 99 | 0.8 s | 100 | 0 | 100 · 100 · 66* |

\* The thank-you page is deliberately `noindex`, and Lighthouse's SEO score counts that against it.

**Against Google's Core Web Vitals targets** (LCP ≤ 2.5 s, INP ≤ 200 ms, CLS ≤ 0.1):
- CLS is 0 everywhere.
- Lab LCP meets the target everywhere except the mobile showcase (3.3 s, eight thumbnails on simulated slow 4G).
- INP can only be measured with real visitors. Lighthouse's Total Blocking Time (60–280 ms on mobile) is the lab stand-in.

## What keeps it fast

- All pages are static, with Geist self-hosted through `next/font`.
- Images are AVIF/WebP with `sizes`, lazy below the fold, and eager only for the first row or slide.
- Sample apps load only when they're opened, in an iframe.
- Analytics adds nothing when it's off. The Vercel script is only included when `NEXT_PUBLIC_ANALYTICS=vercel`, and events load their sender on demand.

## Next steps

- **Showcase on mobile:** smaller first-row thumbnails, or show one row before the rest.
- **Real visitors:** turn on Vercel Speed Insights after launch (owner decision) for real LCP, INP and CLS.
