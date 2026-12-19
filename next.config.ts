import type { NextConfig } from "next";

const isProduction = process.env.NODE_ENV === "production";

// Where the browser may connect: our own API plus Supabase (sign-in and the
// database, which the browser reads directly under Row Level Security).
function supabaseOrigins(): string[] {
  try {
    const url = new URL(process.env.NEXT_PUBLIC_SUPABASE_URL ?? "");
    const ws = url.protocol === "https:" ? `wss://${url.host}` : `ws://${url.host}`;
    return [url.origin, ws];
  } catch {
    return ["https://*.supabase.co", "wss://*.supabase.co"];
  }
}

// Vercel's preview toolbar only appears on preview deployments.
const vercelPreview = process.env.VERCEL_ENV === "preview" ? ["https://vercel.live"] : [];

// Content Security Policy. Next.js renders small inline scripts, so scripts
// are limited to our own origin plus inline (no outside script can load).
// Built apps run in a sandboxed srcdoc iframe and inherit this policy, which
// also stops them from contacting other servers.
function contentSecurityPolicy({ allowEval }: { allowEval: boolean }): string {
  const evalSource = allowEval || !isProduction ? " 'unsafe-eval'" : "";
  return [
    "default-src 'self'",
    `script-src 'self' 'unsafe-inline'${evalSource} ${vercelPreview.join(" ")}`.trim(),
    "style-src 'self' 'unsafe-inline'",
    "img-src 'self' data: blob:",
    "font-src 'self' data:",
    "media-src 'self' data: blob:",
    `connect-src 'self' ${supabaseOrigins().join(" ")} ${vercelPreview.join(" ")}`.trim(),
    `frame-src 'self' ${vercelPreview.join(" ")}`.trim(),
    "worker-src 'self'",
    "manifest-src 'self'",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
    "frame-ancestors 'none'",
  ].join("; ");
}

// MoneyBeats' policy: the same rules, plus what a Flutter web app needs.
function moneyBeatsSecurityPolicy(): string {
  const supabase = ["https://*.supabase.co", "wss://*.supabase.co"];
  // Free music: searching the Internet Archive, downloading songs from its
  // file servers, and showing album covers.
  const archive = ["https://archive.org", "https://*.archive.org"];
  return [
    "default-src 'self'",
    `script-src 'self' 'unsafe-inline' 'wasm-unsafe-eval' ${vercelPreview.join(" ")}`.trim(),
    "style-src 'self' 'unsafe-inline'",
    `img-src 'self' data: blob: ${archive.join(" ")}`,
    "font-src 'self' data: https://fonts.gstatic.com",
    "media-src 'self' data: blob:",
    `connect-src 'self' data: blob: https://fonts.gstatic.com ${archive.join(" ")} ${supabase.join(" ")} ${vercelPreview.join(" ")}`.trim(),
    `frame-src 'self' ${vercelPreview.join(" ")}`.trim(),
    "worker-src 'self' blob:",
    "manifest-src 'self'",
    "object-src 'none'",
    "base-uri 'self'",
    "form-action 'self'",
    "frame-ancestors 'none'",
  ].join("; ");
}

const securityHeaders = [
  { key: "Content-Security-Policy", value: contentSecurityPolicy({ allowEval: false }) },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "X-Frame-Options", value: "DENY" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=(), payment=()" },
  { key: "Cross-Origin-Opener-Policy", value: "same-origin" },
];

const nextConfig: NextConfig = {
  poweredByHeader: false,
  async headers() {
    return [
      { source: "/(.*)", headers: securityHeaders },
      {
        // Project pages play people's built apps, which inherit this policy.
        // Some apps (calculators, for example) use eval, so it stays allowed
        // here. The apps themselves run sandboxed, without network access.
        // (Later rules win, so this replaces the policy above for these pages.)
        source: "/projects/:path*",
        headers: [{ key: "Content-Security-Policy", value: contentSecurityPolicy({ allowEval: true }) }],
      },
      {
        // The service worker must always be fresh, and may only run our own code.
        source: "/sw.js",
        headers: [
          { key: "Content-Type", value: "application/javascript; charset=utf-8" },
          { key: "Cache-Control", value: "no-cache, no-store, must-revalidate" },
          { key: "Content-Security-Policy", value: "default-src 'self'; script-src 'self'" },
        ],
      },
      {
        // MoneyBeats (the Flutter web app in public/moneybeats) needs a little
        // more than the rest of the site: WebAssembly for its graphics engine
        // and its on-device database, blob: URLs for the songs people import,
        // Google's font server for characters its bundled fonts lack, and
        // the Internet Archive for free music.
        // Nothing else changes, and people's music never leaves the browser.
        source: "/moneybeats/:path*",
        headers: [{ key: "Content-Security-Policy", value: moneyBeatsSecurityPolicy() }],
      },
      {
        source: "/moneybeats",
        headers: [{ key: "Content-Security-Policy", value: moneyBeatsSecurityPolicy() }],
      },
    ];
  },
  rewrites() {
    return [
      // MoneyBeats (the Flutter web app in public/moneybeats) opens at /moneybeats.
      { source: "/moneybeats", destination: "/moneybeats/index.html" },
    ];
  },
};

export default nextConfig;
