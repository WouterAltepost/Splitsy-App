# Phase 06: Events and RSVP

## Goal

Anyone in a crew can propose a night out, and members accept or decline. Going users get a local reminder.

## Read first

- `docs/SPEC.md` section 4.6.
- `docs/DESIGN.md` key moment 4.
- `docs/API.md`.

## Build

1. **`EventService`:**
   - create, edit, cancel
   - upcoming and past events for a group
   - RSVP upsert
   - RSVP list
2. **Create and edit event sheet:**
   - title (default "Pints")
   - location: a segmented choice between "Known bar" (picker from bars, nearest first) and "Other place" (free text)
   - date and time (graphical picker, defaulting to the next Friday at 20:00, but easy to change)
   - note
   - validation: the time must be in the future
3. **Event card** on the group screen:
   - date badge, title, place
   - `AvatarStack` of going members
   - counts: going, can't, no reply
   - Going / Can't buttons that morph on tap, with haptic
   - Cancelled events show a cancelled style
4. **Event detail:** full RSVP lists in three sections (Going, Can't, No reply). "Directions" if a bar is linked. Edit and Cancel for the creator.
5. **"Plan here" from the bar sheet** (phase 03): pick a group if there are several, then open the create sheet with the bar prefilled.
6. **Local notifications:**
   - request notification permission the first time the user taps Going, with a primer
   - schedule a reminder 1 hour before start ("Pints at <place> in 1 hour")
   - remove it on Can't, cancel or delete
   - reschedule if the event time is edited (check on app open and when events refresh)
7. **Realtime:** subscribe to `events` and `event_rsvps` for the open group.

## Acceptance (Wouter tests)

- [ ] On the iPhone, create an event at a known bar for 70 minutes from now. On the Simulator, the event appears live. Tap Going, and the avatar appears on the iPhone live.
- [ ] Toggle Going and Can't a few times: smooth morphing, and counts stay correct.
- [ ] The reminder notification fires about 1 hour before (or test with an event 61 minutes ahead).
- [ ] The creator edits the time: the reminder moves. Cancelling the event: the reminder is removed and the card shows cancelled.
- [ ] "Plan here" from a bar sheet works.

## Out of scope

Push notifications, calendar export (nice later idea).
