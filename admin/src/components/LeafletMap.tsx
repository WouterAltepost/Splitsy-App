"use client";

import "leaflet/dist/leaflet.css";
import L from "leaflet";
import { useEffect } from "react";
import { MapContainer, Marker, TileLayer, useMap, useMapEvents } from "react-leaflet";

export interface Pin {
  lat: number;
  lng: number;
  label?: string;
  tone?: "gold" | "foam";
}

/** A drawn pin (no image files, so nothing breaks in the bundle). */
function icon(tone: "gold" | "foam" = "gold") {
  const fill = tone === "gold" ? "#c9a24b" : "#f3e9d7";
  return L.divIcon({
    className: "",
    iconSize: [26, 34],
    iconAnchor: [13, 33],
    html: `<svg width="26" height="34" viewBox="0 0 26 34" xmlns="http://www.w3.org/2000/svg"><path d="M13 33C13 33 2 20.5 2 12.5A11 11 0 0 1 24 12.5C24 20.5 13 33 13 33Z" fill="${fill}" stroke="#0e0c0a" stroke-width="2"/><circle cx="13" cy="12.5" r="4" fill="#0e0c0a"/></svg>`,
  });
}

function Recenter({ lat, lng }: { lat: number; lng: number }) {
  const map = useMap();
  useEffect(() => {
    map.setView([lat, lng], Math.max(map.getZoom(), 16));
  }, [lat, lng, map]);
  return null;
}

function Clicks({ onPick }: { onPick: (lat: number, lng: number) => void }) {
  useMapEvents({ click: (e) => onPick(e.latlng.lat, e.latlng.lng) });
  return null;
}

/** OpenStreetMap tiles with one draggable pin (editable) or a few fixed pins. */
export default function LeafletMap({
  center,
  pins,
  editable,
  onPick,
  zoom = 16,
}: {
  center: { lat: number; lng: number };
  pins: Pin[];
  editable?: boolean;
  onPick?: (lat: number, lng: number) => void;
  zoom?: number;
}) {
  return (
    <MapContainer center={[center.lat, center.lng]} zoom={zoom} scrollWheelZoom className="h-full w-full">
      <TileLayer
        attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors'
        url="https://tile.openstreetmap.org/{z}/{x}/{y}.png"
        maxZoom={19}
      />
      {editable && onPick ? <Clicks onPick={onPick} /> : null}
      {editable ? <Recenter lat={center.lat} lng={center.lng} /> : null}
      {pins.map((p, i) => (
        <Marker
          key={`${i}-${p.lat}-${p.lng}`}
          position={[p.lat, p.lng]}
          icon={icon(p.tone)}
          title={p.label}
          draggable={editable && i === 0}
          eventHandlers={
            editable && i === 0 && onPick
              ? {
                  dragend: (e) => {
                    const ll = (e.target as L.Marker).getLatLng();
                    onPick(ll.lat, ll.lng);
                  },
                }
              : undefined
          }
        />
      ))}
    </MapContainer>
  );
}
