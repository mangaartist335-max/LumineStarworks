import { defineConfig, globalIgnores } from "eslint/config";
import nextVitals from "eslint-config-next/core-web-vitals";
import nextTs from "eslint-config-next/typescript";

export default defineConfig([
  ...nextVitals,
  ...nextTs,
  globalIgnores([".next/**", "out/**", "build/**", "next-env.d.ts", "public/**"]),
  {
    // Node test scripts (CommonJS / plain ESM) run outside the Next.js app.
    files: ["tests/**/*.cjs", "tests/**/*.mjs"],
    rules: { "@typescript-eslint/no-require-imports": "off" },
  },
]);
