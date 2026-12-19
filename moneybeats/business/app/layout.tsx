import type { Metadata, Viewport } from "next";
import localFont from "next/font/local";
import { SessionProvider } from "@/lib/session";
import "./globals.css";

const manrope = localFont({
  src: [
    { path: "./fonts/Manrope-Regular.ttf", weight: "400" },
    { path: "./fonts/Manrope-Medium.ttf", weight: "500" },
    { path: "./fonts/Manrope-SemiBold.ttf", weight: "600" },
    { path: "./fonts/Manrope-Bold.ttf", weight: "700" },
    { path: "./fonts/Manrope-ExtraBold.ttf", weight: "800" },
  ],
  variable: "--font-manrope",
  display: "swap",
});

export const metadata: Metadata = {
  title: "MoneyBeats Business",
  description: "Fund listening campaigns, artist discovery and audio research with MoneyBeats listeners.",
  icons: { icon: "/logo.png" },
  robots: { index: false, follow: false },
};

export const viewport: Viewport = {
  themeColor: "#0c0e14",
  width: "device-width",
  initialScale: 1,
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={manrope.variable}>
      <body>
        <SessionProvider>{children}</SessionProvider>
      </body>
    </html>
  );
}
