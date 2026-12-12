# Customer onboarding

## The journey as built

1. **Discover:** a landing page (`/create-…`, `/for-…`) or the homepage. Campaign UTM tags are remembered for the visit if analytics is on.
2. **Try:** the playground (Describe → Plan → Play with eight predefined examples) or the showcase (search, filters, sandboxed previews).
3. **Choose:**
   - **Open Web App** goes to the live app.
   - **Download BuildBrief** goes to `/download`, which recommends a platform.
4. **Download:** `/download/thank-you` starts the transfer and shows Open → Install → Create with the real wizard screens, requirements, checksum, retry and help.
5. **Install:** the seven-screen setup wizard, then Launch BuildBrief.
6. **First run (desktop):**
   - The start-up screen checks the connection, then shows BuildBrief's sign-in or sign-up, or the dashboard for returning users.
   - "Open where you left off" sends returning customers straight back to their workspace.
7. **Create:** the app's existing New Project flow, sample blueprint and plan limits.
8. **Upgrade:** the app's pricing and checkout. Billing opens in the browser, and the desktop app refreshes your plan when you come back.

## What's deliberately unchanged

The web app's own onboarding is unchanged: sign-up with consent and age check, the dashboard's "New Project", and the public sample blueprint. Phase 3 didn't change the authentication or billing code.

## Phase 4 candidates (need owner decisions)

- A short, skippable "first project" walkthrough in the web app's dashboard.
- Example idea suggestions on the New Project page. The playground examples could be reused as one-click starting points.
- A welcome email. This needs an email provider and owner-approved copy.
