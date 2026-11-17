import { Nav } from "@/components/Nav";
import { requireStaff } from "@/lib/auth";
import { service } from "@/lib/supabase/service";

export default async function PortalLayout({ children }: LayoutProps<"/">) {
  const staff = await requireStaff("view");
  const { data } = await service().rpc("admin_overview", { actor: staff.id });
  const counts = {
    reports: Number(data?.open_reports ?? 0),
    barTips: Number(data?.open_bar_reports ?? 0) + Number(data?.pending_suggestions ?? 0),
  };
  return (
    <div className="lg:flex">
      <Nav
        role={staff.role}
        displayName={staff.displayName}
        username={staff.username}
        avatarColor={staff.avatarColor}
        counts={counts}
      />
      <main className="min-w-0 flex-1 px-4 pb-16 pt-6 sm:px-6 lg:px-10 lg:pt-10">
        <div className="mx-auto max-w-6xl">{children}</div>
      </main>
    </div>
  );
}
