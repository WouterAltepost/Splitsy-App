// Version numbers for the forced-update setting (21 Nov 2026). Mirrors the app's AppVersion and the SQL check.

const VERSION = /^[0-9]{1,3}(\.[0-9]{1,3}){1,2}$/;

/** "1.2" or "1.2.3", as the database accepts. */
export function isVersion(value: string): boolean {
  return VERSION.test(value);
}

/** Negative when a is older than b, 0 when equal ("1.2" equals "1.2.0"), positive when newer. */
export function compareVersions(a: string, b: string): number {
  const left = a.split(".").map(Number);
  const right = b.split(".").map(Number);
  for (let i = 0; i < Math.max(left.length, right.length); i++) {
    const diff = (left[i] ?? 0) - (right[i] ?? 0);
    if (diff !== 0) return diff;
  }
  return 0;
}
