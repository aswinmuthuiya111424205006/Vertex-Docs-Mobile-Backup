import { defineConfig } from "vitest/config";
import react from "@vitejs/plugin-react";

const PROD_API_ORIGIN = "https://vertex-docs-mobile-app-development.onrender.com";

export default defineConfig(({ command, mode }) => {
  const isLocalDev = command === "serve" && mode === "development";

  // In local Vite development mode only, route client requests via same-origin `/api`
  // so browser requests do not hit Render cross-origin CORS restrictions.
  // Production builds (`vite build`) and staging mode remain completely unaffected.
  if (isLocalDev) {
    (globalThis as any).process.env.VITE_API_BASE_URL = "/api";
  }

  return {
    plugins: [react()],
    server: {
      port: 5173,
      proxy: isLocalDev
        ? {
            "/api": {
              target: PROD_API_ORIGIN,
              changeOrigin: true,
              secure: true,
            },
          }
        : {
            "/api": {
              target: "http://localhost:5000",
              changeOrigin: true,
            },
          },
    },
    test: {
      environment: "jsdom",
      globals: true,
      setupFiles: "./src/test/setup.ts",
    },
  };
});
