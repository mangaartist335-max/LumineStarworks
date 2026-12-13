// Prebuilt examples for the public playground and showcase. They mirror the
// sections of a real BuildBrief blueprint (overview, goal, audience, MVP
// features with priorities, screens, tech stack, two-day build plan). They
// were written for this website: the playground never sends visitors' text
// anywhere and always shows these examples.

export type ExampleCategory = "Applications" | "Games" | "Websites" | "Dashboards" | "Ecommerce" | "Productivity" | "Creative" | "Experiments";

export interface ExampleBlueprint {
  overview: string;
  goal: string;
  audience: string;
  features: { name: string; description: string; priority: "High" | "Medium" | "Low" }[];
  screens: { name: string; purpose: string; components: string[] }[];
  techStack: { label: string; value: string }[];
  buildPlan: { label: string; tasks: string[] }[];
}

export interface Example {
  id: string;
  name: string;
  /** Short label for the prompt card. */
  kind: string;
  category: ExampleCategory;
  emoji: string;
  prompt: string;
  /** Self-contained sample app, played in a sandboxed iframe. */
  sample: string;
  /** Screenshot of the sample (generated from the sample itself). */
  image: string;
  /** Whether the sample is best shown at phone size first. */
  phoneFirst?: boolean;
  blueprint: ExampleBlueprint;
}

