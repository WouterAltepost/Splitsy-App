"use client";

import { useActionState, useState } from "react";
import { SaveForm } from "@/components/SaveForm";
import type { Place } from "@/lib/nominatim";
import { addBar, searchOsm, type SearchState } from "../actions";
import { BarFields, type BarValues } from "../BarFields";

const START: SearchState = { query: "", places: [], at: 0 };
/** Where a dropped pin starts: Amsterdam. */
const DEFAULT_CENTER = { lat: 52.3676, lng: 4.9041 };

function fromPlace(p: Place): BarValues {
  return {
    name: p.name,
    address: p.address,
    lat: p.lat,
    lng: p.lng,
    country: p.country,
    opening_hours: p.openingHours,
    serves_food: p.servesFood,
    has_live_music: null,
    osm_ref: p.osmRef,
  };
}

export function AddBar() {
  const [search, searchAction, searching] = useActionState(searchOsm, START);
  const [chosen, setChosen] = useState<{ key: string; values: BarValues } | null>(null);

  return (
    <div className="space-y-6">
      <section className="rounded-[20px] border border-hairline bg-surface p-4 sm:p-5">
        <h2 className="mb-1 font-serif text-lg font-semibold">1. Find it on OpenStreetMap, or drop a pin</h2>
        <p className="mb-3 text-sm text-foam-muted">
          Search by name and city (“Mulligans Amsterdam”). Each search is sent to OpenStreetMap once, at most one a second.
        </p>
        <form action={searchAction} className="flex gap-2" role="search">
          <input name="q" defaultValue={search.query} minLength={3} maxLength={200} required placeholder="Pub name and city" className="field" />
          <button type="submit" className="btn btn-secondary" disabled={searching}>
            {searching ? "Searching…" : "Search"}
          </button>
        </form>
        {search.error ? <p className="mt-2 text-sm text-[#efa08e]">{search.error}</p> : null}
        {search.at && !search.error && search.places.length === 0 ? <p className="mt-2 text-sm text-foam-muted">Nothing found. Try other words, or drop a pin.</p> : null}
        {search.places.length ? (
          <ul className="mt-3 divide-y divide-hairline">
            {search.places.map((p) => (
              <li key={`${p.osmRef}-${p.lat}`} className="flex items-center justify-between gap-3 py-2">
                <div className="min-w-0 text-sm">
                  <div className="font-semibold">{p.name}</div>
                  <div className="truncate text-foam-muted">
                    {p.address} {p.country ? `· ${p.country}` : ""} · {p.kind}
                  </div>
                </div>
                <button type="button" className="btn btn-secondary !min-h-[34px] !text-[0.82rem]" onClick={() => setChosen({ key: p.osmRef ?? `${p.lat},${p.lng}`, values: fromPlace(p) })}>
                  Use this
                </button>
              </li>
            ))}
          </ul>
        ) : null}
        <button
          type="button"
          className="btn btn-ghost mt-3"
          onClick={() =>
            setChosen({
              key: `pin-${Date.now()}`,
              values: { name: "", address: null, ...DEFAULT_CENTER, country: null, opening_hours: null, serves_food: null, has_live_music: null, osm_ref: null },
            })
          }
        >
          Drop a pin instead
        </button>
      </section>

      {chosen ? (
        <section className="rounded-[20px] border border-hairline bg-surface p-4 sm:p-5">
          <h2 className="mb-3 font-serif text-lg font-semibold">2. Check the details</h2>
          <SaveForm key={chosen.key} action={addBar} submitLabel="Add to the map" hidden={{ osm_ref: chosen.values.osm_ref ?? "" }}>
            <BarFields values={chosen.values} withExtras={false} />
            {chosen.values.osm_ref ? <p className="text-xs text-foam-muted">Linked to OpenStreetMap {chosen.values.osm_ref}, so the import won&apos;t add it twice.</p> : null}
            <label className="block max-w-xl">
              <span className="label">Note for the log (optional)</span>
              <input name="reason" maxLength={1000} className="field" placeholder="Where you heard about it" />
            </label>
          </SaveForm>
        </section>
      ) : null}
    </div>
  );
}
