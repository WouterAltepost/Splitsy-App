import type { Metadata } from "next";
import Link from "next/link";
import { PageHeader } from "@/components/ui";
import { requireStaff } from "@/lib/auth";
import { AddBar } from "./AddBar";

export const metadata: Metadata = { title: "Add a bar · Splitsy Portal" };

export default async function NewBarPage() {
  await requireStaff("edit_bars");
  return (
    <>
      <div className="mb-2 text-sm">
        <Link href="/bars" className="text-foam-muted hover:text-foam">
          ← Bars
        </Link>
      </div>
      <PageHeader title="Add a bar" subtitle="It goes on the map straight away, confirmed. Everyone sees it on their next map load." />
      <AddBar />
    </>
  );
}
