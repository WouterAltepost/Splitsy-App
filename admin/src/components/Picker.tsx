"use client";

import { useEffect, useRef, useState, useTransition } from "react";
import type { PickerOption } from "@/app/(portal)/pickers";

/**
 * Type to search (users, bars or crews), pick one; its id goes into the form as a hidden field. Clearing sends the
 * field empty (for optional ones, like a split's bar).
 */
export function Picker({
  name,
  label,
  search,
  placeholder = "Type to search",
  initial,
  required = false,
  clearable = false,
}: {
  name: string;
  label: string;
  search: (query: string) => Promise<PickerOption[]>;
  placeholder?: string;
  initial?: PickerOption | null;
  required?: boolean;
  clearable?: boolean;
}) {
  const [chosen, setChosen] = useState<PickerOption | null>(initial ?? null);
  const [query, setQuery] = useState("");
  const [results, setResults] = useState<PickerOption[]>([]);
  const [pending, startTransition] = useTransition();
  const latest = useRef("");

  useEffect(() => {
    const q = query.trim();
    if (q.length < 2) return;
    const handle = setTimeout(() => {
      latest.current = q;
      startTransition(async () => {
        const found = await search(q);
        if (latest.current === q) setResults(found);
      });
    }, 250);
    return () => clearTimeout(handle);
  }, [query, search]);

  return (
    <div className="block">
      <span className="label">{label}</span>
      <input type="hidden" name={name} value={chosen?.id ?? ""} />
      {chosen ? (
        <div className="flex items-center justify-between gap-2 rounded-[12px] border border-hairline-strong bg-raised px-3 py-2">
          <span className="min-w-0 text-sm">
            <span className="font-semibold">{chosen.label}</span>
            {chosen.sub ? <span className="block truncate text-xs text-foam-muted">{chosen.sub}</span> : null}
          </span>
          <button type="button" className="btn btn-ghost !min-h-[30px] !px-2 !text-xs" onClick={() => setChosen(null)}>
            {clearable ? "Clear" : "Change"}
          </button>
        </div>
      ) : (
        <>
          <input
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder={placeholder}
            className="field"
            required={required}
            aria-label={label}
            autoComplete="off"
          />
          {query.trim().length >= 2 ? (
            <ul className="mt-1 max-h-48 overflow-y-auto rounded-[12px] border border-hairline bg-raised text-sm">
              {pending && results.length === 0 ? <li className="px-3 py-2 text-foam-muted">Searching…</li> : null}
              {!pending && results.length === 0 ? <li className="px-3 py-2 text-foam-muted">Nothing found</li> : null}
              {results.map((r) => (
                <li key={r.id}>
                  <button
                    type="button"
                    className="block w-full px-3 py-2 text-left hover:bg-white/[0.04]"
                    onClick={() => {
                      setChosen(r);
                      setQuery("");
                      setResults([]);
                    }}
                  >
                    <span className="font-semibold">{r.label}</span>
                    {r.sub ? <span className="block truncate text-xs text-foam-muted">{r.sub}</span> : null}
                  </button>
                </li>
              ))}
            </ul>
          ) : null}
        </>
      )}
    </div>
  );
}
