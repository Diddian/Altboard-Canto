# Third-Party Notices and License Firewall

NewYale (`新耶魯`) is created by **Keith Li**, follow me on [LinkedIn](https://www.linkedin.com/in/keithlihk/) or [keithli.com](https://keithli.com) (`Copyright (c) 2026 Keith Li`), as a sister project to **[KeyKeyMac](https://github.com/keithligh/KeyKeyMac)** (macOS), **[KeyKeyWin](https://github.com/keithligh/KeyKeyWin)** (Windows 11), and **[KeyPinyin (`啟拼`)](https://github.com/keithligh/KeyPinyin)**. This project (`build_newyale_cin.py`, `tests/test_newyale_cin.py`, the clean-room phonological conversion logic, and the formal academic specification in [`docs/RESEARCH_METHODOLOGY.md`](docs/RESEARCH_METHODOLOGY.md) and [`docs/SPECIFICATION.md`](docs/SPECIFICATION.md)) is distributed under the **MIT License** (see `LICENSE`). Because `NewYale.cin` incorporates `rime/rime-cantonese` readings, `NewYale.cin` is CC-BY-4.0 **Adapted Material**: its original compilation is MIT-licensed, and downstream redistribution of `NewYale.cin` remains subject to the **CC-BY-4.0** attribution terms below.

Consistent with `keithligh/KeyKeyWin`'s `THIRD_PARTY_NOTICES.md`, this repository enforces a **strict permissive-only license firewall**. Every upstream corpus input is a plain-text dataset pinned by exact 40-character Git commit SHA and verified by 64-character SHA-256 digest before ingestion. All Cantonese romanisation mappings in `NewYale.cin` are synthesized clean-room from standard phonological rules. Although the upstream datasets annotate Cantonese readings in Jyutping, Jyutping serves solely as the internal phonological pivot: in `NewYale.cin`, literal LSHK Jyutping input keys are placed in the lowest-priority tier behind Cantonese Yale, Sidney Lau, traditional Hong Kong / English-style habits, EduHK/ILE, and Guangdong spellings because far fewer people practically use strict Jyutping for everyday typing.

### Historical Linguistic Lineage, Original Research & Clean-Room Romanisation Rules

Reconciling Hong Kong's two historical missionary romanisation branches (the Continental-vowel diacritic-stripped branch of *Eitel* 1877 and *Dyer Ball* 1883/1888, and the English-digraph branch of *1888 Standard Romanization* / *Chalmers* 1859–1870 and *Meyer–Wempe* 1935/1947), together with everyday Hong Kong spelling habits (`[ou] -> -o`, voiced single-`a`, `-ueng`/`-uek`, acoustic `[oŋ]/[ok]`, `-om/-op`, `-un/-ut`, `-en`, `-eng`, `-ick`/`-uck`/`-ock`, `-eah`/`-ea`, `-er`, unspelt `j-`/`w-`) and the 4-tier ranking architecture in `build_newyale_cin.py`, is **original historical-phonological research and clean-room engineering by Keith Li (`Copyright (c) 2026 Keith Li`)**. Every romanisation mapping (`jyutping_to_hk_habitual_keys()`, `jyutping_to_sidney_lau_keys()`, and sibling converters) was written **100% clean-room** from uncopyrightable linguistic sound-correspondence rules applied solely to the two SHA-256-pinned pronunciation datasets below, with zero external romanisation tables, ID/name lists, or third-party `.cin` files copied or imported. Full derivations and citations live in [`docs/RESEARCH_METHODOLOGY.md`](docs/RESEARCH_METHODOLOGY.md).

Scholarly & primary historical references consulted strictly for phonological methodology:
- John Chalmers (1859/1870), *An English and Cantonese Pocket-Dictionary*, & the **1888 *Standard Romanization*** scheme (Roy T. Cowles, 1914, *A Pocket Dictionary of Cantonese*).
- Ernst Johann Eitel (1877), *A Chinese Dictionary in the Cantonese Dialect*; James Dyer Ball (1883; 2nd ed. 1888), *Cantonese Made Easy*.
- Bernard F. Meyer & Theodore F. Wempe (1935; 3rd ed. 1947), *The Student's Cantonese-English Dictionary*.
- Parker Po-fei Huang / 黃伯飛 & Gerard P. Kok (1958), *Speak Cantonese* (New Haven: Institute of Far Eastern Languages, Yale University).
- Sidney Lau / 劉錫祥 (1977), *A Practical Cantonese-English Dictionary* (Hong Kong).
- Shin Kataoka (片岡新) & Cream Lee (李燕萍) (2008), *"A System without a System: Cantonese Romanization Used in Hong Kong Place and Personal Names"*, *Hong Kong Journal of Applied Linguistics* 11(1): 79–98.
- Shin Kataoka (片岡新) (2014), *〈「香港政府粵語拼音」：一個亂中有序的系統〉*, *Newsletter of Chinese Language (中國語文通訊)* 93(1): 9–25, CUHK (plus CUHK missionary Cantonese monographs, 2022).
- Cheng Siu-pong (鄭兆邦) (2014), *〈港澳兩地的政府粵語拼音〉*, *Newsletter of Chinese Language (中國語文通訊)* 93(1): 27–38, CUHK.
- The Education University of Hong Kong (EduHK), Centre for Language in Education, *Comparative Chart of Three Romanization Systems (Yale, Sidney Lau, Meyer–Wempe)*.
- Robert S. Bauer & Paul K. Benedict (1997), *Modern Cantonese Phonology* (Berlin / New York: Mouton de Gruyter).
- Ruth Wetters (2021), *"“Kong Girl Phonetics”: Loose Cantonese Romanization in the 2019 Hong Kong Protest Movement"*, *Sino-Platonic Papers* No. 317 (Department of East Asian Languages and Civilizations, University of Pennsylvania; SOAS, University of London).
- Chaak Ming Lau (劉擇明) & Hilário de Sousa (2022), *"The Influence of Orthographic Repertoire on Written Cantonese across Different Jurisdictions"*, 35th Paris Meeting on East Asian Linguistics (`JLAO35`), Workshop on "East Asian Writing Systems in Contact", CRLAO, EHESS, Paris (7–9 July 2022).

---

## 1. YuetYam / Jyutping Frequency Data (`CC0-1.0`)

- **Upstream:** `yuetyam/jyutping` (commit `d9bcc17fa49ae3398b68cae81e2188d568f7c614`)
- **File Used:** `Modules/Preparing/Sources/Preparing/Resources/jyutping.txt`
- **Pinned URL:** `https://raw.githubusercontent.com/yuetyam/jyutping/d9bcc17fa49ae3398b68cae81e2188d568f7c614/Modules/Preparing/Sources/Preparing/Resources/jyutping.txt`
- **SHA-256:** `30d6722f0c4ba651e3d9cc0ac19bb9f60d7f1b6badc8cbbdfbe5b0449a32915a`
- **License:** CC0 1.0 Universal (Public Domain Dedication)
  - License text: https://creativecommons.org/publicdomain/zero/1.0/
- **Changes Made:** Extracted single-character Cantonese Jyutping readings and empirical frequency ranks (using multi-character rows strictly for constituent-morpheme and colloquial-reading frequency attestation, never emitting multi-character entries), applied NFC normalization and standard Hong Kong benzi normalization (`為`/`偽`/`眾`/`呃`/`掂`), and mapped readings via clean-room phonological converters into `NewYale.cin`.

---

## 2. Rime Cantonese Character Dictionary (`CC-BY-4.0`)

- **Upstream:** `rime/rime-cantonese` (https://github.com/rime/rime-cantonese, commit `259f0e48bba840c3a2e0d117539e96937f3d89bc`, derived from `CanCLID/rime-cantonese-upstream`)
- **File Used:** `jyut6ping3.chars.dict.yaml`
- **Pinned URL:** `https://raw.githubusercontent.com/rime/rime-cantonese/259f0e48bba840c3a2e0d117539e96937f3d89bc/jyut6ping3.chars.dict.yaml`
- **SHA-256:** `9b053a594c80eae76545bcdd83239884a49b1ba48b89ca0ab9e8daac79f33013`
- **Copyright / Attribution:** Cantonese Computational Linguistics Infrastructure Development Workgroup (CanCLID) and Rime Cantonese contributors. No endorsement is implied.
- **License:** Creative Commons Attribution 4.0 International (CC BY 4.0)
  - License text: https://creativecommons.org/licenses/by/4.0/
- **Changes Made:** Filtered single-character Jyutping readings (excluding strictly-`0%` bound/phrase-only readings unless independently attested in YuetYam's frequency-ranked head `SingleRank < 15,000` or the essential baseline; removing PUA/non-single-codepoint rows; retaining non-`0%` multi-syllable single-character ligatures via separate pure-scheme primary combinations), combined with YuetYam reading-specific ranks and Hong Kong variant-hygiene guards, and transformed via clean-room MIT phonological converters into `NewYale.cin`.

*(The required `CC-BY-4.0` attribution, license URL, pinned commit SHAs, SHA-256 digests, and statement of changes are also embedded directly inside the `#` header comments of `NewYale.cin` so standalone copies remain compliant.)*

---

## 3. KeyKeyWin Hong Kong Character Hygiene Constants (`MIT`)

- **Upstream:** `keithligh/KeyKeyWin` (https://github.com/keithligh/KeyKeyWin, `EngineRust/src/bin/cooker.rs`)
- **Copyright:** `Copyright (c) 2026 KeyKeyWin Contributors`
- **License:** MIT License (permission notice and terms identical to `LICENSE`, under the copyright line above).
- **Portions Adapted:** `ESSENTIAL_CANTO_CHARS`, `COMMON_HK_HKSCS_CHARS`, `ARCHAIC_TO_STANDARD`, and `YUETYAM_BENZI_NORMALIZATION` baseline hygiene constants inside `build_newyale_cin.py`.

---

## 4. Excluded Upstream Sources (Not Used)

The items below are **not used, not included, not downloaded, and not derived from** in this project. This section documents license-firewall scope only and does **not** grant attribution or credit (excluded sources are intentionally omitted from `NewYale.cin`, `README.md`, and `README.en.md`):

- `GPL` / `GPL-2.0` / `GPL-3.0` / `AGPL`: `chinese-opendesktop/cin-tables` (`cantonhk.cin` and other GPL-licensed `.cin` tables).
- `LGPL-2.1+` / `LGPL-3.0`: `CanCLID/rime-cantonese-schemes`, `rime/rime-essay`, `rime/rime-stroke`, `rime/rime-cangjie`, `chewing/libchewing-data`.
- `ODbL-1.0`: `rime/rime-cantonese` `jyut6ping3.maps.dict.yaml` (plus unused sibling files `essay-cantonese.txt`, `jyut6ping3.words.dict.yaml`, `jyut6ping3.phrase.dict.yaml`).
- Non-Commercial / Share-Alike (`CC BY-NC`, `CC BY-SA`): `yuetyam/jyutping` `Resources/wordshk.txt` (`words.hk`), verbatim Wikipedia tables or prose.
- Legacy `BSD-3-Clause` code or opaque binary blobs.
