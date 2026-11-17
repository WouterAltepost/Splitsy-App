import type { Metadata, Viewport } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "Splitsy Portal",
  description: "Run Splitsy: moderation, bars, look-ups and numbers.",
  robots: { index: false, follow: false },
};

export const viewport: Viewport = {
  themeColor: "#0e0c0a",
  colorScheme: "dark",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="en-GB" className="h-full">
      <body className="min-h-full">{children}</body>
    </html>
  );
}
