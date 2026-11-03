// bar-photos: every tunable value. Google Maps Platform gives a free number of calls per SKU per month; these caps
// stay under it, so the feature costs $0. When a cap is reached the app falls back to Apple's street view.

/** Place Photo calls per month (one per photo shown). Google's free allowance is about 1,000. */
export const MONTHLY_PHOTO_CAP = 900;

/** Place Details calls per month (one per bar sheet that shows the gallery, per app session). */
export const MONTHLY_DETAILS_CAP = 900;

/** Text Search calls per month, only to find a bar's place ID once. IDs-only searches are free, but stay capped. */
export const MONTHLY_SEARCH_CAP = 500;

/** Photos offered per bar. The app loads them one by one as you swipe. */
export const MAX_PHOTOS = 6;

/** Width the photos are fetched at, in pixels. */
export const PHOTO_MAX_WIDTH = 1200;

/** A Google result must be this close to our bar to count as the same place. */
export const MATCH_RADIUS_M = 150;
