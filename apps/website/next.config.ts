import path from "node:path";
import type { NextConfig } from "next";

const isProduction = process.env.NODE_ENV === "production";
const appUrl = (process.env.NEXT_PUBLIC_APP_URL || "https://buildbrief-beta.vercel.app").replace(/\/$/, "");

// Vercel's preview toolbar only appears on preview deployments.
const vercelPreview = process.env.VERCEL_ENV === "preview" ? " https://vercel.live" : "";

// The website loads nothing from other servers: no trackers, no third-party
// scripts, no fonts from elsewhere (next/font self-hosts them). Next.js renders
// small inline scripts, hence 'unsafe-inline' for scripts.
const siteCsp = [
  "default-src 'self'",
  `script-src 'self' 'unsafe-inline'${isProduction ? "" : " 'unsafe-eval'"}${vercelPreview}`,
  "style-src 'self' 'unsafe-inline'",
  "img-src 'self' data: blob:",
  "font-src 'self'",
  `connect-src 'self'${vercelPreview}`,
  "frame-src 'self'",
  "media-src 'self'",
  "object-src 'none'",
  "base-uri 'self'",
  "form-action 'self'",
  "frame-ancestors 'none'",
  ...(isProduction ? ["upgrade-insecure-requests"] : []),
].join("; ");

// Sample apps under /samples run inside sandboxed iframes (no same-origin
// access). They may run their own inline code but can't load or contact
// anything, and can only be framed by this website.
const sampleCsp = [
  "default-src 'none'",
  "script-src 'unsafe-inline'",
  "style-src 'unsafe-inline'",
  "img-src data: blob:",
  "media-src data: blob:",
  "frame-ancestors 'self'",
].join("; ");

const securityHeaders = [
  { key: "Content-Security-Policy", value: siteCsp },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=(), payment=(), usb=()" },
  { key: "Cross-Origin-Opener-Policy", value: "same-origin" },
  ...(isProduction ? [{ key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains" }] : []),
];

const nextConfig: NextConfig = {
  // This website lives inside the BuildBrief repository; keep Turbopack (and
  // file tracing) inside apps/website so it never picks up the app's files.
  turbopack: { root: path.join(__dirname) },
  outputFileTracingRoot: path.join(__dirname),
  // Lets the test runner build a second copy (with a test release) side by side.
  distDir: process.env.NEXT_DIST_DIR || ".next",
  poweredByHeader: false,
  images: { formats: ["image/avif", "image/webp"] },
  async headers() {
    return [
      { source: "/:path*", headers: securityHeaders },
      // Later rules win: the sample apps get their own locked-down policy.
      {
        source: "/samples/:path*",
        headers: [
          { key: "Content-Security-Policy", value: sampleCsp },
          { key: "X-Frame-Options", value: "SAMEORIGIN" },
        ],
      },
      // Published installers: each version has its own folder and never
      // changes, so it can be cached forever and always downloads as a file.
      {
        source: "/releases/windows/:arch/:version/:file",
        headers: [
          { key: "Cache-Control", value: "public, max-age=31536000, immutable" },
          { key: "Content-Disposition", value: "attachment" },
          { key: "X-Content-Type-Options", value: "nosniff" },
        ],
      },
    ];
  },
  async redirects() {
    // The legal documents live with the BuildBrief app, so there is one
    // reviewed copy of each. Not permanent, so they can move here later.
    return [
      { source: "/privacy", destination: `${appUrl}/privacy`, permanent: false },
      { source: "/terms", destination: `${appUrl}/terms`, permanent: false },
      { source: "/refunds", destination: `${appUrl}/refunds`, permanent: false },
      { source: "/cookies", destination: `${appUrl}/cookies`, permanent: false },
    ];
  },
};

export default nextConfig;
