# Peach App Store screenshots

Five English iPhone screenshots, 1320 × 2868, in Peach’s beige/brown/black palette and Helvetica Neue. They use actual SwiftUI views captured on the iPhone 17 Pro Max simulator with fictional in-memory meetings. No private recordings, remote inference, or microphone access was used.

## Deliverables

- `exports/Peach-App-Store-iPhone-English.zip`: final opaque RGB PNGs, in display order.
- `exports/iphone-6.9-en/`: individual final PNGs.
- `exports/peach-overview.jpg`: five-screen review strip.
- `exports/thumbnail-check.jpg`: 160px-wide thumbnail check.
- `exports/validation.json`: sizes and SHA-256 checksums.
- `public/screenshots/apple/iphone/en/`: original app captures.
- `app-store-screenshots.json`: editable copy, placements, and colors.

The 6.9-inch 1320 × 2868 size follows [Apple’s screenshot specifications](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/). This set contains iPhone artwork only; iPad captures will be needed for a universal-app listing. Nothing was uploaded to App Store Connect in this task.

Every screen stands alone so its headline and relevant app controls survive individual previews. No cross-screen cropping is used. The final slide is a typographic feature overview. All claims describe existing features; the installation requirement appears on the privacy slide.

## Editor

Currently running locally at http://127.0.0.1:3007 . The template editor remains editable; changes save to the project JSON. Use **Export bundle** to render another set. A ZIP is saved into `exports/` as well as offered as a browser download.

To reopen, from this folder:

```sh
npm install --legacy-peer-deps
npm run dev -- --hostname 127.0.0.1 --port 3007
```

No Android or tablet starter decks were seeded. All screenshot paths resolve. Copy, colors, and layout can be changed in the editor. After export, run `scripts/package_exports.py` with Python and Pillow to validate and package opaque RGB PNGs.

## Reproduce app captures

`Peach/Views/MarketingScreenshotHost.swift` is compiled only in Debug, and entered only with `--marketing-screenshots`. It does not open SwiftData, installed AI models, or the microphone. Release builds exclude the host and launch branch.

Build Debug for simulator `4270A22E-E05C-4445-AAF9-DD098CCCA246`, then install the app. Launch arguments:

- `--marketing-screenshots`: sample library; tap Folders for the folder capture.
- `--marketing-screenshots --marketing-recording`: mock recording workspace; minimize for the recording/library capture.
- `--marketing-screenshots --marketing-summary`: full summary screen.
- `--marketing-screenshots --marketing-chat`: sample conversation; expand the first source before capture.

Capture with `xcrun simctl io <UDID> screenshot <path>`. For a consistent status bar, first use `xcrun simctl status_bar <UDID> override --time '9:41' --dataNetwork wifi --wifiMode active --wifiBars 3 --batteryState discharging --batteryLevel 100`. Clear overrides after capture.

## Verification

- Xcode Debug simulator build succeeded.
- Next.js production build succeeded.
- All five PNGs are 1320 × 2868, RGB without alpha.
- No headline horizontal overflow in the rendered editor.
- Full-size and 160px thumbnail visual checks completed.
- Chat capture uses real source IDs and current source revisions from the fictional transcript.

## Template credit

Based on [Parth Jadhav’s app-store-screenshots](https://github.com/ParthJadhav/app-store-screenshots); license in `TEMPLATE-LICENSE`. Custom Peach theme, local fonts, fixed primary export size, and local ZIP saving were added. Next.js and React were updated from the template versions; `package-lock.json` pins installed dependencies.

See the [app-store-screenshots showcase](https://www.parthjadhav.com/products/app-store-screenshots). Tag **@parthjadhav8** on Twitter if you want your app to be added.
