import type { Metadata } from "next";
import Link from "next/link";
import { DateTimeInput } from "@/components/DateTimeInput";
import { Picker } from "@/components/Picker";
import { SaveForm } from "@/components/SaveForm";
import { Card, PageHeader } from "@/components/ui";
import { UUID } from "@/lib/actions";
import { requireStaff } from "@/lib/auth";
import { firstParam } from "@/lib/format";
import { service } from "@/lib/supabase/service";
import { findBars, findUsers } from "../../pickers";
import { createScan } from "../actions";

export const metadata: Metadata = { title: "Add a split · Splitsy Portal" };

export default async function NewScanPage({ searchParams }: PageProps<"/scans/new">) {
  await requireStaff("manage");
  const userId = firstParam((await searchParams).user);
  let initialUser = null;
  if (UUID.test(userId)) {
    const { data } = await service().from("profiles").select("id, username, display_name").eq("id", userId).maybeSingle();
    if (data) initialUser = { id: data.id as string, label: `@${data.username}`, sub: data.display_name as string };
  }

  return (
    <>
      <div className="mb-2 text-sm">
        <Link href="/scans" className="text-foam-muted hover:text-foam">
          ← Scans
        </Link>
      </div>
      <PageHeader
        title="Add a split by hand"
        subtitle="For a split the scanner couldn't take. It counts like a scored split (in rounds; for bar crowns when it's at the bar) and is marked “manual (founder)”."
      />
      <Card className="max-w-2xl">
        <SaveForm action={createScan} submitLabel="Add split">
          <Picker name="user_id" label="Whose split" search={findUsers} initial={initialUser} placeholder="Username, name or email" required />
          <Picker name="bar_id" label="Bar (optional)" search={findBars} placeholder="Bar name or address" clearable />
          <div className="grid gap-3 sm:grid-cols-2">
            <label className="block">
              <span className="label">Score (0 to 100)</span>
              <input name="score" type="number" min={0} max={100} step={1} required className="field" />
            </label>
            <DateTimeInput name="taken_at" label="When (your time)" />
          </div>
          <label className="block">
            <span className="label">Their time zone (for the night it counts on)</span>
            <input name="timezone" defaultValue="Europe/Amsterdam" required className="field" />
          </label>
          <label className="flex items-center gap-2 text-sm">
            <input type="checkbox" name="at_bar" defaultChecked className="accent-[#f3e9d7]" /> At the bar (counts for bar crowns)
          </label>
          <label className="block">
            <span className="label">Photo (JPEG, up to 5 MB)</span>
            <input
              type="file"
              name="photo"
              accept="image/jpeg"
              required
              className="block w-full text-sm text-foam-muted file:mr-3 file:rounded-[12px] file:border-0 file:bg-raised file:px-3 file:py-2 file:text-foam"
            />
          </label>
          <label className="block">
            <span className="label">Reason</span>
            <input name="reason" required minLength={3} maxLength={1000} placeholder="Why it's added by hand. This goes in the log." className="field" />
          </label>
        </SaveForm>
      </Card>
    </>
  );
}
