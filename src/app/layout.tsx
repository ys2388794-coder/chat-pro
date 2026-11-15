import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";
import { PrefsProvider } from "@/components/Prefs";
import "./globals.css";

export const metadata: Metadata = {
  title: "Chat Pro — private, local-first, zero-cost messenger",
  description:
    "End-to-end encrypted messenger with a Liquid Glass UI. Built on 100% free tiers: Firebase Spark, GitHub Actions, Vercel.",
};

export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
  themeColor: "#7c5cff",
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en" suppressHydrationWarning>
      <body className="antialiased">
        <PrefsProvider>{children}</PrefsProvider>
      </body>
    </html>
  );
}
