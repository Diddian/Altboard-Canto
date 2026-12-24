# Traditional Hong Kong Cantonese catalog release gate

Exact parent: `9e846566e32971602ca89f486eb7c221d377880c`.

A real iPhone arm64 Xcode 26.3 build of test #333 reached native compilation/linking but failed the existing mandatory String Catalog lint (exit 65). This was **73 real missing `yue` localizations**, not a compiler or signing workaround: 41 keyboard setup/preferences entries and 32 storage/usage entries. Earlier portable interface tests checked only the main catalogs and Simplified Chinese in these secondary catalogs, missing the declared-locale completeness gate.

Fill the existing Traditional HK Cantonese locale in both catalogs, preserving previous translations, source keys, metadata, placeholders and other languages. Setup text already uses authored HK Cantonese in its Traditional Chinese version (e.g. 唔使, 揀, 撳), so reuse those reviewed Cantonese strings for the explicit `yue` entries. Storage labels follow established terminology; status/error sentences get natural HK Cantonese wording rather than formal fallback. No language-selection migration, automatic translation, runtime preference, input method or storage behavior is changed. All 73 additions are actual localizations.

**Red/green evidence:** the real native build's mandatory lint reported 73 errors. The same lint now reports zero errors and zero warnings. A portable regression checks each catalog's declared locale set, and both affected catalogs' `yue` translation state, Chinese text and placeholder signatures; the focused eight tests pass. Structured old/new equality after removing only the 73 additions proves every existing key, metadata, Cantonese value and other locale is untouched. Native package verification will additionally inspect the actual compiled `yue.lproj` resources before claiming a SideStore IPA. Test build #334 is a distinct source checkpoint; no failed #333 artifact is released.

The user's installed iPhone locale behavior and visual truncation remain device-test gaps.

Full candidate suite: 454 tests in 26.629 s; 452 passed, 2 skipped. The mandatory `scripts/lint-strings.sh` now passes with zero issues.
