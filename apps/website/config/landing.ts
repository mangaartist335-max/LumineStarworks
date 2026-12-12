// Audience landing pages (for campaigns and search). Each one only describes
// what BuildBrief really does today: plain-English ideas → a structured
// blueprint (overview, MVP features, screens, user flow, tech stack, database
// plan, project structure, 48-hour build plan, definition of done, a Claude
// Code prompt, CLAUDE.md and AGENTS.md) → a playable single-file prototype you
// can preview on phone or desktop sizes, auto-fix, and download.

export interface LandingPage {
  slug: string;
  metaTitle: string;
  metaDescription: string;
  eyebrow: string;
  headline: string;
  lead: string;
  /** Example from config/examples.ts played live on the page. */
  featuredExample: string;
  /** Further examples shown as cards. */
  moreExamples: string[];
  useCases: { title: string; body: string }[];
  benefits: { title: string; body: string }[];
  faq: { q: string; a: string }[];
}

export const LANDING_PAGES: LandingPage[] = [
  {
    slug: "create-apps",
    metaTitle: "Create apps from a description",
    metaDescription: "Describe an app in plain English. BuildBrief plans it with you and builds a working prototype you can play and download.",
    eyebrow: "Create apps",
    headline: "Your app idea, ready to click through.",
    lead: "Describe the app you have in mind. BuildBrief writes a clear blueprint with features, screens and a build plan, then builds a working prototype you can click through and download.",
    featuredExample: "fittrack",
    moreExamples: ["taskboard", "shopkeeper"],
    useCases: [
      { title: "Personal tools", body: "Habit trackers, budget helpers, recipe boxes: the small apps you wish existed, shaped around how you work." },
      { title: "Side-project starters", body: "Turn a weekend idea into a scoped plan with an MVP, later features and a 48-hour build plan." },
      { title: "Something to show people", body: "Share a playable prototype with friends or a co-founder instead of describing it in a message." },
    ],
    benefits: [
      { title: "Blueprint first", body: "Every app starts as a structured plan you can read, edit and download as Markdown." },
      { title: "Play it straight away", body: "Select Build App to get a working single-file prototype, previewed at phone or desktop size." },
      { title: "Fix it in a click", body: "If the prototype shows an error, BuildBrief can try to fix it for you." },
    ],
    faq: [
      { q: "Do I need to know how to code?", a: "No. You describe the app in your own words. The blueprint also includes developer-ready files if you later want to take it further with a developer or an AI coding tool." },
      { q: "Is the app ready to publish?", a: "It's a working prototype: great for trying an idea and showing people. A public launch still needs testing, security and polish, and your blueprint includes a plan for that." },
      { q: "Can I keep the app?", a: "Yes. Download it as a single HTML file and open it in any browser." },
    ],
  },
  {
    slug: "create-websites",
    metaTitle: "Create websites from a description",
    metaDescription: "Describe a portfolio, shop or landing page. BuildBrief turns it into a plan and a working, responsive website prototype.",
    eyebrow: "Create websites",
    headline: "Describe the website. Get one you can click through.",
    lead: "Portfolios, small shops, event pages and landing pages: tell BuildBrief who it's for and what it should do, and get a structured plan plus a responsive prototype to try on phone and desktop.",
    featuredExample: "storefront",
    moreExamples: ["portfolio"],
    useCases: [
      { title: "Portfolios", body: "Show your work with a filterable gallery, project pages and an enquiry section." },
      { title: "Small shops", body: "Try a product grid, cart and checkout flow before choosing a platform or a developer." },
      { title: "Landing pages", body: "Shape the sections, message and calls to action for a launch or an event." },
    ],
    benefits: [
      { title: "Pages planned for you", body: "The blueprint lists each page or screen, what it's for and the components it needs." },
      { title: "Phone and desktop previews", body: "Switch the preview between phone and desktop sizes to see how it responds." },
      { title: "Yours to download", body: "Download the prototype as one HTML file, plus the plan as Markdown." },
    ],
    faq: [
      { q: "Can BuildBrief host my website?", a: "No. BuildBrief plans and prototypes it. Download the file to host it yourself, or hand the blueprint to a developer." },
      { q: "Can it take real payments?", a: "Prototypes don't connect to payment providers. The blueprint can plan that step, for example with Stripe, for whoever builds the real site." },
      { q: "Does it work for any kind of site?", a: "It works best for focused sites you can describe in a few sentences: portfolios, shops, event and landing pages." },
    ],
  },
  {
    slug: "create-games",
    metaTitle: "Create browser games from a description",
    metaDescription: "Describe a game and play it in your browser. BuildBrief plans the rules and controls and builds a playable prototype.",
    eyebrow: "Create games",
    headline: "Describe a game. Then play it.",
    lead: "Arcade dodgers, bubble poppers, puzzle ideas: describe the rules and how it should feel, and BuildBrief plans the game and builds a playable browser prototype with keyboard and touch controls.",
    featuredExample: "comet-dash",
    moreExamples: ["bubble-pop", "pixel-paint"],
    useCases: [
      { title: "Quick game ideas", body: "Find out if an idea is fun in minutes instead of weeks." },
      { title: "Games for kids and classes", body: "Make a simple, friendly game around a topic, then play it together." },
      { title: "Game jam starting points", body: "Get the rules, screens and a two-day plan written down before the clock starts." },
    ],
    benefits: [
      { title: "Playable in the browser", body: "Built games run right in BuildBrief, with phone and desktop previews." },
      { title: "Rules and controls planned", body: "The blueprint spells out features, screens and the user flow for the game." },
      { title: "Tweak and rebuild", body: "Change the description or blueprint and build again until it plays the way you want." },
    ],
    faq: [
      { q: "What kind of games can it make?", a: "Small 2D browser games work best: arcade, puzzle, clicker and simple drawing or music toys." },
      { q: "Does it work on phones?", a: "Prototypes can include touch controls, and you can preview them at phone size." },
      { q: "Can I share my game?", a: "Yes. Download it as a single HTML file and send it to friends to open in their browser." },
    ],
  },
  {
    slug: "for-developers",
    metaTitle: "Blueprints for AI coding tools",
    metaDescription: "BuildBrief turns an idea into a developer-ready blueprint with a tech stack, database plan, project structure, a Claude Code prompt, CLAUDE.md and AGENTS.md.",
    eyebrow: "For developers",
    headline: "Start every build with a real spec.",
    lead: "Skip the blank page. BuildBrief turns a rough idea into a blueprint with an MVP scope, tech stack, database plan, folder structure and definition of done, plus a ready-to-paste Claude Code prompt and CLAUDE.md and AGENTS.md files.",
    featuredExample: "taskboard",
    moreExamples: ["shopkeeper", "fittrack"],
    useCases: [
      { title: "Scoping client work", body: "Turn a client's description into a structured plan you can discuss and price." },
      { title: "AI-assisted builds", body: "Hand your coding agent a prompt and project files that keep it on track." },
      { title: "Hackathons", body: "Agree on scope, screens and a 48-hour plan in minutes." },
    ],
    benefits: [
      { title: "Developer sections", body: "Tech stack, database plan, project structure, UI components and a 48-hour build plan." },
      { title: "Agent-ready files", body: "Download CLAUDE.md and AGENTS.md, and copy the Claude Code prompt." },
      { title: "Your stack", body: "Name a preferred technology when you describe the idea, and the blueprint follows it." },
    ],
    faq: [
      { q: "Does BuildBrief write production code?", a: "It writes the plan and a single-file prototype. The production build is yours, and the blueprint and agent files are designed to help." },
      { q: "Which AI powers it?", a: "Blueprints and prototypes are generated by Anthropic's Claude. AI can make mistakes, so review anything important." },
      { q: "Can I export the blueprint?", a: "Yes, as Markdown, along with CLAUDE.md and AGENTS.md." },
    ],
  },
  {
    slug: "for-creators",
    metaTitle: "Turn creative ideas into apps without code",
    metaDescription: "Artists, writers and makers: describe an idea and BuildBrief plans it and builds a playable prototype you can share.",
    eyebrow: "For creators",
    headline: "Make the thing you keep imagining.",
    lead: "You don't need to code to try a creative idea. Describe a drawing toy, a music pad, a portfolio or a game, and BuildBrief turns it into a plan and a prototype you can play with and share.",
    featuredExample: "pixel-paint",
    moreExamples: ["beat-pad", "portfolio"],
    useCases: [
      { title: "Interactive art", body: "Drawing tools, generative toys and little experiments you can share as one file." },
      { title: "Music and sound toys", body: "Step sequencers and sound pads you can play in the browser." },
      { title: "A home for your work", body: "A portfolio shaped around how you want people to see your projects." },
    ],
    benefits: [
      { title: "Plain English in", body: "Describe it the way you'd explain it to a friend." },
      { title: "Something real out", body: "A working prototype to play with, not just a mock-up." },
      { title: "Share it your way", body: "Download the file and send it, or open it on any device." },
    ],
    faq: [
      { q: "Is it free to try?", a: "Yes. The Free plan includes daily blueprints and app builds, with no card needed." },
      { q: "Who owns what I make?", a: "The apps BuildBrief builds for you are yours to use, share and download." },
      { q: "What happens to my ideas?", a: "They stay private to your account and are sent to the AI provider only to generate your results." },
    ],
  },
  {
    slug: "for-businesses",
    metaTitle: "Prototype business tools and dashboards",
    metaDescription: "Describe the tool your team needs. BuildBrief plans it and builds a working prototype to test with your team.",
    eyebrow: "For businesses",
    headline: "Try the tool before you commission it.",
    lead: "Sales counters, dashboards, booking pages and internal tools: describe what your team needs and get a structured plan and a working prototype to test, before spending on a full build.",
    featuredExample: "shopkeeper",
    moreExamples: ["storefront", "taskboard"],
    useCases: [
      { title: "Internal tools", body: "Stock counters, task boards and simple trackers your team can try for real." },
      { title: "Customer-facing ideas", body: "Prototype a shop, booking flow or landing page and show it to customers early." },
      { title: "Briefing a developer or agency", body: "Hand over a blueprint with scope, screens and a definition of done." },
    ],
    benefits: [
      { title: "Clear scope", body: "MVP features, later features and a definition of done, all in one blueprint." },
      { title: "Something to test", body: "A clickable prototype makes feedback concrete." },
      { title: "Plans for teams", body: "Pro and Pro+ raise the daily limits for heavier use, and you can cancel any time." },
    ],
    faq: [
      { q: "Is my data safe?", a: "Projects are private to your account. Ideas are sent to the AI provider only to generate your results, and you can download or delete your data at any time." },
      { q: "Can several people share one account?", a: "Accounts are for one person each. Each teammate can create their own." },
      { q: "Can I get an invoice?", a: "Paid plans are billed through Stripe, and invoices are available in billing management." },
    ],
  },
];

export function landingPage(slug: string): LandingPage {
  const page = LANDING_PAGES.find((p) => p.slug === slug);
  if (!page) throw new Error(`Unknown landing page ${slug}`);
  return page;
}
