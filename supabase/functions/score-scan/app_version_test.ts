import { assertEquals } from "@std/assert";
import { buildFromUserAgent, compareVersions, outdatedVersion } from "./app_version.ts";

Deno.test("buildFromUserAgent reads the build from iOS's default User-Agent", () => {
  assertEquals(buildFromUserAgent("Splitsy/11 CFNetwork/3826.500.111 Darwin/25.0.0"), 11);
  assertEquals(buildFromUserAgent("GSPOT/12 CFNetwork/3860.100.1 Darwin/25.4.0"), 12);
  assertEquals(buildFromUserAgent("Splitsy%20Beta/10 CFNetwork/3826.500.111 Darwin/25.0.0"), 10);
});

Deno.test("buildFromUserAgent ignores anything else", () => {
  assertEquals(buildFromUserAgent(null), null);
  assertEquals(buildFromUserAgent(undefined), null);
  assertEquals(buildFromUserAgent(""), null);
  assertEquals(buildFromUserAgent("curl/8.7.1"), null);
  assertEquals(buildFromUserAgent("Deno/2.1.4"), null);
  assertEquals(buildFromUserAgent("Mozilla/5.0 (iPhone; CPU iPhone OS 26_1 like Mac OS X) AppleWebKit/605.1.15"), null);
  assertEquals(buildFromUserAgent("Splitsy/1.1.0 CFNetwork/3826.500.111 Darwin/25.0.0"), null);
});

Deno.test("compareVersions compares part by part", () => {
  assertEquals(compareVersions("1.1.0", "1.2.0"), -1);
  assertEquals(compareVersions("1.2.0", "1.1.9"), 1);
  assertEquals(compareVersions("1.2", "1.2.0"), 0);
  assertEquals(compareVersions("1.10.0", "1.9.0"), 1);
});

Deno.test("outdatedVersion only stops builds without the update screen, below the minimum", () => {
  // The minimum today: nobody stops.
  assertEquals(outdatedVersion(10, "1.0.0"), null);
  assertEquals(outdatedVersion(11, "1.0.0"), null);
  // Raised to 1.1.0: only 1.0.0.
  assertEquals(outdatedVersion(10, "1.1.0"), "1.0.0");
  assertEquals(outdatedVersion(11, "1.1.0"), null);
  // Raised to 1.2.0: both.
  assertEquals(outdatedVersion(10, "1.2.0"), "1.0.0");
  assertEquals(outdatedVersion(11, "1.2.0"), "1.1.0");
  // Builds with the screen, old TestFlight builds and unknown callers are left alone.
  assertEquals(outdatedVersion(12, "9.9.9"), null);
  assertEquals(outdatedVersion(9, "1.2.0"), null);
  assertEquals(outdatedVersion(null, "1.2.0"), null);
  // No minimum (couldn't be read): never stop anyone.
  assertEquals(outdatedVersion(11, null), null);
});
