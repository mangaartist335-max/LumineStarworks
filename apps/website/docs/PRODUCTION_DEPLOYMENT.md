# Production deployment

The website, the web app and the Windows app deploy independently.

| Piece | Where | How it deploys |
| --- | --- | --- |
| Web app | Existing Vercel project `buildbrief` (root of the repo) | Pushes to `main` |
| Website | **New** Vercel project, Root Directory `apps/website` | Pushes to `main` once created. Preview deployments come with every PR. |
| Windows app | GitHub Actions artifacts → Vercel Blob | Manual release ([RELEASE_PUBLICATION.md](RELEASE_PUBLICATION.md)) |

## Website project set-up (owner, about 5 minutes)

1. Go to vercel.com/new → import this repository → set Root Directory to `apps/website` → Deploy.
2. **Settings → Git → Ignored Build Step:** `git diff HEAD^ HEAD --quiet -- .` (rebuild only when the website changes).
3. **Settings → Deployment Protection:** Vercel Authentication for previews (internal previews stay private).
4. **Environment variables (Production):**
   - `NEXT_PUBLIC_SITE_URL`: the final domain.
   - `NEXT_PUBLIC_APP_URL`: only if the web app moves (default `https://buildbrief-beta.vercel.app`).
   - `WINDOWS_RELEASE_MANIFEST`: when a release is approved.
   - `NEXT_PUBLIC_ANALYTICS=vercel`: when analytics is approved.
5. **Settings → Domains:** add the domain you own.

## Domains (proposal, nothing purchased)

| Domain | Purpose |
| --- | --- |
| `buildbrief.com` (or the domain you own) | Website |
| `app.<domain>` | Web app (add the domain to the `buildbrief` project, then update `NEXT_PUBLIC_APP_URL`, Supabase redirect URLs and the Stripe return URLs) |
| `downloads.<domain>` | Optional custom domain for the installer host |

Buying a domain is an owner decision and an owner purchase. The update feed address is built into each Windows release (`BUILDBRIEF_UPDATE_ENDPOINT`), so choose the website domain **before** the first public Windows release.

## Caching and security

- Every page is static. The update feed is static with a 5-minute cache.
- Security headers and a strict CSP are set in `next.config.ts`, and the e2e suite checks every page for CSP violations.
- No secrets are needed by the website. Its environment variables are all public configuration.
