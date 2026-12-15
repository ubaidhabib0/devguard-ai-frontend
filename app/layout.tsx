import type { Metadata } from "next";
import { connection } from "next/server";
import "./globals.css";

export const metadata: Metadata = {
  title: "DevGuard AI | Security Workspace",
  description: "Assess source code, review website security, and check suspicious links for phishing signals.",
};

export default async function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  // Each HTML document must be rendered with its own CSP nonce.
  await connection();
  return <html lang="en"><body>{children}</body></html>;
}
