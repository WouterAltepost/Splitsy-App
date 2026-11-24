// Old builds and the minimum app version (24 Nov 2026, Wouter). From 1.2.0 (build 12) the app checks the minimum
// itself and covers everything with an update screen. 1.0.0 and 1.1.0 can't, so score-scan stops scoring for them
// once the minimum set on the portal's Numbers page is above their version, with a message they show as it is.

/** Builds that shipped without the update screen, with their version. Nothing else is checked here. */
export const BUILDS_WITHOUT_UPDATE_SCREEN: Readonly<Record<number, string>> = { 10: "1.0.0", 11: "1.1.0" };

/** Shown by those builds on their "scan failed" screen. */
export const UPDATE_REQUIRED_MESSAGE =
  "This version of Splitsy is no longer supported. Update it in the App Store to keep scoring your splits.";

/**
 * The build number from iOS's default User-Agent, "<app>/<build> CFNetwork/<version> Darwin/<version>".
 * The app doesn't set its own, so every request carries one. Anything else gives null.
 */
export function buildFromUserAgent(userAgent: string | null | undefined): number | null {
  const match = userAgent?.match(/^[^\s/]+\/(\d+)\s+CFNetwork\//);
  return match ? Number(match[1]) : null;
}

/** Compares "1.2" and "1.2.0" style versions part by part; missing parts count as 0. */
export function compareVersions(a: string, b: string): number {
  const left = a.split(".").map(Number);
  const right = b.split(".").map(Number);
  for (let i = 0; i < Math.max(left.length, right.length); i++) {
    const difference = (left[i] ?? 0) - (right[i] ?? 0);
    if (difference !== 0) return Math.sign(difference);
  }
  return 0;
}

/** The version of a build without the update screen that is below `minimum`; null for every other case. */
export function outdatedVersion(build: number | null, minimum: string | null): string | null {
  if (build === null || minimum === null) return null;
  const version = BUILDS_WITHOUT_UPDATE_SCREEN[build];
  if (!version) return null;
  return compareVersions(version, minimum) < 0 ? version : null;
}
