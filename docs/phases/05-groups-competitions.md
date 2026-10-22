# Phase 05: Groups, competitions and leaderboard

## Goal

Friends can form a crew, start a competition with a deadline and a prize, and watch a live leaderboard.

## Read first

- `docs/SPEC.md` sections 4.4, 4.5 and 5.5.
- `docs/DESIGN.md` key moments 2 and 3.
- `docs/API.md`.

## Build

1. **`GroupService`:** wraps these RPCs and queries:
   - create, join by code, leave, remove member, regenerate code
   - list my groups
   - group detail (members, recent splits)
2. **`CompetitionService`:**
   - create
   - edit (creator, before start)
   - delete (creator)
   - the active competition for a group
   - past competitions
   - `competition_standings`
3. **Realtime:** subscribe to `scans` inserts for group members and `group_members` changes while a group screen is open. Refetch standings and animate the changes. Unsubscribe on disappear.
4. **Groups tab:**
   - list of groups, each with emoji, name, member avatars, and active competition status with countdown
   - "Create group" and "Join with code" actions
   - empty state for a new user: "Start a crew or join one"
5. **Create group sheet:** name and emoji picker (a curated grid of about 24 emojis is fine).
6. **Join flows:**
   - **Code entry:** 6 boxes, auto-uppercase, paste support.
   - **`gspot://join/<code>`:** handles the deep link captured in phase 02 by showing a join confirmation sheet ("Join <emoji> <name>? 5 members").
   - **Pending code from onboarding:** joins it now.
7. **Invite:** share sheet with the text and link from SPEC section 4.4. The owner can regenerate the code in the group menu.
8. **Group detail screen** in the order from SPEC section 4.4. Recent splits use the scan detail from phase 04.
9. **Create competition sheet:**
   - title, prize, end presets and custom date
   - an advanced section for `top_n` and `min_nights`, with one-line explanations
   - validation
   - an error if one is already active
10. **Leaderboard view:**
    - animated podium for the top 3, then the list
    - your row highlighted
    - unqualified rows dimmed with "x/y nights"
    - countdown and prize card
    - tapping a member shows the scans that counted in this competition
11. **Ended state:**
    - the winner celebration (DESIGN.md moment 3), shown once per user per competition (store "seen" in `UserDefaults`)
    - the past competitions list
12. **Members:** a list with roles. The owner gets a swipe action to remove a member. Leave group sits in the menu, with a confirmation.

## Acceptance (Wouter tests)

For two accounts, use your iPhone and the Simulator with a second email address.

- [ ] Create a crew on the iPhone and share the code. Join on the Simulator by code, and also test `gspot://join/<code>` (Safari address bar on the Simulator).
- [ ] Start a competition ending in about 10 minutes with `min_nights = 1`. Scan on the iPhone. The Simulator leaderboard updates live, with animation.
- [ ] Unqualified members appear dimmed below qualified ones.
- [ ] After the end time, both devices show the winner celebration once, then the competition appears under Past.
- [ ] The owner removes the second account; it loses access immediately.
- [ ] RLS spot check: a user outside the group can't see its scans. Claude Code describes how to verify this.

## Out of scope

Events (phase 06). Push notifications.