export const EXAMPLES: Example[] = [
  {
    id: "fittrack",
    name: "FitTrack",
    kind: "Fitness dashboard",
    category: "Applications",
    emoji: "💪",
    prompt:
      "A simple fitness tracker where I log workouts, set a daily step goal and see my week at a glance with friendly charts and a workout timer.",
    sample: "/samples/fittrack.html",
    image: "/showcase/fittrack.webp",
    blueprint: {
      overview:
        "FitTrack is a personal fitness dashboard that shows today's steps against a goal, a log of workouts and a weekly chart of active minutes. A built-in timer and daily habit goals keep everything in one calm place.",
      goal: "Make it effortless to log a workout in seconds and see progress at a glance, so people keep their streak going.",
      audience: "Casual exercisers who want encouragement and simple numbers, not a complicated training app.",
      features: [
        { name: "Step goal ring", description: "A progress ring shows today's steps against a daily goal, filling up as steps are added.", priority: "High" },
        { name: "Quick workout log", description: "Pick a workout type and minutes, then add it to today's list in one tap.", priority: "High" },
        { name: "Weekly activity chart", description: "Bars for each day show active minutes, with today highlighted.", priority: "High" },
        { name: "Workout timer", description: "Start, pause and reset a timer while exercising.", priority: "Medium" },
        { name: "Daily goals checklist", description: "Tick off healthy habits like water and stretching, with a cheer when all are done.", priority: "Low" },
      ],
      screens: [
        { name: "Today dashboard", purpose: "Everything for today on one screen", components: ["Step ring", "Workout log", "Timer card", "Goals checklist"] },
        { name: "Week view", purpose: "See consistency across the week", components: ["Bar chart", "Streak badge"] },
        { name: "Log workout", purpose: "Add a workout in seconds", components: ["Type picker", "Minutes field", "Add button"] },
      ],
      techStack: [
        { label: "Frontend", value: "React + TypeScript, Tailwind CSS" },
        { label: "Backend", value: "Supabase (auth and API)" },
        { label: "Database", value: "Postgres: workouts, goals, daily_steps" },
        { label: "Hosting", value: "Vercel" },
      ],
      buildPlan: [
        { label: "Day 1 · Morning", tasks: ["Set up the project and design tokens", "Build the Today dashboard layout"] },
        { label: "Day 1 · Afternoon", tasks: ["Step ring with goal setting", "Workout log with add and list"] },
        { label: "Day 2 · Morning", tasks: ["Weekly chart from logged minutes", "Workout timer"] },
        { label: "Day 2 · Final polish", tasks: ["Goals checklist and streak", "Empty states, accessibility and mobile layout"] },
      ],
    },
  },
  {
    id: "comet-dash",
    name: "Comet Dash",
    kind: "Arcade game",
    category: "Games",
    emoji: "☄️",
    prompt:
      "An arcade game where you steer a little spaceship left and right to dodge falling comets. It speeds up the longer you last and remembers my best score.",
    sample: "/samples/comet-dash.html",
    image: "/showcase/comet-dash.webp",
    phoneFirst: true,
    blueprint: {
      overview:
        "Comet Dash is a fast, one-more-go arcade game. You pilot a small ship at the bottom of a starfield and dodge comets that fall faster over time. Survive longer to score more and beat your best.",
      goal: "Deliver a game that's playable in five seconds, works with keyboard and touch, and feels great to retry.",
      audience: "Anyone with a minute to spare, on a phone or a computer.",
      features: [
        { name: "Smooth ship controls", description: "Arrow keys or A/D on a keyboard, on-screen buttons and dragging on touch screens.", priority: "High" },
        { name: "Speed ramp", description: "Comets spawn more often and fall faster the longer you survive.", priority: "High" },
        { name: "Score and best score", description: "Score climbs with time survived; the best score is kept between rounds.", priority: "High" },
        { name: "Crash effects", description: "A burst of sparks and a friendly game-over card with Play again.", priority: "Medium" },
        { name: "Parallax starfield", description: "Stars drift past to give a sense of speed.", priority: "Low" },
      ],
      screens: [
        { name: "Title screen", purpose: "Explain the game and start", components: ["Title", "How to play", "Play button"] },
        { name: "Game", purpose: "The action", components: ["Canvas", "Score pill", "Best pill", "Touch buttons"] },
        { name: "Game over", purpose: "Encourage another go", components: ["Final score", "Best score message", "Play again"] },
      ],
      techStack: [
        { label: "Frontend", value: "HTML5 Canvas + vanilla JavaScript" },
        { label: "Backend", value: "None needed for the MVP" },
        { label: "Database", value: "Local storage for the best score" },
        { label: "Hosting", value: "Any static host" },
      ],
      buildPlan: [
        { label: "Day 1 · Morning", tasks: ["Canvas, game loop and resize handling", "Ship drawing and keyboard controls"] },
        { label: "Day 1 · Afternoon", tasks: ["Comet spawning and collisions", "Score and speed ramp"] },
        { label: "Day 2 · Morning", tasks: ["Touch controls", "Title and game-over screens"] },
        { label: "Day 2 · Final polish", tasks: ["Sparks and starfield", "Tune difficulty, pause when hidden"] },
      ],
    },
  },
  {
    id: "portfolio",
    name: "Juniper Studio",
    kind: "Portfolio website",
    category: "Websites",
    emoji: "🎨",
    prompt:
      "A portfolio website for my illustration studio with a filterable gallery, a pop-up for each project, an about section and a contact form.",
    sample: "/samples/portfolio.html",
    image: "/showcase/portfolio.webp",
    blueprint: {
      overview:
        "A bright, responsive portfolio for a small illustration studio. Visitors filter work by category, open any project for details, read about the studio and send an enquiry.",
      goal: "Show the studio's best work beautifully on any screen and make it easy for clients to get in touch.",
      audience: "Publishers, brands and art directors looking for an illustrator.",
      features: [
        { name: "Filterable gallery", description: "Category chips (Illustration, Branding, Motion) filter the grid instantly.", priority: "High" },
        { name: "Project details", description: "Each card opens a larger preview with a description.", priority: "High" },
        { name: "Contact form", description: "Name and project idea fields with a clear confirmation.", priority: "High" },
        { name: "Sticky navigation", description: "Work, About and Contact links stay at the top while scrolling.", priority: "Medium" },
        { name: "Responsive layout", description: "The grid reflows from one to four columns.", priority: "Medium" },
      ],
      screens: [
        { name: "Home", purpose: "Introduce the studio and show the work", components: ["Hero", "Filter chips", "Project grid"] },
        { name: "Project preview", purpose: "See one project up close", components: ["Large artwork", "Title", "Description"] },
        { name: "About & contact", purpose: "Build trust and start a conversation", components: ["About text", "Contact form"] },
      ],
      techStack: [
        { label: "Frontend", value: "Next.js + Tailwind CSS" },
        { label: "Backend", value: "Form submissions via a serverless function" },
        { label: "Database", value: "None (projects in a content file)" },
        { label: "Hosting", value: "Vercel" },
      ],
      buildPlan: [
        { label: "Day 1 · Morning", tasks: ["Layout, typography and navigation", "Hero section"] },
        { label: "Day 1 · Afternoon", tasks: ["Project grid from a content file", "Category filters"] },
        { label: "Day 2 · Morning", tasks: ["Project preview dialog", "About section"] },
        { label: "Day 2 · Final polish", tasks: ["Contact form and confirmation", "Responsive and accessibility pass"] },
      ],
    },
  },
  {
    id: "taskboard",
    name: "Flow Board",
    kind: "Productivity app",
    category: "Productivity",
    emoji: "✅",
    prompt:
      "A simple task board with To do, Doing and Done columns. I want to add tasks, move them along with a click or by dragging, and clear finished ones.",
    sample: "/samples/taskboard.html",
    image: "/showcase/taskboard.webp",
    blueprint: {
      overview:
        "Flow Board is a lightweight kanban board for personal tasks. Three columns show what's next, what's in progress and what's finished, with colourful tags and quick actions.",
      goal: "Help people see their day at a glance and enjoy moving tasks to Done.",
      audience: "Students, freelancers and anyone juggling a busy week.",
      features: [
        { name: "Three-column board", description: "To do, Doing and Done columns with live counts.", priority: "High" },
        { name: "Quick add", description: "Type a task and press Enter to add it to To do.", priority: "High" },
        { name: "Move tasks", description: "Arrow buttons move tasks between columns; drag and drop works too.", priority: "High" },
        { name: "Tags", description: "Home, Work, Health and Fun tags colour-code tasks.", priority: "Medium" },
        { name: "Clear finished", description: "Remove all done tasks in one click.", priority: "Low" },
      ],
      screens: [
        { name: "Board", purpose: "The whole workflow at once", components: ["Header summary", "Add form", "Three columns", "Task cards"] },
        { name: "Task card", purpose: "One task and its actions", components: ["Tag", "Title", "Move buttons", "Delete"] },
      ],
      techStack: [
        { label: "Frontend", value: "React + TypeScript" },
        { label: "Backend", value: "Supabase" },
        { label: "Database", value: "Postgres: boards, tasks" },
        { label: "Hosting", value: "Vercel" },
      ],
      buildPlan: [
        { label: "Day 1 · Morning", tasks: ["Board layout with three columns", "Task card component"] },
        { label: "Day 1 · Afternoon", tasks: ["Add, move and delete tasks", "Counts and summary"] },
        { label: "Day 2 · Morning", tasks: ["Drag and drop", "Tags"] },
        { label: "Day 2 · Final polish", tasks: ["Clear finished, empty states", "Keyboard access and mobile layout"] },
      ],
    },
  },
  {
    id: "shopkeeper",
    name: "Shopkeeper",
    kind: "Business dashboard",
    category: "Dashboards",
    emoji: "🧺",
    prompt:
      "A counter app for my small corner shop: a list of products with prices and stock, a Sell button that updates today's sales, low-stock warnings and a way to add products.",
    sample: "/samples/shopkeeper.html",
    image: "/showcase/shopkeeper.webp",
    blueprint: {
      overview:
        "Shopkeeper is a simple sales counter for a small shop. Staff tap Sell to record a sale, stock updates instantly, and the day's takings and low-stock items are always visible.",
      goal: "Replace a paper tally with something just as quick that also warns before items run out.",
      audience: "Owners and staff of small independent shops and market stalls.",
      features: [
        { name: "Product table", description: "Every product with its price and current stock.", priority: "High" },
        { name: "One-tap selling", description: "Sell records a sale, lowers stock and adds to today's total.", priority: "High" },
        { name: "Low-stock warnings", description: "Badges flag items running low or sold out.", priority: "High" },
        { name: "Restock and add products", description: "Restock in fives and add new products with a short form.", priority: "Medium" },
        { name: "Activity feed", description: "A running list of today's sales and restocks.", priority: "Low" },
      ],
      screens: [
        { name: "Counter", purpose: "Run the shop day to day", components: ["Daily stats", "Product table", "Add product form", "Activity feed"] },
      ],
      techStack: [
        { label: "Frontend", value: "React + Tailwind CSS" },
        { label: "Backend", value: "Supabase" },
        { label: "Database", value: "Postgres: products, sales" },
        { label: "Hosting", value: "Vercel" },
      ],
      buildPlan: [
        { label: "Day 1 · Morning", tasks: ["Product table and money formatting", "Daily stats cards"] },
        { label: "Day 1 · Afternoon", tasks: ["Sell and restock actions", "Low-stock badges"] },
        { label: "Day 2 · Morning", tasks: ["Add product form with validation", "Activity feed"] },
        { label: "Day 2 · Final polish", tasks: ["New day reset", "Mobile layout and keyboard access"] },
      ],
    },
  },
  {
    id: "pixel-paint",
    name: "Pixel Paint",
    kind: "Creative app",
    category: "Creative",
    emoji: "🖌️",
    prompt:
      "A pixel art app with a 16×16 canvas, a colour palette, brush, eraser and fill tools, undo, and a mirror mode that paints both sides at once.",
    sample: "/samples/pixel-paint.html",
    image: "/showcase/pixel-paint.webp",
    blueprint: {
      overview:
        "Pixel Paint is a playful pixel-art editor. Pick a colour, paint on a 16×16 grid, flood-fill areas and use mirror mode to make symmetrical sprites in seconds.",
      goal: "Make creating little pixel characters fun and instant, with no learning curve.",
      audience: "Kids, hobbyists and game makers sketching sprites.",
      features: [
        { name: "Paint by dragging", description: "Click or drag across the grid to paint cells.", priority: "High" },
        { name: "Palette and tools", description: "Twelve colours plus brush, eraser and fill.", priority: "High" },
        { name: "Mirror mode", description: "Every stroke is mirrored to the other half for instant symmetry.", priority: "Medium" },
        { name: "Undo", description: "Step back through recent changes.", priority: "Medium" },
        { name: "Starter shapes", description: "One click draws a heart to start from.", priority: "Low" },
      ],
      screens: [
        { name: "Editor", purpose: "Draw", components: ["Pixel grid", "Palette", "Tool buttons", "Mirror toggle"] },
      ],
      techStack: [
        { label: "Frontend", value: "HTML, CSS grid and JavaScript" },
        { label: "Backend", value: "None needed for the MVP" },
        { label: "Database", value: "None" },
        { label: "Hosting", value: "Any static host" },
      ],
      buildPlan: [
        { label: "Day 1 · Morning", tasks: ["Grid rendering", "Brush painting with pointer events"] },
        { label: "Day 1 · Afternoon", tasks: ["Palette and eraser", "Flood fill"] },
        { label: "Day 2 · Morning", tasks: ["Mirror mode", "Undo history"] },
        { label: "Day 2 · Final polish", tasks: ["Starter shapes", "Touch support and layout"] },
      ],
    },
  },
  {
    id: "storefront",
    name: "Pebble & Pine",
    kind: "Online shop",
    category: "Ecommerce",
    emoji: "🌿",
    prompt:
      "An online shop for my handmade ceramics, candles and plants: a product grid I can filter by category, a cart drawer with quantities, a free-shipping nudge and a simple checkout.",
    sample: "/samples/storefront.html",
    image: "/showcase/storefront.webp",
    blueprint: {
      overview:
        "Pebble & Pine is a calm, warm storefront for a small maker. Shoppers browse by category, add items to a slide-out cart, adjust quantities and see how close they are to free shipping before checking out.",
      goal: "Make buying a gift take under a minute, on a phone or a laptop.",
      audience: "Gift buyers and regulars of a small handmade-goods business.",
      features: [
        { name: "Product grid", description: "Every product with a picture, short note and price.", priority: "High" },
        { name: "Category filters", description: "One tap to show ceramics, candles, plants or home goods.", priority: "High" },
        { name: "Cart drawer", description: "Add, remove and change quantities without leaving the page.", priority: "High" },
        { name: "Free-shipping nudge", description: "Shows how much more is needed for free shipping.", priority: "Medium" },
        { name: "Checkout", description: "A clear checkout step, ready to connect a payment provider.", priority: "Medium" },
      ],
      screens: [
        { name: "Shop", purpose: "Browse and add to cart", components: ["Header with cart", "Category chips", "Product cards"] },
        { name: "Cart", purpose: "Review the order", components: ["Line items", "Quantity steppers", "Subtotal", "Shipping message"] },
        { name: "Order placed", purpose: "Confirm the order", components: ["Confirmation message", "Keep shopping"] },
      ],
      techStack: [
        { label: "Frontend", value: "Next.js + Tailwind CSS" },
        { label: "Backend", value: "Next.js route handlers" },
        { label: "Payments", value: "Stripe Checkout" },
        { label: "Hosting", value: "Vercel" },
      ],
      buildPlan: [
        { label: "Day 1 · Morning", tasks: ["Product data and grid layout", "Category filters"] },
        { label: "Day 1 · Afternoon", tasks: ["Cart drawer with quantities", "Subtotal and shipping nudge"] },
        { label: "Day 2 · Morning", tasks: ["Checkout flow and confirmation", "Connect a payment provider in test mode"] },
        { label: "Day 2 · Final polish", tasks: ["Mobile layout, focus states and empty cart", "Product images and copy"] },
      ],
    },
  },
];

