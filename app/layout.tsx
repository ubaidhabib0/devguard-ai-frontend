import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "DevGuard AI | Security Workspace",
  description: "Assess source code, review website security, and check suspicious links for phishing signals.",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return <html lang="en"><body>{children}</body></html>;
}
