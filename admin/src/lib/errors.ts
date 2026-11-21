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
  invalid_email: "That doesn't look like an email address.",
  email_taken: "Another account already uses that email.",
  create_failed: "Couldn't create the account. Try again.",
  update_failed: "Couldn't change it. Try again.",
  invalid_username: "Usernames are 3 to 20 lower-case letters, digits or underscores.",
  username_taken: "That username is taken.",
  invalid_display_name: "A name is 1 to 40 characters.",
  invalid_avatar_color: "Pick one of the colours.",
  inappropriate_text: "The word filter caught that. Try other words.",
  invalid_message: "A message is 3 to 500 characters.",
  already_member: "They're already in that crew.",
  group_full: "That crew is full (20 members).",
  invalid_group_name: "A crew name is 1 to 30 characters.",
  invalid_emoji: "Pick an emoji.",
  invalid_prize: "A prize is at most 140 characters.",
  invalid_round_length: "Pick a round length.",
  invalid_round: "A round needs a title, a prize, and an end after its start.",
  round_overlap: "That overlaps another round of this crew. Rounds can't overlap.",
  invalid_plan: "Check the plan: a title, a time, and a bar or a place (not both).",
  starts_in_past: "A plan can't start in the past.",
  invalid_scan: "Check the split: a score from 0 to 100, a time that isn't in the future, a valid time zone.",
  photo_jpeg: "Splits are stored as JPEG: use a .jpg photo.",
  invalid_request: "Something in that request was off. Refresh and try again.",
  invalid_version: "A version looks like 1.2 or 1.2.3.",
  version_not_live: "That version isn't on the App Store yet. Everyone would be stuck with nothing to update to.",
  app_store_unreachable: "Couldn't check the App Store's version. Try again in a minute.",
};

export function messageFor(error: unknown): string {
  const code =
    typeof error === "object" && error !== null && "message" in error ? String((error as { message: unknown }).message) : String(error);
  return COPY[code] ?? "Something went wrong. Try again.";
}

export function errorCode(error: unknown): string {
  return typeof error === "object" && error !== null && "message" in error ? String((error as { message: unknown }).message) : "";
}
