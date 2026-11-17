"use client";

import { useSyncExternalStore } from "react";

const subscribe = () => () => {};

/**
 * A timestamp in the viewer's own time zone (the database stores UTC). The server renders it in UTC with a "UTC"
 * marker; the browser shows local time once it runs.
 */
export function When({ iso, mode = "datetime" }: { iso: string | null | undefined; mode?: "datetime" | "date" | "relative" }) {
  const onClient = useSyncExternalStore(subscribe, () => true, () => false);
  if (!iso) return <span className="text-foam-faint">–</span>;
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return <span className="text-foam-faint">–</span>;
  const tz = onClient ? undefined : "UTC";
  const options: Intl.DateTimeFormatOptions =
    mode === "date"
      ? { day: "numeric", month: "short", year: "numeric", timeZone: tz }
      : { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", timeZone: tz };
  let text = new Intl.DateTimeFormat("en-GB", options).format(date);
  if (mode === "relative" && onClient) text = relative(date);
  return (
    <time dateTime={iso} title={date.toISOString()} className="tabular-nums">
      {text}
      {onClient || mode === "date" ? "" : " UTC"}
    </time>
  );
}

function relative(date: Date): string {
  const seconds = Math.round((Date.now() - date.getTime()) / 1000);
  const abs = Math.abs(seconds);
  const fmt = new Intl.RelativeTimeFormat("en-GB", { numeric: "auto" });
  if (abs < 60) return fmt.format(-seconds, "second");
  if (abs < 3600) return fmt.format(-Math.round(seconds / 60), "minute");
  if (abs < 86400) return fmt.format(-Math.round(seconds / 3600), "hour");
  if (abs < 86400 * 30) return fmt.format(-Math.round(seconds / 86400), "day");
  return new Intl.DateTimeFormat("en-GB", { day: "numeric", month: "short", year: "numeric" }).format(date);
}
