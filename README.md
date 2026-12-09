# TamaLarp

TamaLarp is a macOS app for Tamagotchi Meets/On workflows. It combines item transfer, character composition, a pixel editor, and custom-character creation in one app.

## Features

- **Catalogue** — browse items and send items or Gotchi Points over Bluetooth.
- **Marriage** — compose a character from body, face, head, and back parts; read a visitor profile; send a character or return the visitor.
- **Studio** — create and edit wallpapers, food, and items, then compile device-ready `.txt` files.
- **Custom Character** — build a 51-pose character from a template sheet and export the 13-file character set used by MyMeets.
- **Library** — browse the bundled item and character assets.
- **Pixel editor** — draw, fill, erase, pick colors, move and transform layers, zoom and pan the canvas, and undo or redo edits.
- **BLE diagnostics** — timestamped logs and a save-log action in the Bluetooth panel.
![Uploading Screenshot 2026-12-09 at 21.25.50.png…]()
<img width="1097" height="750" alt="Screenshot 2026-12-09 at 21 25 26" src="https://github.com/user-attachments/assets/8ad3fbe1-ddf0-404b-9915-ecdc5ddcd6b2" />
<img width="1096" height="740" alt="Screenshot 2026-12-09 at 21 22 33" src="https://github.com/user-attachments/assets/b5df1e62-4f12-477c-9433-57b39e615fdc" />
<img width="1129" height="739" alt="image" src="https://github.com/user-attachments/assets/2c179dba-a7d7-48e2-b4c8-411344618b9e" />

## Build on macOS

Requirements: macOS 13 or later and Swift 5.9 or later from Xcode or the Command Line Tools.

```sh
xcode-select --install
chmod +x build_and_package.sh
./build_and_package.sh
```

The script builds a release binary, assembles `dist/TamaLarp.app`, signs it ad hoc, and creates `dist/TamaLarp.dmg`. The app bundle identifier is `local.mymeets.mac`.

To install the packaged app, open the DMG and drag TamaLarp to Applications. Because the app is ad-hoc signed rather than Developer ID signed, macOS may require Control-click → **Open** on first launch. Allow Bluetooth access when macOS prompts.

## Bluetooth connection

The app scans for the BLE device named `TMGC_meets` and uses service `FFF0`, notify characteristic `FFF1`, and write characteristic `FFF2`. Writes use 20-byte chunks with Write With Response. App packets are framed with `F0 8D` and `F0 CD`.

The BLE implementation is in `Sources/MyMeetsMac/BLEKit/`. A physical Meets/On device is needed to verify end-to-end behavior.

### Known Visit issue

The current Visit flow is not fully verified. Captured logs show that the app can receive the 512-byte visitor profile, but the next Visit phase may time out before a response buffer arrives. In the comparison log, Send Back later received a complete 260-byte response. See [`VISIT_BLE_ISSUE.md`](VISIT_BLE_ISSUE.md) for the sanitized trace and review questions. This behavior remains unresolved in this release.

## Project background

The project reimplements MyMeets V2 and parts of Meets Studio for macOS, using reverse-engineered data formats and observed BLE behavior. Some features were informed by:

- [Weddingotchi](https://weddingotchi.netlify.app/app/) — custom character templates, palette handling, slow-send timing, and Visit recovery concepts.
- [WebMeets](https://tamagotchicenter.com/webmeets) — image fitting and food-property controls.

## Character template and export

The Custom Character editor reads a 1216×256 PNG sheet containing 51 poses. It quantizes colors using the HexPalette approach, preserves control pixels and body-part anchors, and uses the app's table and offset data to generate 13 MyMeets-compatible files. Fixed Color is enabled by default, with an option to place the accessory in front of or behind the body.

Saved custom characters are stored under `~/Library/Application Support/MyMeetsMac/CustomCharacters/` and can be selected in the Marriage tab.

## Studio and image import

Studio supports image fitting modes (Contain, Cover, Fill, and None), optional smoothing, a background color, and pixel nudging before import. Imported colors are converted to RGB565, then reduced to the target palette when needed.

Food items support three frames, Meal/Snack destination, Hunger, and Happiness properties. Happiness is written to `EffectHappiness` when compiled.

## Visit and recovery behavior

Visit sessions are saved after a successful Visit and retained while a Marriage result is uncertain. The BLE panel provides recovery export/import and a manual “checked — not married” action. A saved session is cleared after Send Back succeeds.

## Current limitations

- The Visit follow-up transaction still needs protocol review and real-device verification; see `VISIT_BLE_ISSUE.md`.
- Some character preview composites may differ from Weddingotchi by one or two pixels on certain poses.
- The PixelEditor can hold up to 255 colors; some output formats have lower palette limits that are checked during export.
- The mapping between device sex bytes and the original UI's Male/Female labels has not been independently confirmed.
- Wallpaper preview uses a bundled character substitute because the original editor's Mametchi preview asset is not included.
- Some BLE fields and the meaning of the static security block remain unknown and are preserved as observed.

## Source layout

```text
Package.swift                  Swift Package manifest (macOS 13)
build_and_package.sh           Build and package the macOS app
Sources/MyMeetsMac/
  TamagoKit/                   TAMAGO data, strings, images, and files
  BLEKit/                      BLE manager, packets, and transfer flows
  CharacterKit/                Character data, DNA, rendering, palette, and ZIP export
  App/                         SwiftUI app and the shared pixel editor
  Resources/Assets/            Bundled character and item assets
  Resources/Template/          Character-part text files and the 51-pose template sheet
```

## Full source package

The complete project source and bundled item/character resources are available in [`TamaLarp-Source.zip`](TamaLarp-Source.zip). The archive excludes local build caches, generated app bundles, and game ROM files.
