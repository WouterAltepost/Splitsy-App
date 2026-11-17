import type { Metadata } from "next";
import { ActionDialog } from "@/components/ActionDialog";
import { Avatar, Card, EmptyState, ErrorNote, PageHeader, Pill } from "@/components/ui";
import { When } from "@/components/When";
import { requireStaff } from "@/lib/auth";
import { firstParam } from "@/lib/format";
import { ROLE_DESCRIPTIONS, ROLE_LABELS, ROLES, type Role } from "@/lib/permissions";
import { signedUrls } from "@/lib/photos";
import { service } from "@/lib/supabase/service";
import { setRole } from "./actions";

export const metadata: Metadata = { title: "Team · Splitsy Portal" };

interface StaffRow {
  user_id: string;
  username: string;
  display_name: string;
  avatar_color: string;
  avatar_path: string | null;
  email: string | null;
  role: Role;
  granted_by: string | null;
  granted_at: string;
  suspended: boolean;
}

interface UserRow {
  id: string;
  username: string;
  display_name: string;
  avatar_color: string;
  avatar_path: string | null;
  email: string | null;
  role: Role | null;
  suspended: boolean;
}

function RoleSelect({ current }: { current: Role | null }) {
  return (
    <fieldset className="flex flex-col gap-2">
      <legend className="label">Role</legend>
      {ROLES.map((role) => (
        <label key={role} className="flex cursor-pointer gap-3 rounded-[12px] border border-hairline p-3 has-[:checked]:border-foam/40 has-[:checked]:bg-raised">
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

export default async function TeamPage({ searchParams }: PageProps<"/team">) {
  const staff = await requireStaff("team");
  const q = firstParam((await searchParams).q);
  const db = service();
  const [{ data: team, error: teamError }, search] = await Promise.all([
    db.rpc("admin_staff_list", { actor: staff.id }),
    q.length >= 2 ? db.rpc("admin_search_users", { actor: staff.id, query: q, filter: "all", max_rows: 20, skip: 0 }) : null,
  ]);
  const rows = (team ?? []) as StaffRow[];
  const results = ((search?.data ?? []) as UserRow[]).filter((u) => !rows.some((r) => r.user_id === u.id));
  const photos = await signedUrls("avatars", [...rows.map((r) => r.avatar_path), ...results.map((r) => r.avatar_path)]);
  const founders = rows.filter((r) => r.role === "founder").length;

  return (
    <>
      <PageHeader title="Team" subtitle="Who can sign in to the portal, and what they can do. Only founders change this." />

      <Card title="People with a role" className="mb-6">
        {teamError ? (
          <ErrorNote message="Couldn't load the team. Refresh to try again." />
        ) : rows.length === 0 ? (
          <EmptyState title="Nobody has a role yet" />
        ) : (
          <ul className="divide-y divide-hairline">
            {rows.map((r) => {
              const lastFounder = r.role === "founder" && founders <= 1;
              return (
                <li key={r.user_id} className="flex flex-col gap-3 py-3 sm:flex-row sm:items-center">
                  <div className="flex min-w-0 flex-1 items-center gap-3">
                    <Avatar name={r.display_name} color={r.avatar_color} url={photos.get(r.avatar_path ?? "")} />
                    <div className="min-w-0">
                      <div className="flex flex-wrap items-center gap-2">
                        <a href={`/users/${r.user_id}`} className="font-semibold hover:underline">
                          {r.display_name}
                        </a>
                        <Pill tone={r.role === "founder" ? "gold" : "neutral"}>{ROLE_LABELS[r.role]}</Pill>
                        {r.suspended ? <Pill tone="ruby">Suspended</Pill> : null}
                        {r.user_id === staff.id ? <Pill tone="faint">You</Pill> : null}
                      </div>
                      <div className="truncate text-sm text-foam-muted">
                        @{r.username} · {r.email ?? "no email"}
                      </div>
                      <div className="text-xs text-foam-faint">
                        {r.granted_by ? `Given by @${r.granted_by}, ` : ""}
                        <When iso={r.granted_at} mode="date" />
                      </div>
                    </div>
                  </div>
                  <div className="flex flex-wrap gap-2">
                    <ActionDialog
                      action={setRole}
                      label="Change"
                      size="sm"
                      title={`Change ${r.display_name}'s role`}
                      hidden={{ user_id: r.user_id }}
                      disabled={lastFounder}
                      confirmLabel="Save"
                      confirmTone="primary"
                    >
                      <RoleSelect current={r.role} />
                    </ActionDialog>
                    <ActionDialog
                      action={setRole}
                      label="Take away"
                      size="sm"
                      tone="danger"
                      title={`Take away ${r.display_name}'s role?`}
                      description="They can no longer sign in to the portal. Founders and admins also lose Reports in the app."
                      hidden={{ user_id: r.user_id, role: "none" }}
                      disabled={lastFounder}
                      confirmLabel="Take away"
                    />
                  </div>
                  {lastFounder ? <p className="text-xs text-foam-faint sm:hidden">The last founder can&apos;t step down.</p> : null}
                </li>
              );
            })}
          </ul>
        )}
      </Card>

      <Card title="Give someone a role">
        <form className="mb-4 flex gap-2" role="search">
          <input name="q" defaultValue={q} placeholder="Username, name or email" className="field" minLength={2} aria-label="Search Splitsy users" />
          <button className="btn btn-secondary" type="submit">
            Search
          </button>
        </form>
        {q.length >= 2 && search?.error ? <ErrorNote message="Search failed. Try again." /> : null}
        {q.length >= 2 && !search?.error && results.length === 0 ? (
          <EmptyState title="No one found" body="They need a Splitsy account first: sign up in the app with their email." />
        ) : null}
        <ul className="divide-y divide-hairline">
          {results.map((u) => (
            <li key={u.id} className="flex items-center gap-3 py-3">
              <Avatar name={u.display_name} color={u.avatar_color} url={photos.get(u.avatar_path ?? "")} />
              <div className="min-w-0 flex-1">
                <div className="font-semibold">{u.display_name}</div>
                <div className="truncate text-sm text-foam-muted">
                  @{u.username} · {u.email ?? "no email"}
                </div>
              </div>
              <ActionDialog
                action={setRole}
                label="Give role"
                size="sm"
                title={`Give ${u.display_name} a role`}
                hidden={{ user_id: u.id }}
                disabled={u.suspended}
                confirmLabel="Give role"
                confirmTone="primary"
              >
                <RoleSelect current={null} />
              </ActionDialog>
            </li>
          ))}
        </ul>
      </Card>
    </>
  );
}
