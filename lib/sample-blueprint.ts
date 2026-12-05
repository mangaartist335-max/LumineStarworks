import type { BuildBrief } from "@/lib/types";

// An illustrative example written by the BuildBrief team to show visitors
// what a blueprint looks like before they sign up. It follows the exact
// format the AI produces (checked against buildBriefSchema in the tests),
// but it is not a real customer's project and is labelled as an example
// wherever it's shown.
export const SAMPLE_PROJECT = {
  name: "Bubble Pop",
  projectType: "Game" as const,
  idea:
    "A relaxing game where colourful bubbles float up and you pop them for points. Golden bubbles give bonus points, and it gets a little faster over time.",
};

export const SAMPLE_BLUEPRINT: BuildBrief = {
  projectOverview:
    "Bubble Pop is a short, relaxing browser game. Colourful bubbles drift up from the bottom of the screen and the player taps or clicks them to pop them for points. Rare golden bubbles are worth extra, and the pace slowly increases so each round stays interesting. A round ends when ten bubbles escape off the top.",
  productGoal:
    "Give players a calm, satisfying game they can enjoy in one or two minutes, on a phone or a computer, with no sign-up. The first version must feel smooth and responsive, keep a best score on the device, and be simple enough to understand without instructions.",
  targetUser:
    "Casual players of all ages who want a quick, low-stress game during a break, mostly on phones.",
  mvpFeatures: [
    {
      name: "Floating bubbles",
      description: "Bubbles of random sizes and colours spawn at the bottom and float upward at varying speeds, drawn on a canvas at 60 frames per second.",
      priority: "High",
    },
    {
      name: "Tap or click to pop",
      description: "Tapping or clicking a bubble pops it with a short animation and sound, and adds points (smaller bubbles are worth more).",
      priority: "High",
    },
    {
      name: "Golden bonus bubbles",
      description: "About one bubble in twenty is golden and worth five times the points, with a sparkle effect.",
      priority: "High",
    },
    {
      name: "Gentle difficulty ramp",
      description: "Spawn rate and float speed increase a little every 20 seconds, capped so the game never becomes frantic.",
      priority: "Medium",
    },
    {
      name: "Round end and best score",
      description: "The round ends after ten bubbles escape; the final score is shown with the best score, which is saved on the device.",
      priority: "Medium",
    },
    {
      name: "Sound toggle",
      description: "Soft pop and chime sounds with a mute button that remembers the player's choice.",
      priority: "Low",
    },
  ],
  laterFeatures: [
    { name: "Online leaderboard", description: "Fun for competition, but needs accounts and moderation, which aren't needed to prove the core game." },
    { name: "Power-ups", description: "Slow-motion and multi-pop power-ups add depth once the basic loop is proven enjoyable." },
    { name: "Daily challenge", description: "A fixed seed each day encourages return visits, but only matters once players like the game." },
  ],
  screens: [
    {
      name: "Title",
      purpose: "Introduce the game and start a round.",
      components: ["Game title", "Best score", "Play button", "Sound toggle"],
      interactions: ["Tap Play to start", "Toggle sound on or off"],
    },
    {
      name: "Game",
      purpose: "Where bubbles float up and the player pops them.",
      components: ["Full-screen canvas", "Score counter", "Escaped-bubbles meter", "Pause button"],
      interactions: ["Tap or click bubbles to pop them", "Pause and resume"],
    },
    {
      name: "Round over",
      purpose: "Show the result and invite another round.",
      components: ["Final score", "Best score with a 'New best!' badge", "Play again button"],
      interactions: ["Play again", "Return to the title screen"],
    },
  ],
  userFlow: [
    "Open the game and see the title screen with the best score.",
    "Tap Play; bubbles begin floating up.",
    "Pop bubbles for points, chasing golden ones for bonuses.",
    "After ten bubbles escape, see the final score and best score.",
    "Tap Play again to start a new round.",
  ],
  techStack: {
    frontend: "TypeScript with HTML canvas, built with Vite",
    backend: "None for the first version (static site)",
    database: "None; best score stored in localStorage",
    authentication: "None",
    hosting: "Any static host (for example Vercel or Netlify)",
    aiServices: null,
  },
  databasePlan: [],
  projectStructure: [
    "bubble-pop/",
    "├─ index.html",
    "├─ src/",
    "│  ├─ main.ts          # start-up and screen switching",
    "│  ├─ game.ts          # game loop, spawning, difficulty",
    "│  ├─ bubble.ts        # bubble model and drawing",
    "│  ├─ input.ts         # tap and click handling",
    "│  ├─ audio.ts         # pop and chime sounds, mute",
    "│  └─ storage.ts       # best score and settings",
    "└─ styles.css",
  ].join("\n"),
  uiComponents: [
    { name: "ScoreCounter", description: "Large, readable score in the top corner that bumps briefly on each pop." },
    { name: "EscapeMeter", description: "Ten small circles that fill as bubbles escape, so the end of the round is never a surprise." },
    { name: "PrimaryButton", description: "Big rounded button used for Play and Play again, easy to hit on a phone." },
    { name: "SoundToggle", description: "Speaker icon button with an accessible label that remembers its state." },
  ],
  buildPlan: {
    dayOneMorning: ["Set up the Vite + TypeScript project and a full-screen canvas", "Draw a single bubble and animate it upward"],
    dayOneAfternoon: ["Spawn bubbles with random size, colour and speed", "Detect taps and clicks on bubbles and remove popped ones"],
    dayOneEvening: ["Add scoring and the score counter", "Count escaped bubbles and end the round at ten"],
    dayTwoMorning: ["Add golden bubbles and the difficulty ramp", "Build the title and round-over screens"],
    dayTwoAfternoon: ["Add pop and chime sounds with a mute toggle", "Save the best score and settings in localStorage"],
    dayTwoFinalPolish: ["Tune speeds and spawn rates by playtesting", "Check phone layouts, touch targets and keyboard access", "Deploy to a static host"],
  },
  definitionOfDone: [
    "Bubbles spawn, float and can be popped smoothly on phone and desktop.",
    "Score, golden bonuses and the difficulty ramp work as described.",
    "A round ends after ten escaped bubbles and shows the final and best score.",
    "The best score and sound setting survive a page reload.",
    "The game works without sound and without storage (no errors).",
  ],
  architecture:
    "A single-page static web app. The game loop runs in the browser with requestAnimationFrame, keeping all state in memory; only the best score and the sound setting are saved to localStorage. There is no server, database or third-party service.",
  apiRequirements: [],
  testingPlan: [
    "Unit-test the difficulty ramp and scoring rules.",
    "Play full rounds on a phone and a desktop browser.",
    "Reload the page and confirm the best score and sound setting persist.",
    "Block storage in the browser and confirm the game still runs.",
  ],
  deploymentPlan:
    "Run the production build and upload the output folder to a static host. No environment variables or server are required.",
  claudePrompt:
    "Build \"Bubble Pop\", a relaxing browser game in TypeScript with HTML canvas and Vite. Colourful bubbles float up from the bottom; the player taps or clicks to pop them for points (smaller bubbles score more). One in twenty bubbles is golden and worth 5x. Every 20 seconds the spawn rate and speed increase slightly (capped). The round ends when ten bubbles escape; show the final and best score (stored in localStorage, wrapped in try/catch). Include a title screen, a round-over screen, soft Web Audio sounds with a remembered mute toggle, touch and mouse input, and accessible buttons. Follow the file structure and build plan in this blueprint.",
  claudeMd:
    "# Bubble Pop\n\nRelaxing canvas game in TypeScript + Vite.\n\n- Keep game state in memory; only best score and sound setting go to localStorage (always in try/catch).\n- Use requestAnimationFrame for the loop; never block the main thread.\n- Every button needs an accessible label and a 44px touch target.\n- Run `npm run build` and play a full round before finishing a task.",
  agentsMd:
    "# AGENTS.md\n\nStatic TypeScript game. Commands: `npm install`, `npm run dev`, `npm run build`, `npm test`.\nCode lives in `src/`. Keep modules small and focused (game loop, bubbles, input, audio, storage).",
};
