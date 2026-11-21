import "server-only";

/** Splitsy on the App Store (app id from App Store Connect). The app is sold in Europe, so ask the Dutch store. */
const LOOKUP = "https://itunes.apple.com/lookup?id=6833879431&country=nl";

/**
 * The version live on the App Store now, or null when Apple can't be reached. Apple's lookup can lag a few hours
 * behind a release, so a just-released version may not show yet.
 */
export async function liveAppStoreVersion(): Promise<string | null> {
  try {
    const response = await fetch(LOOKUP, { cache: "no-store", signal: AbortSignal.timeout(5000) });
    if (!response.ok) return null;
    const body = (await response.json()) as { results?: { version?: unknown }[] };
    const version = body.results?.[0]?.version;
    return typeof version === "string" ? version : null;
  } catch {
    return null;
  }
}
