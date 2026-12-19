import { defineConfig, globalIgnores } from "eslint/config";
import nextVitals from "eslint-config-next/core-web-vitals";
import nextTs from "eslint-config-next/typescript";

const eslintConfig = defineConfig([
  ...nextVitals,
  ...nextTs,
  // Override default ignores of eslint-config-next.
  globalIgnores([
    // Default ignores of eslint-config-next:
    ".next/**",
    "out/**",
    "build/**",
    "next-env.d.ts",
    // YourAnimeList and the Connected desktop are separate Next.js apps
    // with their own lint configs.
    "yal/**",
    "connected/**",
    "plantpal/**",
    "apps/**",
    // MoneyBeats is a Flutter app; its Supabase Edge Functions are Deno code
    // with their own config (moneybeats/supabase/functions/deno.json).
    "moneybeats/**",
    // MoneyBeats' compiled web build (tool/publish_web.sh), not source code.
    "public/moneybeats/**",
  ]),
  {
    // Node test scripts (CommonJS) run outside the Next.js app.
    files: ["tests/**/*.cjs"],
    rules: { "@typescript-eslint/no-require-imports": "off" },
  },
]);

export default eslintConfig;
