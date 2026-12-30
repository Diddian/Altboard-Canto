# Mixed-scheme / Kongish isolated integration candidate

Baseline: AltCanto c68060080b278ffde851d216dcb578b095ac11ae, exact Linux Swift decoder baseline and 105-case comparison in parent evaluation. Stage: INTEGRATE, source-only candidate; iOS build/physical device/host permission acceptance remain mandatory and not available here.

Predeclared cases: 14 owner exact target composition inputs (top 12; 35% weight), all existing 105 baseline top1/top12 correct hits remain reachable (20%), no unsafe replacement or guessed `uen` mapping and FF/GG/English/password/email/time protection (15%, mandatory), bounded execution/caches + measured identical-workload latency (10%), negative missing database resource and existing tone handling/learning (10%, mandatory), actual native whole-sentence tap with verified host caret/no stale deletion/English preservation & compact/expanded candidate UI (10%, mandatory; device test required). No production gate claim based on portable-only test.

Ownership: existing `JyutpingDictionary.candidates` and `CantoneseNgramDecoder` own candidate generation/ranking. Existing layout owns explicit replacement and checks current host context. New phrase session is ephemeral only; no raw host text persisted or logged. Database is additive and optional for old bundles. Every imported/decoded candidate is explicitly tappable only.

## Portable exact-result evidence

Swift 6.4.4 Linux, additive alias database with 219,424 rows, same actual dictionary and n-gram sources (platform adapters only):

- Owner cases: 14/14 top 12, 12/14 top 1; whole sentence variants remain selectable as whole phrases.
- Previous 105 test rows: all 97 nonempty baseline candidate lists remain byte-identical; 8 previously empty rows may now offer explicitly tappable results. No previously reached expected target lost.
- Legacy-only bundled database (no alias table): 105/105 exact output rows preserved.
- Negative host/caret/tap-only and literal English checks: 18/18 pass (portable).
- Keystroke latency, 366 mixed prefixes: p50 5.80 ms / p95 32.26 ms / max 70.43 ms. Previously 87 ms p95 without pruning. 451 legacy prefixes: p50 0.506 ms / p95 5.35 ms / max 30.98 ms (legacy baseline 0.344/3.138/14.540 ms). One-time static alias key load and bounded graph memoization; 24 ms UI debounce; native touch/frame latency and memory not yet verified.
- Exact native UI compilation, physical iPhone, secure-field actual host behavior, per-scheme NewYale preferred mode integration and end-to-end preference learning remain open release gates.
- Existing canonical reading remains unchanged; standard display helper is tone-free preferred Yale/Sidney Lau/Jyutping spelling only. NewYale preference integration is separate.

Re-run pure caret check:
`swiftc -parse-as-library Shared/ChineseInputMode.swift scripts/verify-spaced-canto.swift -o /tmp/spaced-canto && /tmp/spaced-canto`

The external reproduction harness uses the exact generated full database and portable toolchain; set MIXED_SOURCE to the integrated checkout before running mixed-probe/build.sh or build-checks.sh, then execute mixed-probe/bench against owner-acceptance.tsv and smart-cases.tsv, and mixed-probe/checks. See parent test artifacts for exact files.
