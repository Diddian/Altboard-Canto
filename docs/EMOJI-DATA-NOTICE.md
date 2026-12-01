# Unicode Emoji data

The IPA build downloads the pinned Unicode Emoji 17.0 `emoji-test.txt` source from https://www.unicode.org/Public/17.0.0/emoji/emoji-test.txt, and generates a compact catalogue of fully-qualified entries in CLDR keyboard order. Unicode data are subject to the Unicode License V3: https://www.unicode.org/license.txt. The extension bundles the associated Unicode permission notice as `UnicodeLicense.txt`. The keyboard searches its bundled file offline. Rendering depends on the host iOS font and may not include newly standardized glyphs.

Search annotations are derived from Unicode CLDR 48.2 under the same license. The build pins the `en`, `de`, `zh_Hant` and `zh_Hant_HK` annotation files and merges the names and keywords by emoji sequence. https://github.com/unicode-org/cldr/tree/release-48-2/common/annotations
