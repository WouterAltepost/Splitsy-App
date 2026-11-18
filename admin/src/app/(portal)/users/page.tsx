import type { Metadata } from "next";
import Link from "next/link";
import { ActionDialog } from "@/components/ActionDialog";
import { Avatar, EmptyState, ErrorNote, PageHeader, Pager, Pill } from "@/components/ui";
import { When } from "@/components/When";
import { requireStaff } from "@/lib/auth";
import { firstParam, pageParam, plural } from "@/lib/format";
import { can, ROLE_LABELS, type Role } from "@/lib/permissions";
import { signedUrls } from "@/lib/photos";
import { service } from "@/lib/supabase/service";
import { createUser } from "./actions";
import { ColorField } from "./[id]/FounderTools";

export const metadata: Metadata = { title: "Users · Splitsy Portal" };

const PAGE_SIZE = 40;
const FILTERS = { all: "Everyone", banned: "Banned or suspended", reported: "Reported", strikes: "Has strikes", staff: "Portal roles" } as const;

interface Row {
  id: string;
  username: string;
  display_name: string;
  avatar_color: string;
  avatar_path: string | null;
  email: string | null;
  created_at: string;
  last_sign_in_at: string | null;
  banned_at: string | null;
  banned_until: string | null;
  suspended: boolean;
  role: Role | null;
  reports_received: number;
  open_reports: number;
  strikes: number;
  scan_count: number;
  total_count: number;
}

export default async function UsersPage({ searchParams }: PageProps<"/users">) {
  const staff = await requireStaff("view");
  const params = await searchParams;
  const q = firstParam(params.q);
  const filter = (firstParam(params.filter) || "all") as keyof typeof FILTERS;
  const page = pageParam(params.page);
  const deleted = firstParam(params.deleted) === "1";
  const { data, error } = await service().rpc("admin_search_users", {
    actor: staff.id,
    query: q,
    filter: filter in FILTERS ? filter : "all",
    max_rows: PAGE_SIZE,
    skip: (page - 1) * PAGE_SIZE,
  });
  const rows = (data ?? []) as Row[];
  const total = rows[0]?.total_count ?? 0;
  const photos = await signedUrls("avatars", rows.map((r) => r.avatar_path));
  const makeHref = (p: number) => {
    const s = new URLSearchParams();
    if (q) s.set("q", q);
    if (filter !== "all") s.set("filter", filter);
    if (p > 1) s.set("page", String(p));
    return `/users${s.size ? `?${s}` : ""}`;
  };

  return (
    <>
      <PageHeader
        title="Users"
        subtitle={total ? `${plural(total, "account")} match.` : "Every Splitsy account."}
        actions={
          can(staff.role, "manage") ? (
            <ActionDialog
              action={createUser}
              label="Create user"
              tone="primary"
              title="Create a Splitsy account"
              description="They sign in to the app with this email and the 6-digit code, then accept the terms. No password, no email is sent now."
              confirmLabel="Create account"
              confirmTone="primary"
            >
              <label className="block">
                <span className="label">Email</span>
                <input name="email" type="email" required className="field" />
              </label>
              <label className="block">
                <span className="label">Username</span>
                <input name="username" required pattern="[a-z0-9_]{3,20}" placeholder="lower case, 3–20 characters" className="field" />
              </label>
              <label className="block">
                <span className="label">Name</span>
                <input name="display_name" required maxLength={40} className="field" />
              </label>
              <ColorField value="#C9A24B" />
            </ActionDialog>
          ) : null
        }
      />
      {deleted ? <p className="mb-4 text-sm text-[#a6c493]">The account was deleted. It&apos;s in the log.</p> : null}
      <form className="mb-4 flex flex-col gap-2 sm:flex-row" role="search">
        <input name="q" defaultValue={q} placeholder="Username, name or email" className="field" aria-label="Search users" />
        <select name="filter" defaultValue={filter} className="field sm:max-w-56" aria-label="Filter">
          {Object.entries(FILTERS).map(([k, label]) => (
            <option key={k} value={k}>
              {label}
            </option>
          ))}
        </select>
        <button className="btn btn-secondary" type="submit">
          Search
        </button>
      </form>

      {error ? (
        <ErrorNote message="Couldn't load users. Refresh to try again." />
      ) : rows.length === 0 ? (
        <EmptyState title="No one matches" body="Try part of a username, a name or an email address." />
      ) : (
        <ul className="divide-y divide-hairline overflow-hidden rounded-[20px] border border-hairline bg-surface">
          {rows.map((r) => (
            <li key={r.id}>
              <Link href={`/users/${r.id}`} className="flex items-center gap-3 px-4 py-3 transition-colors hover:bg-white/[0.02]">
                <Avatar name={r.display_name} color={r.avatar_color} url={photos.get(r.avatar_path ?? "")} size={40} />
                <div className="min-w-0 flex-1">
                  <div className="flex flex-wrap items-center gap-1.5">
                    <span className="font-semibold">{r.display_name}</span>
                    <span className="text-sm text-foam-muted">@{r.username}</span>
                    {r.role ? <Pill tone={r.role === "founder" ? "gold" : "neutral"}>{ROLE_LABELS[r.role]}</Pill> : null}
                    {r.suspended ? <Pill tone="ruby">{r.banned_until ? "Suspended" : "Banned"}</Pill> : null}
                    {r.open_reports ? <Pill tone="ruby">{plural(r.open_reports, "open report")}</Pill> : null}
                    {r.strikes ? <Pill tone="faint">{plural(r.strikes, "strike")}</Pill> : null}
                  </div>
                  <div className="truncate text-sm text-foam-muted">{r.email ?? "no email"}</div>
                </div>
                <div className="hidden shrink-0 text-right text-sm text-foam-muted sm:block">
                  <div>{plural(r.scan_count, "split")}</div>
                  <div className="text-xs text-foam-faint">
                    Joined <When iso={r.created_at} mode="date" />
                  </div>
                </div>
              </Link>
            </li>
          ))}
        </ul>
      )}
      <Pager page={page} hasMore={page * PAGE_SIZE < total} makeHref={makeHref} />
    </>
  );
}
