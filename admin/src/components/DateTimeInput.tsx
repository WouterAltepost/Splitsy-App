"use client";

import { useState } from "react";

function toLocalInput(iso: string | null | undefined): string {
  if (!iso) return "";
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return "";
  const pad = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`;
}

/**
 * A date and time in the viewer's own time zone. The form gets `name` as an ISO timestamp (UTC), so the server never
 * has to guess the time zone.
 */
export function DateTimeInput({ name, label, value, required = false }: { name: string; label: string; value?: string | null; required?: boolean }) {
  const [local, setLocal] = useState(() => toLocalInput(value));
  const iso = local ? new Date(local).toISOString() : "";
  return (
    <label className="block">
      <span className="label">{label}</span>
      <input type="datetime-local" value={local} onChange={(e) => setLocal(e.target.value)} required={required} className="field" />
      <input type="hidden" name={name} value={iso} />
    </label>
  );
}
