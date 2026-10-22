# Phase 03: Map and bars

## Goal

The Map tab shows stout bars around the user. Users can open bar details and add new bars.

## Read first

- `docs/SPEC.md` section 4.2.
- `docs/DESIGN.md` (motion, the glass effect on floating controls).
- `docs/API.md`.

## Build

1. **`LocationService`**: a CoreLocation wrapper with:
   - authorization status
   - current location (async)
   - location updates while the map is visible
   - handling of denied permission, with an `EmptyState` linking to Settings
2. **`BarService`:**
   - `bars_in_bounds`
   - `nearest_bars`
   - `add_bar`
   - `bar_crew_highlights`
   - MapKit search for adding bars (`MKLocalSearch`, filtered to nightlife, restaurant and brewery points of interest)
3. **Map screen:**
   - SwiftUI `Map` with the user location and a recenter button (glass effect).
   - Load bars for the visible region when the camera settles, debounced.
   - Custom annotations for confirmed and unconfirmed bars. The selected pin scales up.
   - "+" button opens Add Bar.
4. **Bar detail sheet** (detents medium and large):
   - name, address, status badge
   - crew highlights (empty state if none)
   - "Directions" opens Apple Maps
   - "Plan here" is wired but shows a "coming in phase 06" placeholder for now
5. **Add Bar sheet:**
   - search field with live results (debounced) and distance shown
   - pick a result, `add_bar` inserts it, the sheet closes, the new pin animates in and gets selected
   - dedupe response handled: "Already on the map", then select the existing bar
6. **Loading, empty and error states** everywhere.

## Acceptance (Wouter tests on iPhone)

- [ ] The map opens on your location. Denying location shows a helpful empty state with a Settings link.
- [ ] Add 2 or 3 real Amsterdam bars via search. They appear as unconfirmed pins.
- [ ] Adding the same bar again says it's already on the map.
- [ ] Panning loads bars in the new area without stutter.
- [ ] Bar sheet: Directions opens Apple Maps.

## Out of scope

Scanning, confirming bars (that happens via scans in phase 04), event creation.
