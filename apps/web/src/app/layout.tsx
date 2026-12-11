import { Analytics } from "@vercel/analytics/next";
import type { Metadata } from "next";
import { Bricolage_Grotesque } from "next/font/google";
import "./globals.css";

const bricolage = Bricolage_Grotesque({
  variable: "--font-bricolage",
  subsets: ["latin"],
  axes: ["opsz"],
});

export const metadata: Metadata = {
  title: "Agent Usage: AI Limit Tracker",
  description:
    "Agent Usage keeps your AI coding limits in the Mac menu bar and on your iPhone, and tells you in plain words whether each one lasts until it resets. Claude, Codex, Cursor, Grok, Gemini CLI and Antigravity.",
  // Open Graph title and description are inherited from the document's.
  openGraph: { type: "website" },
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html
      lang="en"
      data-scroll-behavior="smooth"
      className={`${bricolage.variable} scroll-smooth antialiased motion-reduce:scroll-auto`}
    >
      <body className="overflow-x-hidden font-sans text-base leading-normal">
        {children}
        <Analytics />
      </body>
    </html>
  );
}
