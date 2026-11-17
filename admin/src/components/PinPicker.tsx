"use client";

import dynamic from "next/dynamic";
import { useState } from "react";
import type { Pin } from "./LeafletMap";

const LeafletMap = dynamic(() => import("./LeafletMap"), {
  ssr: false,
  loading: () => <div className="skeleton h-full w-full" />,
});

/**
 * A map with the bar's pin. Editable: click the map or drag the pin; the coordinates go into the form as hidden
 * `lat` and `lng` fields. Read-only: shows pins.
 */
export function PinPicker({
  lat,
  lng,
  editable = false,
  others = [],
  height = 300,
}: {
  lat: number;
  lng: number;
  editable?: boolean;
  others?: Pin[];
  height?: number;
}) {
  const [pos, setPos] = useState({ lat, lng });
  // A new starting point (say, a search result) moves the pin.
  const [start, setStart] = useState({ lat, lng });
  if (start.lat !== lat || start.lng !== lng) {
    setStart({ lat, lng });
    setPos({ lat, lng });
  }
  const round = (n: number) => Math.round(n * 1e6) / 1e6;

  return (
    <div>
      <div className="overflow-hidden rounded-[20px] border border-hairline" style={{ height }}>
        <LeafletMap
          center={pos}
          pins={[{ ...pos, tone: "gold" }, ...others.map((o) => ({ ...o, tone: "foam" as const }))]}
          editable={editable}
          onPick={(a, b) => setPos({ lat: round(a), lng: round(b) })}
        />
      </div>
      {editable ? (
        <>
          <input type="hidden" name="lat" value={pos.lat} />
          <input type="hidden" name="lng" value={pos.lng} />
          <p className="mt-2 text-xs text-foam-muted tabular-nums">
            Pin at {pos.lat.toFixed(6)}, {pos.lng.toFixed(6)}. Click the map or drag the pin to move it.
          </p>
        </>
      ) : null}
    </div>
  );
}