/** Extra showcase-only examples (not in the playground). */
export const EXTRA_SHOWCASE: Pick<Example, "id" | "name" | "kind" | "category" | "emoji" | "prompt" | "sample" | "image">[] = [
  {
    id: "bubble-pop",
    name: "Bubble Pop",
    kind: "Casual game",
    category: "Games",
    emoji: "🫧",
    prompt:
      "A relaxing game where colourful bubbles float up and you pop them for points. Golden bubbles give bonus points, and each round lasts 45 seconds.",
    sample: "/samples/bubble-pop.html",
    image: "/showcase/bubble-pop.webp",
  },
  {
    id: "beat-pad",
    name: "Beat Pad",
    kind: "Music experiment",
    category: "Experiments",
    emoji: "🥁",
    prompt:
      "A little drum machine: four sounds made in the browser, an 8-step sequencer I can switch on and off, tap pads, and a tempo slider.",
    sample: "/samples/beat-pad.html",
    image: "/showcase/beat-pad.webp",
  },
];

export const SHOWCASE = [...EXAMPLES, ...EXTRA_SHOWCASE];
export const SHOWCASE_CATEGORIES: ExampleCategory[] = ["Applications", "Games", "Websites", "Dashboards", "Ecommerce", "Productivity", "Creative", "Experiments"];
