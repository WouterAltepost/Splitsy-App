import Image from "next/image";
import Link from "next/link";
import type { ReactNode } from "react";
import { initials } from "@/lib/format";

export function PageHeader({ title, subtitle, actions }: { title: string; subtitle?: ReactNode; actions?: ReactNode }) {
  return (
    <header className="mb-6 flex flex-col gap-3 sm:flex-row sm:items-end sm:justify-between">
      <div className="min-w-0">
        <h1 className="font-serif text-[1.75rem] font-bold leading-tight tracking-tight text-foam sm:text-[2rem]">{title}</h1>
        {subtitle ? <p className="mt-1 text-[0.95rem] text-foam-muted">{subtitle}</p> : null}
      </div>
      {actions ? <div className="flex flex-wrap gap-2">{actions}</div> : null}
    </header>
  );
}

export function Card({ children, className = "", title, actions }: { children: ReactNode; className?: string; title?: string; actions?: ReactNode }) {
  return (
    <section className={`rounded-[20px] border border-hairline bg-surface p-4 sm:p-5 ${className}`}>
      {title || actions ? (
        <div className="mb-3 flex items-center justify-between gap-3">
          {title ? <h2 className="font-serif text-lg font-semibold text-foam">{title}</h2> : <span />}
          {actions}
        </div>
      ) : null}
      {children}
    </section>
  );
}

export function Stat({ label, value, hint, href, tone }: { label: string; value: ReactNode; hint?: ReactNode; href?: string; tone?: "gold" | "ruby" }) {
  const body = (
    <div className="h-full rounded-[20px] border border-hairline bg-surface p-4 transition-colors hover:border-hairline-strong">
      <div className="text-xs font-semibold uppercase tracking-wide text-foam-muted">{label}</div>
      <div
        className={`mt-1 font-[family-name:var(--font-rounded)] text-3xl font-bold tabular-nums ${
          tone === "gold" ? "text-gold" : tone === "ruby" ? "text-[#e7826c]" : "text-foam"
        }`}
      >
        {value}
      </div>
      {hint ? <div className="mt-1 text-sm text-foam-muted">{hint}</div> : null}
    </div>
  );
  return href ? (
    <Link href={href} className="block h-full focus-visible:outline-2 focus-visible:outline-foam">
      {body}
    </Link>
  ) : (
    body
  );
}

export function EmptyState({ title, body, action }: { title: string; body?: ReactNode; action?: ReactNode }) {
  return (
    <div className="flex flex-col items-center rounded-[20px] border border-dashed border-hairline-strong px-6 py-12 text-center">
      <svg aria-hidden width="40" height="40" viewBox="0 0 40 40" className="mb-3 text-foam-faint">
        <path d="M12 6h16l-2 28H14z" fill="none" stroke="currentColor" strokeWidth="2" strokeLinejoin="round" />
        <path d="M13 12h14" stroke="currentColor" strokeWidth="2" />
      </svg>
      <p className="font-serif text-lg font-semibold text-foam">{title}</p>
      {body ? <p className="mt-1 max-w-md text-sm text-foam-muted">{body}</p> : null}
      {action ? <div className="mt-4">{action}</div> : null}
    </div>
  );
}

export function ErrorNote({ message }: { message: string }) {
  return (
    <div role="alert" className="rounded-[14px] border border-[rgb(200_85_61_/_0.35)] bg-[rgb(200_85_61_/_0.1)] px-4 py-3 text-sm text-[#efa08e]">
      {message}
    </div>
  );
}

type PillTone = "neutral" | "gold" | "ruby" | "moss" | "faint";
const PILL_TONES: Record<PillTone, string> = {
  neutral: "bg-raised text-foam border-hairline",
  gold: "bg-[rgb(201_162_75_/_0.14)] text-gold-glow border-[rgb(201_162_75_/_0.35)]",
  ruby: "bg-[rgb(200_85_61_/_0.14)] text-[#ec8b75] border-[rgb(200_85_61_/_0.35)]",
  moss: "bg-[rgb(127_160_106_/_0.14)] text-[#a6c493] border-[rgb(127_160_106_/_0.35)]",
  faint: "bg-transparent text-foam-muted border-hairline",
};

