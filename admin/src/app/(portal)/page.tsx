import Link from "next/link";
import { ErrorNote, PageHeader, Stat } from "@/components/ui";
import { When } from "@/components/When";
import { requireStaff } from "@/lib/auth";
import { firstParam, plural } from "@/lib/format";
import { can, ROLE_LABELS } from "@/lib/permissions";
import { service } from "@/lib/supabase/service";

interface Overview {
  open_reports: number;
  oldest_report_at: string | null;
  oldest_report_hours: number | null;
  open_bar_reports: number;
  pending_suggestions: number;
  suspended_users: number;
  users: number;
  signups_7d: number;
  scans_7d: number;
}

export default async function OverviewPage({ searchParams }: PageProps<"/">) {
  const staff = await requireStaff("view");
  const denied = firstParam((await searchParams).denied) === "1";
  const { data, error } = await service().rpc("admin_overview", { actor: staff.id });
  const o = data as Overview | null;
  const hoursWaiting = Number(o?.oldest_report_hours ?? 0);

  return (
    <>
      <PageHeader
        title={`Hi ${staff.displayName.split(" ")[0]}`}
        subtitle={
          <>
            Signed in as <span className="text-foam">{ROLE_LABELS[staff.role]}</span>.{" "}
            {can(staff.role, "moderate") ? "Here's what's waiting." : "You can look at everything; changes are for founders and admins."}
          </>
        }
      />
      {denied ? (
        <div className="mb-4">
          <ErrorNote message="That page is for another role. Ask a founder if you need it." />
        </div>
      ) : null}
      {error || !o ? (
        <ErrorNote message="Couldn't load the overview. Refresh to try again." />
      ) : (
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
          <Stat
            label="Open reports"
            value={o.open_reports}
            tone={hoursWaiting > 20 ? "ruby" : undefined}
            hint={o.oldest_report_at ? <>Oldest <When iso={o.oldest_report_at} mode="relative" />. Apple expects 24 h.</> : "Nothing waiting."}
            href="/moderation"
          />
          <Stat
            label="Bar reports and tips"
            value={o.open_bar_reports + o.pending_suggestions}
            hint={`${plural(o.open_bar_reports, "reported bar")}, ${plural(o.pending_suggestions, "suggestion")}`}
            href="/bar-reports"
          />
          <Stat label="Users" value={o.users} hint={`${o.signups_7d} new this week`} href="/users" />
          <Stat label="Splits this week" value={o.scans_7d} hint="Scored splits, last 7 days" href="/scans" />
          <Stat label="Suspended" value={o.suspended_users} hint="Banned or suspended now" href="/users?filter=banned" />
        </div>
      )}
      <p className="mt-8 text-sm text-foam-faint">
        Every change in the portal is written to the <Link className="underline hover:text-foam" href="/log">log</Link>, with who did it and why.
      </p>
    </>
  );
}
