# Fold Deck

An unofficial iPhone Duo app, based on LibreCorsa, for playing [librecorsa.org](https://librecorsa.org) with the phone
half open like a small laptop: the game above the fold, analogue controls below it. It isn't made or approved by
LibreCorsa. The code is under the repository's licence ([AGPL-3.0-or-later](../LICENSE), with its
[additional terms](../ADDITIONAL-TERMS.md)).

| Position | What shows |
| :-- | :-- |
| Half open, fold running across | Game on top. Below: steering, pedals, gears and buttons in a drive; a direction pad, Select, Back, LB and RB in the menus |
| Open flat, held like a book, or closed | The game on the whole screen, with its own touch controls |
| A controller connected | The controller drives. Tap the note below the fold to use the deck instead |

## How it works

- **The game is the official site.** The web view opens librecorsa.org as a browser does. The app carries, copies and
  serves none of its files: the cars and circuits may only be played there ([AGENTS.md](../AGENTS.md)). The site's own
  service worker does the caching (`WKAppBoundDomains` lets it run).
- **The deck is a controller.** `Resources/deck-pad.js` adds one standard-mapping pad to `navigator.getGamepads()`, so the
  game's controller settings apply. The buttons follow its default layout (`GT_STYLE_BUTTONS`); another layout picked in
  the game's settings changes what they do.
- **The fold** comes from UIKit's `reservedRegions(kind: .division)` (iOS 27.1).
- **Driving or menu** is read from the page: `[data-touch-controls]`, `[data-nav-zone="rail"]`, `[aria-modal="true"]`. If a
  site update renames these, the deck shows the wrong set of controls and `deck-pad.js` needs the new names.

## Build

Needs Xcode 27.1 or later and `xcodegen`.

```sh
cd fold
echo 'DEVELOPMENT_TEAM = ABCDE12345' > Config/Local.xcconfig   # your team ID (gitignored)
xcodegen generate
xcodebuild -project FoldDeck.xcodeproj -scheme FoldDeck -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build -allowProvisioningUpdates build
xcrun devicectl device install app --device <UDID> build/Build/Products/Release-iphoneos/FoldDeck.app
node --test tests/
```
