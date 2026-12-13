# Website design system

## Tokens (`app/globals.css`, `@theme inline`)

| Token | Value | Use |
| --- | --- | --- |
| midnight | `#0B0B10` | Page background |
| navy | `#101321` | Raised surfaces |
| electric / electric-strong | `#5579EF` / `#4462DB` | Accent, button gradient (the strong shades pass AA with white text) |
| violet / violet-strong | `#8D5CF3` / `#7444E3` | Gradient partner |
| lavender | `#A99AF8` | Eyebrows, links, highlights |
| silver | `#A0A0B8` | Secondary text |
| success | `#35C995` | Positive states |

- **Type:** Geist via `next/font` for headlines and body text, and Geist Mono for small metadata.
- **Headline scale:** heroes are `text-[2.6rem]` on phones, up to `5.4rem`, with tight tracking (`-0.045em`).
- **Effects:** use sparingly. `.glass`, `.glow-border`, `.text-brand-gradient`, `.bg-dots`.

## Building blocks

| Component | Use |
| --- | --- |
| `ButtonLink` / `TrackedButtonLink` | Every call to action. Use the tracked one where the click matters for analytics. |
| `SectionHeading`, `Eyebrow`, `Container` | Section rhythm |
| `Reveal`, `Stagger` | Scroll entrances that never hide server-rendered content |
| `AnimatedBackground` | Light waves, glow and an optional cursor spotlight |
| `ProductPreview` | Real app screenshots cycling Describe → Plan → Play |
| `AppPlayer` | Plays a sample app in a sandboxed iframe at phone or desktop size |
| `LandingTemplate` | The audience landing pages |
| `DropdownMenu` (in `Navbar`) | Product and Resources menus |

## Motion

- **Easing:** short and soft. CSS entrances run 600 ms, scroll reveals 500–600 ms with stagger steps of 80 ms, and menus take 160 ms.
- **Ambient motion** (waves, glow, floating cards) is slow, 7–14 s loops. It's applied with `motion-safe:` or switched off under `prefers-reduced-motion`.
- **No scroll hijacking and no loading screens.** Content is readable without JavaScript (this is tested).

## Rules

- Advertise verified features only, and label every example as "Illustrative example" or "Prebuilt example".
- No testimonials, ratings or usage numbers unless they're real and documented.
- New samples must be self-contained HTML with no outside requests (this is tested).
