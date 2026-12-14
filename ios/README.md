# Pocket Ledger for iOS (native)

A SwiftUI app built with **[xtool](https://xtool.sh)** (no Mac or Xcode needed). It uses the same Supabase
project as the web app, so your cards, budgets and transactions are shared between both.

## What the native app adds

- Native iOS 17+ interface: tab bar, large titles, sheets, haptics, Dynamic Type, dark mode
- A Wallet-style card stack, an Apple Card-style spending summary, a budget ring and a Swift Charts daily chart
- An Apple Cash-style keypad for new expenses
- **Real notifications** when a purchase arrives (Apple Pay or bank alert email) and at 80% / 100% of a budget
  or card limit. Ledger checks when you open it and in the background (iOS decides how often).
- CSV import from the Files app and CSV export through the share sheet
- Your session is kept in the iOS Keychain

Purchases still arrive through the Shortcuts automation and the Gmail script (see `../integrations/gmail`),
so they're captured even when the app is closed.

## Project layout

```
ios/
  Package.swift            SwiftPM package (LedgerCore + PocketLedger)
  xtool.yml                bundle ID, Info.plist and icon for xtool
  Support/Info.plist       display name, background refresh
  Resources/AppIcon.png
  Sources/LedgerCore/      Foundation-only logic: money, merchant rules, card matching, CSV, Supabase client
  Sources/PocketLedger/    SwiftUI app
  Tests/LedgerCoreTests/   unit tests (run on Linux too)
```

## Build and install from WSL with xtool

One-time:

1. Finish xtool's own setup (`xtool setup`: Darwin SDK + Apple ID sign-in), and make sure your iPhone shows
   up in `xtool devices` (USB passthrough with usbipd, plus `usbmuxd`; see xtool's Linux/WSL install guide).
2. On the iPhone: **Settings → Privacy & Security → Developer Mode → On** (it restarts).

Each time:

```bash
cd ~/Budget-Tracker-Personal          # your clone of this repo
git pull
cd ios
xtool dev                             # builds, signs with your Apple ID, installs and launches on the iPhone
```

The first launch may say "Untrusted Developer": go to **Settings → General → VPN & Device Management**,
tap your Apple ID and **Trust**.

With a free Apple ID, apps signed this way expire after **7 days**. Run `xtool dev` again to refresh it; your
data is in Supabase, so nothing is lost. A paid Apple Developer account extends that to a year.

If the bundle ID `com.darshsoni.pocketledger` is already taken on your Apple ID, change `bundleID` in `xtool.yml`.

## Run the core tests (any Linux/macOS machine with Swift 6)

```bash
cd ios
LEDGER_CORE_ONLY=1 swift test
```

`LEDGER_CORE_ONLY=1` leaves out the SwiftUI target, which only builds against the iOS SDK.

## If the build fails

The SwiftUI code has been checked for syntax but could not be compiled against the iOS SDK where it was written.
If `xtool dev` reports errors, copy the error lines (file, line and message) and they can be fixed quickly.