export function Pill({ children, tone = "neutral" }: { children: ReactNode; tone?: PillTone }) {
  return (
    <span className={`inline-flex items-center gap-1 whitespace-nowrap rounded-full border px-2 py-0.5 text-xs font-medium ${PILL_TONES[tone]}`}>
      {children}
    </span>
  );
}

export function Avatar({ name, color, url, size = 36 }: { name: string; color?: string | null; url?: string | null; size?: number }) {
  if (url) {
    return (
      <Image
        src={url}
        alt=""
        width={size}
        height={size}
        unoptimized
        className="shrink-0 rounded-full object-cover"
        style={{ width: size, height: size }}
      />
    );
  }
  return (
    <span
      aria-hidden
      className="inline-flex shrink-0 items-center justify-center rounded-full font-semibold text-stout"
      style={{ width: size, height: size, background: color ?? "#8C7B6B", fontSize: Math.max(10, size * 0.36) }}
    >
      {initials(name)}
    </span>
  );
}

export function Photo({ url, alt, className = "", link = true }: { url: string | null | undefined; alt: string; className?: string; link?: boolean }) {
  if (!url) {
    return (
      <div className={`flex items-center justify-center rounded-[16px] bg-raised text-xs text-foam-faint ${className}`}>
        No photo
      </div>
    );
  }
  const image = <Image src={url} alt={alt} fill unoptimized sizes="400px" className="object-cover" />;
  if (!link) return <div className={`relative overflow-hidden rounded-[16px] bg-raised ${className}`}>{image}</div>;
  return (
    <a href={url} target="_blank" rel="noreferrer" className={`relative block overflow-hidden rounded-[16px] bg-raised ${className}`}>
      {image}
    </a>
  );
}

export function ScoreBadge({ score, tier }: { score: number | null; tier?: string | null }) {
  if (score === null || score === undefined) return <Pill tone="faint">–</Pill>;
  const style =
    tier === "perfect" || score === 100
      ? "bg-[rgb(201_162_75_/_0.18)] text-gold-glow border-[rgb(201_162_75_/_0.45)]"
      : tier === "excellent"
        ? "bg-raised text-foam border-hairline-strong"
        : tier === "good"
          ? "bg-raised text-tier-good border-hairline"
          : tier === "decent"
            ? "bg-raised text-foam-muted border-hairline"
            : "bg-raised text-foam-faint border-hairline";
  return (
    <span className={`inline-flex min-w-[2.6rem] justify-center rounded-full border px-2 py-0.5 font-[family-name:var(--font-rounded)] text-sm font-bold tabular-nums ${style}`}>
      {score}
    </span>
  );
}

export function Table({ head, children, empty }: { head: ReactNode; children: ReactNode; empty?: ReactNode }) {
  return (
    <div className="overflow-x-auto rounded-[20px] border border-hairline bg-surface">
      <table className="w-full min-w-[640px] text-left text-sm">
        <thead className="border-b border-hairline text-xs uppercase tracking-wide text-foam-muted">{head}</thead>
        <tbody className="divide-y divide-hairline">{children}</tbody>
      </table>
      {empty}
    </div>
  );
}

export function Pager({ page, hasMore, makeHref }: { page: number; hasMore: boolean; makeHref: (page: number) => string }) {
  if (page === 1 && !hasMore) return null;
  return (
    <nav className="mt-4 flex items-center justify-between text-sm" aria-label="Pages">
      {page > 1 ? (
        <Link className="btn btn-secondary" href={makeHref(page - 1)}>
          ← Newer
        </Link>
      ) : (
        <span />
      )}
      <span className="text-foam-muted">Page {page}</span>
      {hasMore ? (
        <Link className="btn btn-secondary" href={makeHref(page + 1)}>
          Older →
        </Link>
      ) : (
        <span />
      )}
    </nav>
  );
}

export function KeyValues({ rows }: { rows: [string, ReactNode][] }) {
  return (
    <dl className="grid grid-cols-[minmax(7rem,auto)_1fr] gap-x-4 gap-y-2 text-sm">
      {rows.map(([k, v]) => (
        <div key={k} className="contents">
          <dt className="text-foam-muted">{k}</dt>
          <dd className="min-w-0 break-words text-foam">{v ?? "–"}</dd>
        </div>
      ))}
    </dl>
  );
}

export function NotAllowedNote({ what }: { what: string }) {
  return <p className="text-sm text-foam-faint">Your role can see this, but can&apos;t {what}.</p>;
}
