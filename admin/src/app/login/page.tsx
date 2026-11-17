import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { AppMark } from "@/components/AppMark";
import { getStaff } from "@/lib/auth";
import { LoginForm } from "./LoginForm";

export const metadata: Metadata = { title: "Sign in · Splitsy Portal" };

export default async function LoginPage() {
  if (await getStaff()) redirect("/");
  return (
    <main className="flex min-h-dvh items-center justify-center px-4 py-10">
      <div className="w-full max-w-sm">
        <div className="mb-8 flex flex-col items-center text-center">
          <div className="mb-5">
            <AppMark size={88} priority />
          </div>
          <h1 className="font-serif text-3xl font-bold tracking-tight">Splitsy Portal</h1>
          <p className="mt-2 text-sm text-foam-muted">For the founders, admins and managers.</p>
        </div>
        <div className="rounded-[24px] border border-hairline bg-surface p-6">
          <LoginForm />
        </div>
      </div>
    </main>
  );
}
