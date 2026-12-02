import type { NextConfig } from "next";

const nextConfig: NextConfig = {
  rewrites() {
    return [
      // MoneyBeats (the Flutter web app in public/moneybeats) opens at /moneybeats.
      { source: "/moneybeats", destination: "/moneybeats/index.html" },
    ];
  },
};

export default nextConfig;
