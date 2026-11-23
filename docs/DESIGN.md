# Splitsy: Design system

## Direction

**"A perfectly poured pint at night."**
- Deep, warm blacks.
- Cream as the main light color.
- One warm gold accent, used sparingly for wins and perfection.

The app should feel calm, premium and a bit playful, never like a loud drinking game.

**Rules of thumb:**
- **Native first.** Use standard SwiftUI components (`TabView`, `NavigationStack`, toolbars, sheets, `Menu`, `Form` where it fits). On iOS 26 they get the Liquid Glass look for free. Don't rebuild what the system already gives you.
- **Use `.glassEffect()` sparingly**, only on floating controls over the map or camera (recenter button, bar chip, shutter area).
- **Dark mode only** for the MVP: set `.preferredColorScheme(.dark)` at the root.
- **One accent.** Gold means "achievement". Don't use it for ordinary buttons.
- **Content over chrome.** Photos of pints and scores are the hero. Keep surfaces quiet.

## Color tokens

Define these in `DesignSystem/Colors.swift` as `Color` extensions, backed by an asset catalog or hex values. Never hardcode hex in views.

| Token | Hex | Use |
|---|---|---|
| `stout` | `#0E0C0A` | App background |
| `surface` | `#1A1714` | Cards, list rows |
| `surfaceRaised` | `#24201C` | Sheets, elevated cards, input fields |
| `hairline` | `#FFFFFF` at 8% | 1 px borders and dividers |
| `foam` | `#F3E9D7` | Primary text, primary button fill |
| `foamMuted` | `#A89F92` | Secondary text, icons |
| `foamFaint` | `#6E665C` | Tertiary text, disabled |
| `gold` | `#C9A24B` | Perfect split, winner, podium #1, target line |
| `goldGlow` | `#E8C877` | Highlights in gold gradients and shimmer |
| `ruby` | `#C8553D` | Destructive actions, errors |
| `moss` | `#7FA06A` | "Going" RSVP, success states |
| `scanFrame` | `#5FBF76` | Scanner only: corner brackets around the pint while analysing; the glass outline and level once the phone is upright |
| `scanLine` | `#B6F2A4` | Scanner only: the sweeping scan line |

**Tier colors:**

| Tier | Color |
|---|---|
| perfect | `gold` with shimmer |
| excellent | `foam` |
| good | `#D6C7A8` |
| decent | `foamMuted` |
| miss | `foamFaint` |

**Avatar palette** (8 presets, muted so they sit well on stout): `#B5654A`, `#C9A24B`, `#7FA06A`, `#5F8A8B`, `#6C7BB5`, `#9A6FB0`, `#B56A86`, `#8C7B6B`.

Check contrast: body text on `surface` must reach WCAG AA (4.5:1). `foam` and `foamMuted` on `stout` and `surface` should pass, but verify `foamFaint` before using it for anything readable.

## Typography

System fonts only. No licensing hassle.

| Style | Font | Use |
|---|---|---|
| `display` | New York (`.serif`), 34, bold | Big screen titles, celebration headlines |
| `title` | New York, 22, semibold | Section titles, card titles |
| `headline` | SF Pro, 17, semibold | Row titles, buttons |
| `body` | SF Pro, 17, regular | Body |
| `callout` | SF Pro, 15, regular | Secondary info |
| `caption` | SF Pro, 12, medium, tracking +0.3 | Labels, badges, timestamps |
| `scoreHuge` | SF Pro Rounded, 96, black, `.monospacedDigit()` | Scan result score |
| `scoreSmall` | SF Pro Rounded, 17, bold, `.monospacedDigit()` | Badges, leaderboard numbers |

- All styles must support **Dynamic Type**: use `.font(.system(.title, design: .serif, weight: ...))`-style APIs.
- Numbers that change (scores, countdowns) always use `.monospacedDigit()` and `.contentTransition(.numericText())`.

## Spacing, shape and layout

- **Spacing scale** (4 pt grid): 4, 8, 12, 16, 24, 32, 48.
- **Screen side padding**: 16 pt.
- **Corner radii** (always `.continuous`):

  | Element | Radius |
  |---|---|
  | Chips | 12 |
  | Cards | 20 |
  | Big hero cards and photos | 28 |

- **Cards:** `surface` fill, `hairline` 1 px stroke. No drop shadows on dark backgrounds; use a raised fill instead.
- **Touch targets:** at least 44 × 44 pt.

## Components

Build these in `DesignSystem/Components/`, each with a preview. Also add a **Component Gallery** screen, reachable from the DEBUG settings.

