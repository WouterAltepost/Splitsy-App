"use client";

import Link from "next/link";
import { usePathname } from "next/navigation";
import { useState } from "react";
import { can, ROLE_LABELS, type Action, type Role } from "@/lib/permissions";
import { initials } from "@/lib/format";
import { signOut } from "@/app/login/actions";

interface Item {
  href: string;
  label: string;
  needs?: Action;
  badge?: number;
}

export interface NavProps {
  role: Role;
  displayName: string;
  username: string;
  avatarColor: string;
  counts: { reports: number; barTips: number };
}

function items(counts: NavProps["counts"]): Item[] {
  return [
    { href: "/", label: "Overview" },
    { href: "/moderation", label: "Moderation", badge: counts.reports },
    { href: "/users", label: "Users" },
    { href: "/crews", label: "Crews and rounds" },
    { href: "/scans", label: "Scans" },
    { href: "/bars", label: "Bars" },
    { href: "/bar-reports", label: "Bar reports and tips", badge: counts.barTips },
    { href: "/numbers", label: "Numbers" },
    { href: "/team", label: "Team", needs: "team" },
    { href: "/log", label: "Log" },
  ];
}

function isActive(pathname: string, href: string) {
  return href === "/" ? pathname === "/" : pathname === href || pathname.startsWith(`${href}/`);
}

function Wordmark() {
  return (
    <Link href="/" className="flex items-center gap-2.5 px-2">
      <svg aria-hidden width="26" height="30" viewBox="0 0 26 30">
        <path d="M3 2h20l-2.6 26H5.6z" fill="#0e0c0a" stroke="#f3e9d7" strokeWidth="1.6" strokeLinejoin="round" />
        <path d="M3.5 2.8h19l-.6 6H4.1z" fill="#f3e9d7" />
        <path d="M4.3 13.5h17.4" stroke="#c9a24b" strokeWidth="1.4" />
      </svg>
      <span className="font-serif text-xl font-bold tracking-tight text-foam">Splitsy</span>
      <span className="rounded-full border border-hairline px-2 py-0.5 text-[0.65rem] font-semibold uppercase tracking-wider text-foam-muted">
        Portal
      </span>
    </Link>
  );
}

function Links({ list, pathname, onNavigate }: { list: Item[]; pathname: string; onNavigate?: () => void }) {
  return (
    <ul className="flex flex-col gap-0.5">
      {list.map((item) => {
        const active = isActive(pathname, item.href);
        return (
          <li key={item.href}>
            <Link
              href={item.href}
              onClick={onNavigate}
              aria-current={active ? "page" : undefined}
              className={`flex items-center justify-between rounded-[12px] px-3 py-2 text-[0.92rem] transition-colors ${
                active ? "bg-raised font-semibold text-foam" : "text-foam-muted hover:bg-white/[0.03] hover:text-foam"
              }`}
            >
              {item.label}
              {item.badge ? (
                <span className="min-w-[1.4rem] rounded-full bg-foam px-1.5 text-center text-xs font-bold text-stout tabular-nums">
                  {item.badge}
                </span>
              ) : null}
            </Link>
          </li>
        );
      })}
    </ul>
  );
}

function UserChip({ role, displayName, username, avatarColor }: Omit<NavProps, "counts">) {
  return (
    <div className="flex items-center gap-3 rounded-[16px] border border-hairline bg-surface p-2.5">
      <span
        aria-hidden
        className="inline-flex h-9 w-9 shrink-0 items-center justify-center rounded-full text-sm font-semibold text-stout"
        style={{ background: avatarColor }}
      >
        {initials(displayName)}
      </span>
      <div className="min-w-0 flex-1">
        <div className="truncate text-sm font-semibold text-foam">{displayName}</div>
        <div className="truncate text-xs text-foam-muted">
          @{username} · <span className={role === "founder" ? "text-gold-glow" : ""}>{ROLE_LABELS[role]}</span>
        </div>
      </div>
      <form action={signOut}>
        <button type="submit" className="btn btn-ghost !min-h-[32px] !px-2 !text-xs" title="Sign out">
          Sign out
        </button>
      </form>
    </div>
  );
}

/** The side menu on desktop; a top bar with a menu sheet on a phone. */
export function Nav(props: NavProps) {
  const pathname = usePathname();
  const [open, setOpen] = useState(false);
  const list = items(props.counts).filter((i) => !i.needs || can(props.role, i.needs));

  return (
    <>
      <aside className="sticky top-0 hidden h-dvh w-64 shrink-0 flex-col gap-6 border-r border-hairline px-3 py-5 lg:flex">
        <Wordmark />
        <nav aria-label="Main" className="flex-1 overflow-y-auto">
          <Links list={list} pathname={pathname} />
        </nav>
        <UserChip {...props} />
      </aside>

      <div className="sticky top-0 z-30 flex items-center justify-between border-b border-hairline bg-stout/90 px-4 py-3 backdrop-blur lg:hidden">
        <Wordmark />
        <button
          type="button"
          className="btn btn-secondary !min-h-[38px]"
          aria-expanded={open}
          aria-controls="mobile-menu"
          onClick={() => setOpen((v) => !v)}
        >
          {open ? "Close" : "Menu"}
          {!open && props.counts.reports ? (
            <span className="rounded-full bg-foam px-1.5 text-xs font-bold text-stout">{props.counts.reports}</span>
          ) : null}
        </button>
      </div>
      {open ? (
        <div id="mobile-menu" className="fixed inset-x-0 bottom-0 top-[61px] z-20 flex flex-col gap-4 overflow-y-auto bg-stout px-4 py-4 lg:hidden">
          <nav aria-label="Main">
            <Links list={list} pathname={pathname} onNavigate={() => setOpen(false)} />
          </nav>
          <UserChip {...props} />
        </div>
      ) : null}
    </>
  );
}
