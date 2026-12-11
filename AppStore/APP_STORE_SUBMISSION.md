# App Store submission checklist

Everything in the code is done. These steps need **your Mac, your Apple Developer account, or a decision only the site owner can make**.

## 0. Before anything: blockers to clear

- [ ] **You own shoptimebid.com, or have written permission from its owner** to publish an app under its name and logo. Apple rejects apps that use another company's brand or content without permission (guideline 5.2). The developer account name shown on the App Store should match the business.
- [ ] **Content rights.** Listings come from third-party merchants via the site. Be ready to tell App Review that the site is authorized to display them.
- [ ] **Account deletion (guideline 5.1.1(v)).** The app lets people sign in and create accounts, so it must let them delete their account. The app opens `AppConfig.accountDeletionURL` (currently `https://shoptimebid.com/account/delete`). Make that page exist on the website, or change the URL in `App/Sources/Support/AppConfig.swift`.
- [ ] **Privacy policy URL.** Host `PRIVACY_POLICY.md` (edit it first) at `https://shoptimebid.com/privacy`, or change `AppConfig.privacyPolicyURL`.
- [ ] **Terms and support.** Check `AppConfig.termsURL` and `AppConfig.supportEmail`.

## 1. Apple Developer account (developer.apple.com, $99/year)

- [ ] Enroll as an **Organization** if the site is a business (needs a D-U-N-S number), otherwise Individual.
- [ ] Note your **Team ID** (Membership page).
- [ ] Certificates, Identifiers & Profiles > Identifiers > **+** > App IDs > `com.shoptimebid.app` (or your own reverse-domain ID).

## 2. Configure the project (Mac)

- [ ] Edit `Config/Shared.xcconfig`: set `DEVELOPMENT_TEAM` and, if you changed it, `PRODUCT_BUNDLE_IDENTIFIER`.
- [ ] Open `ShopTimeBid.xcodeproj` in Xcode 16+, select the ShopTimeBid target > Signing & Capabilities, confirm "Automatically manage signing" shows no errors.
- [ ] Run `scripts/test-ios.sh` and confirm all tests pass.
- [ ] Run on a real iPhone (plug it in, select it, press Run). Check these against the **live** site, because they could not be exercised from the build machine:
  - Search returns listings with images.
  - Opening an item shows the offer clock and leading offer. If it shows "Couldn't load", the auction endpoint's response shape needs checking: the parser lives in `Packages/ShopTimeBidKit/Sources/ShopTimeBidKit/AuctionState.swift`.
  - Sign in with a real account, place a small offer, and confirm it appears on the website.
  - Create account (website flow inside the app) returns you signed in.
  - "Remind me" shows a notification (set the device clock or pick an item ending soon).

## 3. App Store Connect (appstoreconnect.apple.com)

- [ ] My Apps > **+** > New App: platform iOS, name "ShopTimeBid" (or "ShopTimeBid – Timed Offers" if taken), bundle ID from step 1, SKU `shoptimebid-ios`.
- [ ] Paste the listing text from `LISTING.md`.
- [ ] **App Privacy**: answer using the table in `LISTING.md`.
- [ ] **Age rating** questionnaire: all "None", unrestricted web access "No" (in-app Safari only opens merchant and site pages), gambling "No" (offers are free; there is no wagering). Expected rating 4+.
- [ ] **Screenshots**: 6.9" (1320×2868) and 6.5" (1284×2778) iPhone sizes are required. Run the app in the iPhone 16 Pro Max simulator with `-UITestMockAPI` for consistent content, or with live data, and press Cmd+S in the Simulator to save screenshots. Suggested screens: Discover, Search results, Item with countdown, Offer sheet, Watchlist with reminder.
- [ ] **App Review information**: create a demo account on the website and enter its email and password, and paste the review notes from `LISTING.md`.

## 4. Upload and submit

- [ ] In Xcode: choose "Any iOS Device (arm64)", then Product > **Archive**.
- [ ] Organizer > Distribute App > App Store Connect > Upload.
- [ ] Optional: TestFlight > add yourself as an internal tester and install on your phone.
- [ ] In App Store Connect, pick the build on the version page and **Submit for Review**. Review usually takes 1–3 days.

## 5. Optional, after launch

- Universal links (tapping shoptimebid.com links opens the app): add the Associated Domains capability (`applinks:shoptimebid.com`) and host `/.well-known/apple-app-site-association` on the site. The app already routes `/details?item=` and `/search?q=` links.
- Push notifications for "you've been outbid" need a server-side change on the site.
- iPad layout: the app runs on iPhone only (`TARGETED_DEVICE_FAMILY = 1`), which keeps screenshots and review simpler.
