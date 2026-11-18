import { describe, expect, it } from "vitest";
import { ACTIONS, can, type Action, type Role } from "./permissions";

// The brief's table, row by row (docs/phases/10-founders-portal.md, "Roles and permissions").
const EXPECTED: Record<Action, Record<Role, boolean>> = {
  view: { founder: true, admin: true, manager: true },
  moderate: { founder: true, admin: true, manager: false },
  ban: { founder: true, admin: true, manager: false },
  bar_tips: { founder: true, admin: true, manager: false },
  edit_bars: { founder: true, admin: true, manager: false },
  remove_scan: { founder: true, admin: true, manager: false },
  merge_bars: { founder: true, admin: false, manager: false },
  delete_bar: { founder: true, admin: false, manager: false },
  override_score: { founder: true, admin: false, manager: false },
  delete_account: { founder: true, admin: false, manager: false },
  spend_caps: { founder: true, admin: false, manager: false },
  team: { founder: true, admin: false, manager: false },
  manage: { founder: true, admin: false, manager: false },
};

describe("permission matrix", () => {
  it("covers every action", () => {
    expect(Object.keys(EXPECTED).sort()).toEqual([...ACTIONS].sort());
  });

  for (const action of ACTIONS) {
    for (const role of ["founder", "admin", "manager"] as const) {
      it(`${role} ${EXPECTED[action][role] ? "may" : "may not"} ${action}`, () => {
        expect(can(role, action)).toBe(EXPECTED[action][role]);
      });
    }
  }

  it("refuses people without a role", () => {
    for (const action of ACTIONS) {
      expect(can(null, action)).toBe(false);
      expect(can(undefined, action)).toBe(false);
      expect(can("owner" as Role, action)).toBe(false);
    }
  });
});
