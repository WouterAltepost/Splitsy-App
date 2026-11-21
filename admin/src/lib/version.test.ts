import { describe, expect, it } from "vitest";
import { compareVersions, isVersion } from "./version";

describe("versions", () => {
  it("accepts what the database accepts", () => {
    expect(isVersion("1.2")).toBe(true);
    expect(isVersion("1.2.3")).toBe(true);
    expect(isVersion("1")).toBe(false);
    expect(isVersion("1.2.3.4")).toBe(false);
    expect(isVersion("v1.2")).toBe(false);
    expect(isVersion("")).toBe(false);
  });

  it("compares part by part", () => {
    expect(compareVersions("1.10.0", "1.9.0")).toBeGreaterThan(0);
    expect(compareVersions("1.1.0", "1.1.1")).toBeLessThan(0);
    expect(compareVersions("1.2", "1.2.0")).toBe(0);
    expect(compareVersions("2.0", "1.99.99")).toBeGreaterThan(0);
  });
});
