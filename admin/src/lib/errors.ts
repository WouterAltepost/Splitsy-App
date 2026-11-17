// Plain-language copy for the stable error messages the RPCs raise.
const COPY: Record<string, string> = {
  not_allowed: "Your role can't do this.",
  not_found: "That's gone. It may have been changed or removed already.",
  already_handled: "Someone already handled this report.",
  last_founder: "You can't remove the last founder. Make someone else a founder first.",
  invalid_role: "That role doesn't exist.",
  target_suspended: "That account is suspended. Lift the suspension first.",
  invalid_action: "That isn't a valid decision.",
  invalid_filter: "That filter isn't valid.",
  reason_required: "Add a short reason. It goes in the log.",
  invalid_score: "A score is a whole number from 0 to 100.",
  not_scored: "Only scored splits have a score to change.",
  invalid_days: "Pick 1, 7 or 30 days, or a permanent ban.",
  cannot_target_self: "You can't do that to your own account.",
  staff_target: "Take this person's portal role away first.",
  same_bar: "Pick two different bars.",
  invalid_bar: "Check the bar's details: a name, and a pin on the map.",
  invalid_cap: "Caps are a number of 0 or more, within the safe maximum.",
  osm_ref_taken: "That OpenStreetMap place is already a bar in Splitsy.",
  pending_bar: "That bar is still a suggestion. Approve or reject it first.",
  confirm_delete: "Type DELETE to confirm.",
  delete_failed: "Couldn't delete the account. Nothing was signed out; try again.",
  storage_failed: "Couldn't delete their photos, so the account was kept. Try again.",
  photo_missing: "Pick a photo first.",
  photo_too_big: "That photo is over 5 MB. Use a smaller one.",
  photo_type: "Use a JPEG, PNG or WebP photo.",
  photo_upload_failed: "The upload failed. Try again.",
  invalid_range: "Pick a start date before the end date, at most 400 days apart.",
  invalid_request: "Something in that request was off. Refresh and try again.",
};

export function messageFor(error: unknown): string {
  const code =
    typeof error === "object" && error !== null && "message" in error ? String((error as { message: unknown }).message) : String(error);
  return COPY[code] ?? "Something went wrong. Try again.";
}

export function errorCode(error: unknown): string {
  return typeof error === "object" && error !== null && "message" in error ? String((error as { message: unknown }).message) : "";
}
