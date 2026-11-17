import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { getStaff } from "@/lib/auth";
import { LoginForm } from "./LoginForm";

export const metadata: Metadata = { title: "Sign in · Splitsy Portal" };

export default async function LoginPage() {
  if (await getStaff()) redirect("/");
  return (
    <main className="flex min-h-dvh items-center justify-center px-4 py-10">
      <div className="w-full max-w-sm">
        <div className="mb-8 flex flex-col items-center text-center">
          <svg aria-hidden width="52" height="62" viewBox="0 0 26 30" className="mb-4">
            <path d="M3 2h20l-2.6 26H5.6z" fill="#0e0c0a" stroke="#f3e9d7" strokeWidth="1.2" strokeLinejoin="round" />
            <path d="M3.5 2.8h19l-.6 6H4.1z" fill="#f3e9d7" />
            <path d="M4.3 13.5h17.4" stroke="#c9a24b" strokeWidth="1" />
          </svg>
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
