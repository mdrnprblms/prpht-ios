# prpht iOS

SwiftUI port of the prpht betting-app demo (`../prpht/index.html`).

## Build (on a Mac)

Option A — XcodeGen (classic app project):

```bash
brew install xcodegen
cd prpht-ios
xcodegen generate          # produces prpht.xcodeproj
open prpht.xcodeproj       # Cmd+R on an iOS 17+ simulator
```

Option B — open the folder in Xcode 16 directly; `Package.swift` builds the
sources as a package target for quick syntax checking.

## Layout

- `prpht/prphtApp.swift` — entry point
- `prpht/Sources/`
  - `DemoData.swift` — generated from index.html: all 61 fixtures/markets,
    friends' bets, chat threads, sweepstakes. Do not edit by hand.
  - `AppState.swift` — feed builder, betslip, settlement simulation, group bets
  - `Theme.swift` — brand tokens (White Grape #A6BE47, blush/black bases)
  - `Appearance.swift` — System/Light/Dark override, persisted in UserDefaults
  - `Sportsbook.swift` — derives the full market board (double chance, BTTS,
    correct score, set betting, handicaps…) from each fixture's headline market
  - `BlobBackground.swift` — animated ambient noise wash (Canvas port of the JS blob field)
  - `FriendsDemo.swift` — extra friends' bets spread across the rest of the
    card (the generated feed piles onto five matches), merged newest-first
  - `AvatarAssets.swift` — dp-*.jpg loading with initials fallback
- `prpht/Views/`
  - `RootView.swift` — FOR YOU / BETSLIP / FIXTURES / FRIENDS as a cross-faded
    stack (no horizontal swipe) + bottom nav with centre (+), and the slip bar
  - `ForYouView.swift` — vertical snap feed, swipe cards, header (dropdown in
    the corner, centred logo), £1 → £x stake line and a Bet / Like / Share /
    History action rail (markets keep a £1 pill per runner instead)
  - `SportsbookView.swift` — the Betslip page: bookmaker board grouped
    sport → competition → match, expandable markets, collapsed slip bar
  - `BetslipView.swift` — the slip sheet: singles with 5p-grid stake sliders, acca block, settlement sim
  - `FixturesFriendsView.swift` — fixtures timeline clusters + friends split
    page (self-advancing bets carousel, message list, thread pane)
  - `Sheets.swift` — account sheet, PM history graph (seeded random walk, drag-scrub), chat threads with copyable bet bubbles
  - `GroupBetAndSweeps.swift` — new-group-bet sheet (slides up from bottom) and sweep details
- `prpht/Resources/` — avatars, logo, sport icons copied from the web project
- `project.yml` — XcodeGen spec

## Parity notes

- Page order matches the web app after the 3.2.18 reorder, but pages are
  switched by the nav bar only — the vertical drag on For You owns the gesture.
- The run-in map runs chronologically with the soonest kickoff at the foot,
  where the page opens. Each day with fixtures opens with a centred rule
  (weekday + date); week and month rollovers get heavier rules, the month one
  naming the month. Empty days draw nothing, so the node spacing stays even and
  the dates carry the gaps. Kickoff labels mix relative days with fixed dates from
  when the web demo was built, so `KickoffParser` re-anchors the fixed ones as a
  block (earliest = the day after tomorrow, spacing preserved). Every page that
  prints a kickoff goes through `KickoffParser.label`, so the map, the orbs and
  the sportsbook cards never disagree.
- The ambient field takes its colour from the card in view on For You (the
  fixture's `colorHex`, lifted in HSB so navies still read), easing between
  cards; the other pages each hold a fixed stop of the companion wash.
- The slip rides above the nav on the Betslip page only and opens as a sheet,
  mirroring the web demo's collapsed/expanded slip pair.
- Betslip page markets beyond each fixture's headline one are derived at
  runtime from its implied probabilities (see `Sportsbook.swift`); the generated
  `DemoData.swift` is left untouched.
- Group bet sheet slides from the bottom (iOS sheets do natively).
- Threads open as an in-page pane, not a sheet: RootView already owns a sheet on
  that branch and a second one silently never presents. The friends' bets
  carousel advances every 5s, restarting the countdown on any drag or tap.
- Odds ladder drift, fractional display, win-chance curve (`fair^0.88`, clamped 3%–92%), £1 flat acca stake, 5p stake grid all ported 1:1.
- Demo-only: balance £10, no real money anywhere.
