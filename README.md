# ShopTimeBid for iPhone

A native SwiftUI iPhone app for [shoptimebid.com](https://shoptimebid.com/about): browse live listings, search, watch an item's offer clock, get a reminder before it ends, and place timed offers. It talks to the site's public JSON API (`/api/search`, `/api/item/{id}/auction`, `/api/item/{id}/bid`, `/api/auth/*`, `/api/me`).

## What's in the box

| Path | What it is |
|---|---|
| `ShopTimeBid.xcodeproj` | Ready-to-open Xcode project (generated from `project.yml` by XcodeGen) |
| `App/Sources` | SwiftUI app: Discover, Search, Item + live auction, Offer sheet, Watchlist, Account |
| `App/Resources` | App icon, accent color, privacy manifest (`PrivacyInfo.xcprivacy`) |
| `Packages/ShopTimeBidKit` | Networking, models, auction-state parsing, bid validation, watchlist, deep links (pure Swift, unit tested) |
| `UITests` | End-to-end UI tests against a built-in offline mock API |
| `Config/Shared.xcconfig` | Team ID, bundle ID, version: **fill in before archiving** |
| `AppStore/` | Submission checklist, listing copy, privacy policy draft, review notes |
| `.github/workflows/ios.yml` | CI: Linux unit tests + macOS simulator build and UI tests |

## Native features (App Store guideline 4.2)

- Native SwiftUI browsing, search with suggestions, recent searches, sort and markdown filter
- Live countdown with per-second updates, haptics, urgency state and VoiceOver phrasing
- Native offer flow with validation, quick-pick amounts and confirmation
- On-device Watchlist with live countdowns, swipe to delete
- Local notifications 5 minutes before an offer clock ends (no server needed)
- Share sheet, context menus, deep links (`shoptimebid://item/<id>`, and `https://shoptimebid.com/...` once Associated Domains is set up)
- Keychain-stored sign-in, Dynamic Type, dark mode, accessibility identifiers and labels

## Run it (on a Mac)

1. Install Xcode 16 or newer from the Mac App Store.
2. Open `ShopTimeBid.xcodeproj`, pick an iPhone simulator, press **Run**.
3. To try it without the network, edit the scheme > Run > Arguments and add `-UITestMockAPI`.

## Test it

```bash
# Logic package (any Mac or Linux with Swift 5.10+)
swift test --package-path Packages/ShopTimeBidKit

# App build + unit + UI tests on the newest iPhone simulator
scripts/test-ios.sh
```

If you change `project.yml`, regenerate the project with `brew install xcodegen && xcodegen`.

See `AppStore/APP_STORE_SUBMISSION.md` for the release steps.
