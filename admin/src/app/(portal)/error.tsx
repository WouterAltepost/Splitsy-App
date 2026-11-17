"use client";

export default function PortalError({ reset }: { error: Error & { digest?: string }; reset: () => void }) {
  return (
    <div className="flex flex-col items-start gap-4 rounded-[20px] border border-hairline bg-surface p-6">
      <h1 className="font-serif text-2xl font-semibold">Something went wrong</h1>
      <p className="text-foam-muted">This page couldn&apos;t load. It may be a hiccup with the connection to Splitsy.</p>
      <button type="button" className="btn btn-primary" onClick={reset}>
        Try again
      </button>
    </div>
  );
}
