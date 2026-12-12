import { resolve } from "node:path";
import { defineConfig } from "vite";

// The bundled pages BuildBrief ships inside the desktop app: the startup /
// offline screen and the settings window. Served by Tauri, never from the web.
export default defineConfig({
  clearScreen: false,
  server: { port: 1420, strictPort: true },
  // The pages use plain CSS. An inline (empty) PostCSS config stops Vite from
  // picking up the repository root's Tailwind config.
  css: { postcss: {} },
  build: {
    target: "chrome110",
    outDir: "dist",
    emptyOutDir: true,
    assetsInlineLimit: 0,
    rollupOptions: {
      input: {
        index: resolve(import.meta.dirname, "index.html"),
        settings: resolve(import.meta.dirname, "settings.html"),
      },
    },
  },
});