| Component | Description |
|---|---|
| `PrimaryButton` | `foam` fill, `stout` text, full width, 52 pt high, radius 16. Press: scale 0.97 with a light haptic. Has loading and disabled states. |
| `SecondaryButton` | `surfaceRaised` fill, `foam` text. |
| `DestructiveButton` | Text-only `ruby`, or a filled variant for confirmations. |
| `Card` | Container with the standard padding, fill and stroke. |
| `Avatar` | Circle with initials on the avatar color. Sizes 24, 32, 44, 72. Optional gold ring for winners. |
| `AvatarStack` | Overlapping avatars with a "+3" overflow. |
| `ScoreBadge` | Rounded score pill colored by tier. A perfect score gets a subtle animated gold shimmer, unless Reduce Motion is on. |
| `TierLabel` | Text label for a tier. |
| `NoGBadge` | Small outlined chip reading "No-G". |
| `Chip` | Selectable or tappable pill (bar chip, map status chips). |
| `FiltersButton` | The map's labelled Filters pill; glass when no filters are on, filled foam with a count badge when some are. Opens `MapFiltersSheet`. |
| `CountdownText` | Live countdown (`TimelineView`) with the numeric text transition. |
| `EmptyState` | SF Symbol, title, one line of body text, optional action button. |
| `SkeletonBlock` | Shimmer placeholder used while loading. |
| `busyOverlay(_:label:)` | Feedback round 4. A glass pill with a spinner and what's happening ("Leaving crew…"), over a light dim that blocks taps, for actions started from a menu or confirmation dialog where no button can spin. Shows after 150 ms so instant actions don't flash it. |
| `ErrorBanner` retry | With an async retry, "Retry" turns into a spinner until the retry finishes. |
| `PouringPint` | The launch pour without the stream, played once on appear (log in hero). |
| `ErrorBanner` | Inline error with a Retry button. |
| `ScanPhotoOverlay` | Draws the target line (gold, dashed) and the measured line (cream, solid) on a photo, from normalized coordinates. Optional debug mode draws every measurement. |
| `PintLoader` | The "analysing" animation: the photo dims around the pint, `scanFrame` corner brackets snap onto the glass (located on-device with Vision, centred fallback), and a `scanLine` line sweeps up and down between them, with rotating copy. Behind every photo phase the screen shows a blurred, darkened copy of the photo instead of black. |

**Icons:** SF Symbols only. Use the `hierarchical` rendering mode by default.

## Motion

Define motion tokens in `DesignSystem/Motion.swift`:

| Token | Value | Use |
|---|---|---|
| `quick` | `.snappy(duration: 0.25)` | Taps, toggles, chip changes |
| `standard` | `.smooth(duration: 0.35)` | Navigation-level changes, sheets content, list updates |
| `playful` | `.bouncy(duration: 0.5)` | Rewards: tier badge, podium, winner crown |

**Rules:**
- Animate state changes, not everything. Every animation should explain a change (something appeared, moved, or improved).
- Prefer system transitions: `.navigationTransition(.zoom(...))` from a scan thumbnail into scan detail, and from a bar card into the bar sheet where it fits.
- Lists: use `.animation(standard, value:)` on data changes, so rank changes visibly reorder.
- **Respect Reduce Motion.** Read `@Environment(\.accessibilityReduceMotion)` and replace motion with fades. Skip the shimmer; the analysing scan line pulses in place instead of sweeping.

**Key moments:**

1. **Scan reveal**, about 1.8 s total, all tied to one state machine:
   1. Analysing: `PintLoader` loops.
   2. Result arrives: the overlay fades in, and the gold target line draws left to right (`trim`, 0.4 s).
   3. The cream measured line draws (0.4 s).
   4. The score counts up from 0 (numeric text, about 0.6 s).
   5. The tier badge springs in (`playful`), with haptic `.success` (or `.impact(.heavy)` twice for a perfect score).
   6. For a perfect score: a gold shimmer sweep across the badge and a brief foam-burst particle effect.
2. **Leaderboard update**: rows reorder with `standard`. A user who moves up gets a short gold pulse on their row.
3. **Competition winner**: full-screen celebration. Crown drops in (`playful`), the avatar gets a gold ring, a foam particle burst, and the prize text. Tap to dismiss.
4. **RSVP**: the button morphs between states (`quick`), the avatar slides into or out of the stack, with a light haptic.
5. **Map**: the bar sheet uses detents; pins scale up slightly when selected.

**Haptics** (`.sensoryFeedback` modifier):

| Moment | Haptic |
|---|---|
| Shutter | `.impact(.medium)` |
| Result | `.success` (perfect: stronger pattern) |
| Rejection | `.warning` |
| RSVP | `.selection` |
| Errors | `.error` |

## Copy tone

- Short, warm, a bit cheeky, never pushy about drinking.
  - Good: "Not there yet. The line sits above the split."
  - Avoid: "Drink faster!", "Another round?"
- Use "crew" for a group in UI text where it reads naturally.
- Never use "Guinness" or show the harp or G artwork. Generic terms only: "stout", "pint", "the G".
  Exception since 23 Nov 2026 (Wouter): the scanner draws the letter G as its target (see CLAUDE.md).

## App icon

Wouter's artwork (12 Nov 2026): a photo-real stout pint in a tulip glass on near-black with a warm glow, a domed cream head, condensation on the glass, and a thin gold line where the cream meets the stout. No letters, no logos, no harp.
- The source is `ios/GSPOT/Tools/AppIconSource.png`. `ios/GSPOT/Tools/prepare-app-icon.swift` crops off its baked-in rounded corners (iOS rounds icons itself) and writes the default, dark (the same image) and tinted (grayscale) icons, plus `AppMark`, the icon shown inside the app (About screen, rounded like the home-screen icon).
- Anywhere the app or its pages show "the Splitsy icon" (About, the website, the store), use this artwork. `PintMark` stays the drawn, animated pint for the loading pour and the welcome page, where it explains the split.

## Loading screen

**Sign out (feedback round 4):** `SignOutCurtain` fills the screen like a pint, a tan surge rising under a cream head that runs off the top (0.8 s), settles to dark stout with a light haptic, shows "Cheers." and fades away (0.5 s) to the log in screen, where `PouringPint` pours. Reduce Motion: a plain fade to stout with the same words.

The system launch screen shows the empty glass (`LaunchMark`, from the same script). `LaunchView` then pours the pint in about 1.7 s: a stream of stout falls in, the level rises as a tan surge with sinking bubbles, the stout darkens from the bottom up under a forming cream head, the gold line draws out from the middle, and the "Splitsy" wordmark rises in. The screen stays up until the pour is done and the session is known; a spinner appears only if loading takes longer. Reduce Motion shows the settled pint and fades the wordmark in.
