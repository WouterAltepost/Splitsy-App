import Link from "next/link";
import { ActionDialog } from "@/components/ActionDialog";
import { Picker } from "@/components/Picker";
import { AVATAR_COLORS } from "@/lib/format";
import { findCrews } from "../../pickers";
import { addToCrew, changeEmail, sendNotice, updateProfile } from "../actions";

export function ColorField({ value }: { value: string }) {
  return (
    <fieldset>
      <legend className="label">Avatar colour</legend>
      <div className="flex flex-wrap gap-2">
        {AVATAR_COLORS.map(([hex, name]) => (
          <label key={hex} className="cursor-pointer" title={name}>
            <input type="radio" name="avatar_color" value={hex} defaultChecked={hex === value} className="peer sr-only" required />
            <span
              className="block h-8 w-8 rounded-full border-2 border-transparent peer-checked:border-foam peer-focus-visible:outline peer-focus-visible:outline-2"
              style={{ background: hex }}
            />
            <span className="sr-only">{name}</span>
          </label>
        ))}
      </div>
    </fieldset>
  );
}

/** Founders: change anything about this person. */
export function FounderTools({
  userId,
  username,
  displayName,
  avatarColor,
  hasPhoto,
  email,
}: {
  userId: string;
  username: string;
  displayName: string;
  avatarColor: string;
  hasPhoto: boolean;
  email: string | null;
}) {
  return (
    <section className="mb-4 flex flex-wrap items-center gap-2 rounded-[20px] border border-[rgb(201_162_75_/_0.25)] bg-surface p-3">
      <span className="mr-1 px-1 text-xs font-semibold uppercase tracking-wide text-gold-glow">Founder tools</span>
      <ActionDialog action={updateProfile} label="Edit profile" size="sm" title={`Edit ${displayName}'s profile`} hidden={{ user_id: userId }} confirmLabel="Save" confirmTone="primary">
        <label className="block">
          <span className="label">Username</span>
          <input name="username" defaultValue={username} required pattern="[a-z0-9_]{3,20}" className="field" />
        </label>
        <label className="block">
          <span className="label">Name</span>
          <input name="display_name" defaultValue={displayName} required maxLength={40} className="field" />
        </label>
        <ColorField value={avatarColor} />
        {hasPhoto ? (
          <label className="flex items-center gap-2 text-sm">
            <input type="checkbox" name="clear_avatar" className="accent-[#f3e9d7]" /> Remove the profile photo
          </label>
        ) : null}
      </ActionDialog>
      <ActionDialog
        action={changeEmail}
        label="Change email"
        size="sm"
        title="Change the sign-in email"
        description="They sign in to the app (and the portal) with the new address from now on. No email is sent."
        hidden={{ user_id: userId }}
        confirmLabel="Change email"
        confirmTone="primary"
      >
        <label className="block">
          <span className="label">New email</span>
          <input name="email" type="email" required defaultValue={email ?? ""} className="field" />
        </label>
      </ActionDialog>
      <ActionDialog
        action={sendNotice}
        label="Send a message"
        size="sm"
        title={`Message ${displayName}`}
        description="Shown once when they next open the app, like a warning."
        hidden={{ user_id: userId }}
        reason="none"
        confirmLabel="Send"
        confirmTone="primary"
      >
        <label className="block">
          <span className="label">Message</span>
          <textarea name="message" rows={4} required minLength={3} maxLength={500} className="field" />
        </label>
      </ActionDialog>
      <ActionDialog action={addToCrew} label="Add to a crew" size="sm" title={`Add ${displayName} to a crew`} hidden={{ user_id: userId }} confirmLabel="Add" confirmTone="primary">
        <Picker name="crew_id" label="Crew" search={findCrews} placeholder="Crew name, invite code or a member's @username" required />
      </ActionDialog>
      <Link href={`/scans/new?user=${userId}`} className="btn btn-secondary !min-h-[34px] !px-3 !text-[0.82rem]">
        Add a split
      </Link>
    </section>
  );
}
