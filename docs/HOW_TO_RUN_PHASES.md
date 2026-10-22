# How to run the phases (for Wouter)

1. Do the manual steps at the top of `docs/phases/00-setup.md`.
2. Open Claude Code in the repo root, the folder that contains `CLAUDE.md`.
3. **One phase per session.** Run `/clear` between phases, so each phase starts with a fresh context. Everything Claude Code needs is in the docs.
4. **Kickoff prompt** (change the phase file name each time):

   ```
   Read CLAUDE.md, docs/SPEC.md, docs/DESIGN.md and docs/phases/00-setup.md.
   Use plan mode: give me your plan for this phase only (files you'll create or change,
   anything unclear in the spec, anything I need to do manually). Wait for my OK, then build it,
   build with xcodebuild until it compiles cleanly, commit, and give me the phase report.
   ```

5. Test everything in the phase's **Acceptance** list on your iPhone before starting the next phase. If something is off, fix it in the same session (or a fresh one) before moving on.
6. If you change a decision (scoring, a feature, the name), **update `docs/SPEC.md` first**, then ask Claude Code to apply it. The docs stay the source of truth.

| Phase | What you get |
|---|---|
| 00 | Shell, design system, Supabase wired |
| 01 | Database, security, RPCs |
| 02 | Login and onboarding |
| 03 | Map and bars |
| 04 | Scan and scoring (the core; test it at a real bar) |
| 05 | Crews, competitions, leaderboard |
| 06 | Events and RSVP |
| 07 | Polish, account deletion, TestFlight prep |

**When to get the paid Apple Developer account:** before phase 05 if you want friends testing groups for real, and in any case before phase 07. You can build and test phases 00 to 06 on your own phone and in the Simulator without it, but free installs expire after 7 days.
