import { ROLE_DESCRIPTIONS, ROLE_LABELS, ROLES, type Role } from "@/lib/permissions";

/** The three roles as radio cards, for the Team page and the user page. */
export function RoleSelect({ current }: { current: Role | null }) {
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="label">Role</legend>
      {ROLES.map((role) => (
        <label
          key={role}
          className="flex cursor-pointer gap-3 rounded-[12px] border border-hairline p-3 has-[:checked]:border-foam/40 has-[:checked]:bg-raised"
        >
          <input type="radio" name="role" value={role} defaultChecked={current === role} required className="mt-1 accent-[#f3e9d7]" />
          <span>
            <span className="block text-sm font-semibold">{ROLE_LABELS[role]}</span>
            <span className="block text-xs text-foam-muted">{ROLE_DESCRIPTIONS[role]}</span>
          </span>
        </label>
      ))}
    </fieldset>
  );
}
