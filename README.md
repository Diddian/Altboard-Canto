# AltCanto Board

**A universal multilingual keyboard for iOS. Cantonese-first, privacy-first.**

我手寫我心 · Type the way you think.

AltCanto Board brings multilingual typing, offline speech recognition, and optional on-device AI into one keyboard. Cantonese is the first deeply optimized language, not the limit of the project. The goal is to support the way people actually communicate: mixed languages, different romanization habits, and everyday expressions, without forcing a single spelling system.

[Download development builds](https://github.com/Diddian/Altboard-Canto/releases) · [#357 source preview](https://github.com/Diddian/Altboard-Canto/tree/preview/altcanto-357-mixed-cantonese) · [Report an issue](https://github.com/Diddian/Altboard-Canto/issues/new)

> Independent, GPL-licensed fork of [Altboard](https://github.com/Altboard/Altboard). This project's IPA is not the upstream App Store application. #357 is an unpublished source preview; native iPhone acceptance remains pending.

## What the keyboard can do

| Area | Capability |
| --- | --- |
| Multilingual typing | QWERTY/QWERTZ, language preferences, Latin spelling and contextual suggestions, swipe typing (beta) |
| Cantonese input | Jyutping, Yale, Sidney Lau, Hong Kong spelling conventions, colloquial Cantonese, shorthand, personal spelling; Quick, Cangjie and Stroke |
| Writing tools | Selectable corrections, local rewriting/translation with a compatible downloaded model; separate language settings and punctuation |
| Voice | On-device dictation, compatible speech models for multiple languages, live transcription, history and optional voice processing |
| Emoji | Local multilingual search, flag and skin-tone variants, recents and explicit selection |
| Privacy | Local keyboard dictionary and model inference; no account or ad tracking required. Model downloads and explicitly opened network links require internet. iOS host limitations still apply. |

Speech recognition, translation, interface localization and typing dictionaries are separate capabilities. A language supported by one is not automatically supported by every other capability.

## In development: #357 preview

- **Hybrid Cantonese:** add source-backed NewYale preference, mixed schemes, Kongish-style aliases, 219k+ additive phonetic mappings and Hong Kong shorthand; keep existing Swift input engine and formal readings.
- **Natural expression:** `hahaha` → 哈哈哈; elongated spelling can suggest a single character, repeated characters or retained Latin letters. Genuine English and literal input remain available.
- **Longer sentences:** bounded rolling composition and background graph lookup, preserving English spacing. Experimental: approximate results are marked; arbitrary compact long-text accuracy is not solved.
- **Manual diagnostics:** opt-in, bounded local diagnostic recording and preview/export without collecting raw host text. Real iPhone testing is required.
- **Regression discipline:** exact historical candidate preservation, visible selection, stable emoji layout, host-field safety and explicit recovery. Portable cases and source checks are not a substitute for testing the installed keyboard.

See the [preview acceptance notes](https://github.com/Diddian/Altboard-Canto/blob/preview/altcanto-357-mixed-cantonese/docs/qa/altcanto-357-preview.md). No #357 IPA is advertised until its exact artifact is built and checked. Workflow configuration is unchanged while the build is paused.

## Install on iPhone

1. Download an actual `.ipa` from this repository's [development releases](https://github.com/Diddian/Altboard-Canto/releases) or successful [build artifacts](https://github.com/Diddian/Altboard-Canto/actions/workflows/build-unsigned-ipa.yml).
2. Re-sign and install with SideStore or your authorized signing workflow. These are unsigned development artifacts, not App Store-signed builds.
3. Enable AltCanto Board under Settings → General → Keyboard → Keyboards, and select your preferred languages and input methods.
4. Test in an ordinary text field first. Some secure or restricted fields are deliberately handled by the system keyboard or offer reduced functionality.

## Build and contribute

The project targets iOS 17+; current CI uses pinned Xcode 26.2. The internal `Sayboard` and `SayboardKeyboard` target names, bundle identifiers and App Group are retained for existing-user compatibility. See [the build workflow](.github/workflows/build-unsigned-ipa.yml) for pinned packages and complete resource generation, signing and verification steps.

```sh
brew install xcodegen
bash scripts/bootstrap-llama.sh
python3 scripts/build-jyutping-lexicon.py
python3 scripts/build-cantonese-ngrams.py
python3 scripts/build-informal-ngrams.py
python3 scripts/build-chinese-shapes.py
python3 scripts/build-emoji-catalog.py
xcodegen generate
open 'AltCanto Board.xcodeproj'
```

Open `AltCanto Board.xcodeproj`, choose the `Sayboard` scheme and your own development team. Use Release (not AppStore) for a self-built development archive. The workflow includes additional staging for offline swipe lexicons, sounds and source/build stamps.

Environment-independent checks: `python3 -m unittest discover -s scripts -p 'test_*.py'`. Report the exact source SHA/build number, iOS version, what you expected and observed, and whether the failure occurs in other hosts. Please avoid pasting private chat text or credentials into public issues.

## Credits and open-source provenance

Thank you to the people who make multilingual input possible.

| Project / contributors | Contribution |
| --- | --- |
| [Altboard / Sayboard](https://github.com/Altboard/Altboard) | Original keyboard and on-device voice/AI foundation (GPL-3.0). Their original [App Store listing](https://apps.apple.com/app/id6760622185) is **upstream only**, not an AltCanto Board download. |
| [Keith Li — NewYale](https://github.com/keithligh/NewYale), [KeyKeyLinux](https://github.com/keithligh/KeyKeyLinux), [KeyKeyMac](https://github.com/keithligh/KeyKeyMac), [KeyKeyWin](https://github.com/keithligh/KeyKeyWin) | Romanization renderers and verified Cantonese abbreviation/phrase evidence. Special thanks for making the NewYale/KeyKey work available. |
| [YuetYam/Jyutping](https://github.com/yuetyam/jyutping), [Rime Cantonese / CanCLID](https://github.com/rime/rime-cantonese) | Canonical Cantonese lexicon and readings; upstream CC0 and CC BY 4.0 data notices preserved. |
| Hong Kong Cantonese Corpus (HKCanCor), [PyCantonese](https://github.com/jacksonllee/pycantonese) | Aggregate Cantonese word and n-gram frequencies; Luke & Wong (2015), CC BY 4.0, no source dialogues included. |
| [Peter Pang — HK Cantonese Dated Usage Lexicon](https://huggingface.co/datasets/chessy795/yue-slang-lexicon) | Individually reviewed colloquial usage additions, CC BY 4.0. |
| [Rime Stroke](https://github.com/rime/rime-stroke), [Fcitx5 Table Extra](https://github.com/fcitx/fcitx5-table-extra) | Licensed Stroke and public-domain shape-input tables. |
| [Unicode emoji](https://www.unicode.org/emoji/), [CLDR](https://github.com/unicode-org/cldr) | Emoji sequences, region names and multilingual search annotations. |
| [WhisperKit / Argmax](https://github.com/argmaxinc/argmax-oss-swift), [FluidAudio](https://github.com/FluidInference/FluidAudio), [llama.cpp](https://github.com/ggml-org/llama.cpp), [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) | On-device speech and model infrastructure; source code and model licenses apply separately. |

For exact pinned revisions, source transformations and license notices, see [Cantonese data notices](docs/JYUTPING-DATA-NOTICES.md), [emoji data notices](docs/EMOJI-DATA-NOTICE.md), and the [preview phonetic attribution](https://github.com/Diddian/Altboard-Canto/blob/preview/altcanto-357-mixed-cantonese/JyutpingResources/PhoneticAliasAttribution.txt). No endorsement by upstream contributors is implied. Research-only unlicensed datasets are not redistributed.

## License

AltCanto Board is distributed under the [GNU General Public License v3](LICENSE), with preserved upstream copyright and third-party data/model notices. Original Altboard copyright (c) 2025 Altboard. No warranty. Independent preview builds may have unresolved issues; please test before relying on them.
