# Cantonese emoji picker: spaced and toned romanization

Exact source parent: `ffbe7528854125d8b34247f3ff99eb8ba624865a`.

**Goal and affected journey.** The local emoji picker has a Space key and advertises Jyutping search. It should accept ordinary syllable-separated romanization, including traditional Cantonese words such as 香港 and 結他, without altering the keyboard's host document. The shared catalogue's direct English, German, regional, and native-script searches still win. Typing-bar matching, Recents, skin-tone preference, input-method mode, navigation and accessibility controls remain unchanged.

**Reproduced red on macOS/Xcode 26.3 native Swift:** exact prior picker gate rejects every query containing a space, although the offline dictionary already normalizes it. Using the full regenerated 187,092-entry Jyutping database and 3,944-row U17/CLDR catalogue, the unchanged compact forms `hoenggong` and `gittaa` yielded 🇭🇰 and 🎸, but `hoeng gong` and `git taa` yielded no results. Native test exited with failure, not a simulator or UI claim.

**Root fix.** The actual picker view delegates query handling to the shared catalogue. The optional Cantonese fallback runs only after a direct lookup returns nothing and Cantonese is selected; bounded ASCII syllable text may include spaces and valid tone numbers. The visible search text is not mutated. At most six candidate words and 700 unique emoji results are retained; previous per-word cap could materialize 4,200 rows before deduplication. No new network access, user preference, stored search text or package dependency.

**Green on macOS/Xcode 26.3.** Native `scripts/verify-emoji-picker-search.swift` links the actual Swift catalogue and read-only dictionary with disposable App Group preferences and the full generated datasets. Compact, spaced, mixed case and toned HK/guitar inputs pass; nine direct picker cases preserve the full result order and never call the dictionary; disabled Cantonese and invalid queries do not fall back. Saturation fixture's old result contains 992 unique glyphs, candidate returns the exact first 700 in the same order, 29.44% fewer retained results; this is a bound/behavior measurement, not an iPhone speed multiplier.

A CI native fixture is wired after pinned language assets are generated; no hosted runner was triggered. The focused 17 source checks pass. Native UIKit gesture/caret continuity, keyboard app-group switching, reading the actual full-screen picker and iPhone timing/SideStore installation still require device verification.

Full candidate suite on Mac: 452 tests in 26.139 seconds; 450 passed and 2 skipped. The standalone actual Swift catalogue and read-only dictionary fixture also passed.
