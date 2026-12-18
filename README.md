<div align="center">
<br>
<img src="assets/app-icon.svg" width="160" />
</div>

<div align="center">

# Altboard

</div>

## Test every successful IPA on iPhone

A green Action confirms compilation and packaging, not iPhone input behavior.

1. Install with SideStore and enable Altboard under Settings > General >
   Keyboard > Keyboards. Open Altboard in a text field and tap its Emoji key
   to open the built-in chooser. Tap **ABC** to return to letters.
2. **Numbers/Symbols P0 regression:** open 123 and #+= in both Alphabet and
   Symbols layouts. Confirm every key caption is visible: 0–9, - / : ; ( ),
   《》【】「」『』, . , ? ! ', £ € ¥ •. Type at least one character from
   every row. No empty keycaps or misplaced touch zones.
3. Enable Swipe Typing (Beta), test **to, become, evermore, hello, world** in
   QWERTZ and QWERTY. Check tapered brush ink, returning to an earlier key,
   and finger-up cleanup.
4. Test Cantonese **kui/keui/keoi**, **gui/geui/geoi**, **jui/jeui/zeoi**.
   Explicitly choose candidates repeatedly to test gradual scheme preference.
5. Test EN/DE corrections, Haptic Reset, Delete hold,
   trackpad cursor, mic cancel and manual AI Rewrite.
6. Log build SHA, iOS version, expected vs actual, and screenshot in
   `docs/IPA-DEVICE-TEST-REPORT.md`.

The Globe, when shown, opens the iOS keyboard menu. To use Apple’s Emoji
keyboard instead, enable it in iOS Settings and select it from that menu.

## Altboard-Canto: iPhone development IPA

