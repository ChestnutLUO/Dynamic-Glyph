<p align="center">
  <img src="Apps/DynamicGlyph/Media.xcassets/AppIconPreview-Default.imageset/AppIconPreview-Default.png" alt="Dynamic Glyph" width="120">
</p>

<h1 align="center">Dynamic Glyph</h1>

<p align="center">
  <a href="https://apps.apple.com/app/id6814911908"><img src="https://toolbox.marketingtools.apple.com/api/badges/download-on-the-app-store/black/en-us?size=250x83" alt="Download on the App Store" height="44" align="middle"></a>
  <a href="https://t.me/Dynamic_Glyph/6"><img src="https://gist.githubusercontent.com/lexrus/eadc04582835d9f16ea4d4448d0e8b2c/raw/9abc042b355058beccb1105221d3fd5df336a76c/available-on-testflight.svg" alt="Available on TestFlight" height="57" align="middle"></a>
</p>

<p align="center"><b>English</b> · <a href="README.ja.md">日本語</a> · <a href="README.zh-Hans.md">简体中文</a> · <a href="README.zh-Hant.md">繁體中文</a></p>

> [!CAUTION]
> Dynamic Glyph is unofficial software. Ingress's Player Guidelines list
> "using modified or unofficial software" as cheating, and a violation can
> cost you your account, sometimes without warning. The risk is yours.
> Read [Before you install this](#before-you-install-this) first.

An iOS companion app for the mobile game Ingress. It reads your own screen on
the device to track hack results, gear drops, portal levels, commands and
cooldown countdowns. When you add your own Glyph list, it also follows Glyph
hacks and shows the sequence in a floating window and the Dynamic Island.
Source code under the
[PolyForm Noncommercial License 1.0.0](#what-you-may-do-with-this-code).

<p align="center">
  <a href="https://t.me/Dynamic_Glyph"><img src="https://img.shields.io/badge/Telegram-Dynamic__Glyph-26A5E4?style=for-the-badge&logo=telegram&logoColor=white" alt="Telegram channel" height="28"></a>
  <a href="https://t.me/Dynamic_Glyph?direct"><img src="https://img.shields.io/badge/Support-Direct_message-26A5E4?style=for-the-badge&logo=telegram&logoColor=white" alt="Message us on Telegram" height="28"></a>
  <a href="mailto:dynamic-glyph@szres.org"><img src="https://img.shields.io/badge/Support-Email-555555?style=for-the-badge" alt="Support by email" height="28"></a>
</p>

## What it does

Requires **iOS 18 or later**.

- **Gear and results:** after each hack, reads the items, bonuses, per-Glyph
  outcomes, command notices and the portal's level. No Glyph list needed.
- **Glyph assistance (opt-in):** with your own Glyph list imported, shows the
  sequence in a floating window, the Dynamic Island and the Lock Screen, and
  checks your drawing. The lists are not bundled; see their
  [provenance](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md).
- **Countdowns and reminders:** counts down portal cooldowns, burnouts and
  drone moves, and reminds you when one ends.
- **Statistics and export:** local history with charts, a Home Screen widget,
  a Control Center switch, Shortcuts actions and CSV export.
- **Languages:** interface in English, Japanese, Simplified Chinese and
  Traditional Chinese; reads the game in those and in Korean.

## Privacy and on-device processing

- **On-device processing:** screen capture, image recognition, OCR and
  statistics run locally on your iPhone. The app includes no tracking,
  analytics or third-party servers, and makes no direct network requests.
- **Optional iCloud sync:** saved hack results and gear readings stay on your
  iPhone unless you turn on Sync with iCloud, which is off by default. When
  enabled, summaries mirror only to your own private iCloud database; panel
  pictures remain on the iPhone that captured them.
- **Optional logs and recordings:** diagnostic logs, screenshots and screen
  recordings are off by default. Nothing is uploaded automatically; you choose
  whether to share a bug report or export a CSV file.
- **External links:** links to Ingress, the App Store, Telegram, the Glyph
  Drop Stats site, this repository or support email open outside the app,
  and only when you tap them.

## Before you install this

> [!CAUTION]
> **Read this part. It is about your account, not ours.**
>
> The app watches the screen while you play and tells you what it saw. Ingress is
> now operated by Niantic Spatial. Its
> [Player Guidelines](https://www.nianticspatial.com/en/guidelines) list "using
> modified or unofficial software" as a form of cheating, and this app is
> unofficial software. It does not modify or talk to the game, but the guidelines
> draw no line between software that changes the game and software that helps you
> play it.
>
> Niantic Spatial finds violations through automated systems and player reports.
> A violation can lead to a warning, degraded gameplay, suspension, or permanent
> termination, "sometimes without warning". The action can reach every Niantic
> Spatial product, and you may be barred from creating a new account. That falls
> on the player's account, not on this repository. Read the guidelines and the
> [Terms of Service](https://nianticspatial.com/terms) yourself before you
> install.
>
> Nothing here is hidden from you: it captures the screen with the system
> recording indicator visible throughout, and when you turn on bug-report
> logging, it keeps its evidence in files you can read. Install it understanding
> what you are choosing.

## What you may do with this code

The code is published under the
[PolyForm Noncommercial License 1.0.0](LICENSE). In plain words:

- You **may** read it, build it, use it, change it and share it, including your
  changed versions, for any non-commercial purpose.
- You **may not** use it, or anything made from it, to make money. That
  includes selling it or charging for it or for features in it.
- Anything you share must come with these license terms and the
  `Required Notice:` line from `LICENSE`.
- For anything else, ask: <dynamic-glyph@szres.org>.

The `LICENSE` file is the binding text; this list only summarises it.

The name "Dynamic Glyph" and its icons are not licensed: a copy or changed
version you share must use its own name and icon. Game imagery and trademarks
belong to their owners. See [NOTICE](NOTICE.md). Suggestions and pull requests
are welcome on the terms in [CONTRIBUTING](CONTRIBUTING.md).

Two kinds of test input are not distributed: the game screenshots that the
recognition tests read, and the third-party reference tables. Tests that need
them are reported as skipped. See their
[provenance](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md).

## Building it yourself

You need a Mac with **Xcode 27** and
[XcodeGen](https://github.com/yonaskolb/XcodeGen). The app runs on iOS 18 or
later (ScreenCaptureKit on iOS 27; ReplayKit broadcast extension on iOS 18–26).
It cannot run in the Simulator because it imports ScreenCaptureKit, so running
it requires an iPhone and an Apple Developer account.

```sh
brew install xcodegen
cd Apps/DynamicGlyph && xcodegen generate
open DynamicGlyph.xcworkspace
```

That is enough to run the tests in an iOS 27 simulator (see [Tests](#tests)).
To install on your own iPhone, set your `DEVELOPMENT_TEAM` in
`Config/Local.xcconfig`, replace the `org.szres` bundle identifiers, App Group
and iCloud container with your own, run `xcodegen generate` again, and build
the `DynamicGlyph` scheme. Every identifier to change, plus CloudKit setup, is
listed in [CONTRIBUTING.md](CONTRIBUTING.md#signing).

## Layout

| Path | What it is |
|---|---|
| `Apps/DynamicGlyph` | The iOS app (`Sources/`), WidgetKit extension (`Widget/`: Dynamic Island, Lock Screen, Summary widget, Control Center switch), ReplayKit broadcast extension (`Broadcast/`), shared-memory frame ring (`FrameTransport/`), shared models (`Shared/`), tests (`Tests/`), icons and `project.yml`. |
| `Packages/GlyphRecognition` | Recognition SwiftPM package: pure Swift (`GlyphRecognition`) and C++17 (`GlyphCoreCxx` / `GlyphRecognitionCxx`) engines, Apple image/OCR adapter (`GlyphRecognitionImages`), and the `glyph-recognize` and `glyph-replay` CLIs. |
| `Docs/` | Recognition rules, frame transport, export format, language and testing notes (listed below). |
| `Tools/` | Offline replay, node-detection and ablation scripts. See [Tools/README.md](Tools/README.md). |
| `Config/` | Shared `Build.xcconfig` and `Local.xcconfig.example` for local signing. |
| `scripts/` | Build, iOS 18 compatibility check, reference-data and helper scripts, plus offline tests in `scripts/tests/`. |

## Tests

```sh
cd Packages/GlyphRecognition && make test           # package only, on the Mac
xcodebuild test -workspace Apps/DynamicGlyph/DynamicGlyph.xcworkspace \
  -scheme DynamicGlyph -destination 'platform=iOS Simulator,name=<an iOS 27 iPhone>'
sh scripts/check-ios18-build.sh                     # iOS 18 compile check
python3 -m unittest discover -s scripts/tests -v    # repository scripts
```

[CONTRIBUTING.md](CONTRIBUTING.md#tests) explains why `make test` wraps
`swift test` on macOS 27 and how `DynamicGlyphTests` builds for the simulator.

Reference tables and game screenshots are not distributed with the source, so
tests that need them report as skipped; independent tests still run. For full
reference-table validation with your own local copies, run `make test-full`
from `Packages/GlyphRecognition` or set `GLYPH_REQUIRE_REFERENCE_DATA=1`. See
[PROVENANCE.md](Packages/GlyphRecognition/Tests/GlyphRecognitionTests/Fixtures/PROVENANCE.md).
A green run with skips is not evidence that the full corpus passed.

## Documentation and contributing

- **Recognition and capture:**
  [Pixel recognition](Packages/GlyphRecognition/RECOGNITION.md) ·
  [Capture spike result](Docs/CAPTURE_SPIKE_RESULT.md) ·
  [Frame transport (iOS 18–26)](Docs/FRAME_TRANSPORT.md) ·
  [Covered indicators and PiP](Docs/COVERED_INDICATORS_AND_PIP.md) ·
  [Input validation](Docs/INPUT_VALIDATION.md) ·
  [Result recognition and statistics](Docs/RESULT_RECOGNITION.md) ·
  [Command recognition](Docs/COMMAND_RECOGNITION.md)
- **Gear, portals and countdowns:**
  [Gear item vocabulary and rarity](Docs/GEAR_DROP_ITEMS.md) ·
  [Portal level](Docs/PORTAL_LEVEL.md) ·
  [Hack countdowns and reminders](Docs/HACK_COUNTDOWNS.md) ·
  [Gear CSV export format](Docs/GEAR_EXPORT_FORMAT.md)
- **Languages and testing:**
  [Game languages](Docs/GAME_LANGUAGES.md) ·
  [Translation guide](Docs/TRANSLATION.md) ·
  [PiP and audio testing](Docs/PIP_AND_AUDIO_TESTING.md) ·
  [Recording limit warnings](Docs/RECORDING_LIMIT_WARNINGS.md) ·
  [Field-testing notes](Docs/FIELD_TESTING.md) ·
  [Replay and analysis tools](Tools/README.md)

Pull requests and bug reports are welcome: see
[CONTRIBUTING.md](CONTRIBUTING.md) for code guidelines and contributor terms.
Native Japanese, Simplified Chinese and Traditional Chinese speakers are
especially welcome to review and refine the app's translations; see
[Docs/TRANSLATION.md](Docs/TRANSLATION.md).

## Thanks

Thank you to the agents who tested Dynamic Glyph and sent feedback.

The "Available on TestFlight" badge is by [lexrus](https://gist.github.com/lexrus/eadc04582835d9f16ea4d4448d0e8b2c), based on a concept
by [Nob Nukui](https://x.com/nobtaka/status/2084928872152539163).
