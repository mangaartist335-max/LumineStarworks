import { resolve } from "node:path";
import { defineConfig } from "vite";

// The bundled pages BuildBrief ships inside the desktop app: the startup /
// offline screen and the settings window. Served by Tauri, never from the web.
export default defineConfig({
  clearScreen: false,
  server: { port: 1420, strictPort: true },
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
