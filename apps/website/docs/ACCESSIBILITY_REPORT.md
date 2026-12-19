# Accessibility report (Phase 3)

**Target:** WCAG 2.2 AA. **Date:** 12 December 2026.

## Automated checks (run, passing)

| Check | Scope | Result |
| --- | --- | --- |
| axe-core 4.13 (tags wcag2a, wcag2aa, wcag21a, wcag21aa, wcag22aa) | All 15 indexed pages (home, features, playground, showcase, download, pricing, docs, changelog, support and the six landing pages), at desktop 1280 px and phone 390 px | ✅ 0 violations |
| axe on interactive states | Showcase preview dialog, download center tabs, thank-you page (with and without a release) | ✅ 0 violations |
| Keyboard | Product and Resources menus (arrow keys, Escape, focus return), mobile menu focus trap, download tabs (arrow keys, Home, End), playground stages, showcase dialog (focus returns to its card) | ✅ |
| Reduced motion | Content still and visible, preview doesn't cycle, floating hero cards don't move | ✅ |
| No JavaScript | Every page's content is readable | ✅ |
| Overflow | No horizontal scroll at 320, 390, 768, 1280 and 3840 px | ✅ |
| One `<h1>` per page and a logical heading order | All pages | ✅ |

## Built-in accessibility details

- **Navigation:**
  - a skip link;
  - visible focus rings (lavender outline);
  - `aria-current`-style active pill;
  - dropdowns that use `aria-expanded` and `aria-controls`;
  - the mobile menu is a modal dialog.
- **Search fields:** the showcase and docs searches have labels and live result counts (`role="status"`). The support search is a plain labelled form.
- **Images:** every example and installer screenshot has descriptive alt text. Decorative art is `aria-hidden`.
- **Contrast:** button fills use the `-strong` brand shades so white text passes AA.
- **Sample apps** run in sandboxed frames with titles. The new shop sample labels its cart buttons ("One more Speckled mug", and so on).

## Not yet verified (needs people and devices)

- Screen-reader passes with NVDA or Narrator on Windows and VoiceOver on iPhone and Mac.
- Windows high-contrast mode on the website. The desktop app and installer support it; see the desktop docs.
- 200% zoom and text-spacing overrides on real browsers.