**[Browse Altboard-Canto development builds](https://github.com/Diddian/Altboard-Canto/releases)**

Choose the newest numbered development build, open **Assets**, and download `Altboard-Canto-Development-<build>-<attempt>.ipa`. Earlier builds are still available on the same page.

This fork's development IPA is an unsigned build for SideStore. It contains the iPhone app and the custom keyboard extension. SideStore must re-sign it before installation; it is not an App Store-signed IPA. GitHub Actions uses `actions/upload-artifact@v7` with `archive: false`, so the run's artifact is also a direct `.ipa`, not another ZIP wrapper.

The **Alphabet** keyboard always accepts Latin typing. If Cantonese appears in Preferred Languages, it additionally suggests traditional Chinese candidates using offline **Jyutping / Yale / Sidney Lau** lookup without a separate EN/粵 key. The History tab contains a keyboard testing field; Settings > Diagnostics records privacy-safe haptic request traces.

[Build workflow](https://github.com/Diddian/Altboard-Canto/actions/workflows/build-unsigned-ipa.yml) · [Release history](https://github.com/Diddian/Altboard-Canto/releases) · [Development task tracker](docs/TASKS.md)


<p align="center">
  This repository contains the complete source code of Altboard — privacy-first voice keyboard for iPhone and iPad. All speech recognition runs on-device with no servers, no accounts, and no tracking.
</p>

<p align="center">
  <a href="https://apps.apple.com/app/id6760622185">
    <img src="assets/app-store-badge.svg" alt="Download on the App Store" width="180" />
  </a>
</p>

## Features

| Dark Mode                                                          | Light Mode                                                           |
| ------------------------------------------------------------------ | -------------------------------------------------------------------- |
| <img src="assets/keyboard-dark.png" alt="Dark Mode" width="400" /> | <img src="assets/keyboard-light.png" alt="Light Mode" width="400" /> |

- On-device speech recognition with multiple engines (WhisperKit, Moonshine, Parakeet)
- On-device LLM text processing: grammar correction, tone adjustment, rewriting
- Works as a system keyboard for voice dictation in any app
- 90+ languages with automatic language detection
- Fully offline — no internet required
- No analytics, no tracking, no accounts, no data collection

| <img src="assets/screenshot-1.png" alt="Text Processing" width="200" /> | <img src="assets/screenshot-2.png" alt="Privacy & Pricing" width="200" /> | <img src="assets/screenshot-3.png" alt="Writing Style" width="200" /> | <img src="assets/screenshot-4.png" alt="Local AI Models" width="200" /> |
| ----------------------------------------------------------------------- | ------------------------------------------------------------------------- | --------------------------------------------------------------------- | ----------------------------------------------------------------------- |

## Supported Languages

Altboard supports 90+ languages with automatic language detection:

🇦🇫 🇦🇱 🇦🇩 🇦🇲 🇦🇿 🇧🇩 🇧🇾 🇧🇦 🇧🇬 🇰🇭 <br />
🇨🇳 🇨🇩 🇭🇷 🇨🇿 🇩🇰 🇪🇪 🇪🇹 🇫🇴 🇫🇮 🇫🇷 <br />
🇬🇪 🇩🇪 🇬🇷 🇭🇹 🇭🇰 🇭🇺 🇮🇸 🇮🇳 🇮🇩 🇮🇷 <br />
🇮🇱 🇮🇹 🇯🇵 🇰🇿 🇰🇷 🇱🇦 🇱🇻 🇱🇹 🇱🇺 🇲🇰 <br />
🇲🇬 🇲🇾 🇲🇹 🇲🇳 🇲🇲 🇳🇵 🇳🇱 🇳🇿 🇳🇬 🇳🇴 <br />
🇵🇰 🇵🇭 🇵🇱 🇵🇹 🇷🇴 🇷🇺 🇸🇦 🇷🇸 🇸🇰 🇸🇮 <br />
🇸🇴 🇿🇦 🇪🇸 🇱🇰 🇸🇪 🇹🇯 🇹🇿 🇹🇭 🇹🇲 🇹🇷 <br />
🇺🇦 🇺🇸 🇺🇿 🇻🇦 🇻🇳 🏴󠁧󠁢󠁷󠁬󠁳󠁿 🇿🇼 🏳️ <br />

## Building

To get started, you need a [Mac](https://www.apple.com/mac/), [Xcode](https://developer.apple.com/xcode/) 16.4+ (iOS 17.0+ deployment target), and a (free) [Apple Developer Account](https://developer.apple.com/programs/).

### 1. Install Dependencies

1. If your Xcode installation is fresh, make sure that command line tools are selected:

   ```sh
   sudo xcode-select --switch /Applications/Xcode.app
   ```

2. Install the tools needed to build the project:

   ```sh
   brew install xcodegen swiftformat swiftlint
   ```

   (If you don't have [Homebrew](https://brew.sh), see their [official install instructions](https://brew.sh).)

3. Download the llama.cpp XCFramework (required for on-device LLM features):

   ```sh
   ./scripts/bootstrap-llama.sh
   ```

### 2. Setup Project

1. Generate the Xcode project from `project.yml`:

   ```sh
   xcodegen generate
   ```

2. Open `Sayboard.xcodeproj` in Xcode

3. For both the `Sayboard` and `SayboardKeyboard` targets:
   1. Set "Team" to the team of your developer account under Signing & Capabilities

4. Choose `Sayboard` as scheme and a simulator

### 3. Build and Run

1. Build and Run (Cmd+R)

A build you make yourself is the full app: Run, Test and the Release configuration have no purchase screen and no limit on dictation. The App Store version gives 3,000 free words of dictation and then asks for a one-time purchase. That purchase is a way to support Altboard's development, and if you can't or would rather not pay, building it yourself is free and always will be.

In the `Sayboard` scheme, only Product › Archive uses the `AppStore` configuration, which compiles the purchase code. To archive a build for your own devices, set `config: Release` under `schemes` › `Sayboard` › `archive` in `project.yml` and run `xcodegen generate` again; a change made in Xcode's scheme editor is lost on the next generate. Otherwise the archive treats your install as a free App Store download, and your own bundle ID has no purchase that could unlock it. The `Sayboard StoreKit` scheme builds that App Store version for Run, Profile, Analyze and Archive, and runs the purchase flow locally against `StoreKit/Sayboard.storekit`.

## Bug Reports and Questions

Settings has a Report a Problem section that opens either a prefilled GitHub issue or a prefilled email, whichever you prefer. Both carry the app version, the iOS version and the device identifier, so the report arrives ready to work on.

You can also write directly to [support@altboard.app](mailto:support@altboard.app).

Altboard doesn't collect any analytics or telemetry, so we rely on your feedback to find and fix problems.

## Source Code Release Policy

This source code repository will be updated for every public non-beta release. There will be one commit per released version.

## Contributions

We welcome contributions via GitHub pull requests. For bug fixes and small improvements, feel free to open a PR directly. For larger changes, please open an issue first to discuss the approach.

## License

Altboard is licensed under the [GNU General Public License v3](LICENSE).

    Copyright (c) 2025 Altboard
    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program. If not, see <https://www.gnu.org/licenses/>.

We are publishing the source code in good faith, with transparency being the main goal. By having users pay for the development of the app, we can ensure that our goals sustainably align with the goals of our users: great privacy and security, no ads, no collection of user data.

## Altboard-Canto: offline Cantonese typing and SideStore IPA

The development branch adds a QWERTZ/QWERTY English keyboard with optional 粵拼 candidate input, an offline bundled indexed lexicon, per-key haptic strength and iOS-style key metrics. Microphone dictation remains available.

- [Development IPAs for SideStore](https://github.com/Diddian/Altboard-Canto/releases). Open **Assets** on a numbered release. SideStore must re-sign the IPA before installing.
- [Build runs and downloadable IPA artifacts](https://github.com/Diddian/Altboard-Canto/actions/workflows/build-unsigned-ipa.yml). Open a successful run and use **Download IPA from this run** in its summary while the artifact is available. GitHub sign-in is required.
- [Jyutping implementation and remaining parity plan](docs/jyutping-ime-integration.md).

To build locally, run python3 scripts/build-jyutping-lexicon.py before xcodegen generate to bundle the offline dictionary.
