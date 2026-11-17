import Link from "next/link";

export default function NotFound() {
  return (
    <main className="flex min-h-dvh flex-col items-center justify-center gap-3 px-4 text-center">
      <h1 className="font-serif text-3xl font-bold">Not here</h1>
      <p className="text-foam-muted">That page doesn&apos;t exist, or what it showed was removed.</p>
      <Link href="/" className="btn btn-secondary mt-2">
        Back to the overview
      </Link>
    </main>
  );
}
