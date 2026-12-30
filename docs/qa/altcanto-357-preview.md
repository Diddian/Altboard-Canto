# #357 preview candidate (not production acceptance)

## Release boundaries

Source-only preview of the recovered #356 tree, additive phonetic lexicon, hybrid/NewYale spelling preference, explicit expressive and sentence candidates, diagnostic export, and background lookup. The private owner cases remain outside the repository. No production release or main-branch change. Build preview intentionally deferred while the owner cannot install; No new workflow is included; later build preparation requires separate authorization.

## Portable checks

- 14/14 private acceptance targets top 12 (12 top 1), 20/20 synthetic held-out (17 top 1), and 97/97 entire nonempty legacy candidate lists preserved before the long-context extension. Native regression/device gates remain open.
- 219,435 verified additive phonetic aliases; preserve existing formal and explicit tone behavior, literal English, eligibility and source notices. Existing lexicon is retained.
- New long route uses a bounded rolling lattice with independent work and memory limits. Up to 256 raw characters, 64 explicit tokens; 168/202/240-character synthetic targets reachable at rank 1 in the portable probe. Not an unlimited parser and not proof of actual native host replacement. Rare/unknown fragments are explicit approximate candidates and literal input stays available. A private 111-character compact noisy sentence was not exactly decoded; its partial route is explicitly labeled. Mixed English spacing retained. Linux 111-char p95 lookup 94.6ms; 202-char spaced p95 4.7ms; target <=70ms not universally met. Native input latency, iOS document-context limits and complete candidate tap remain required tests.
- No new AI language model is required: offline deterministic candidate selection and evidence are first. No remote keystroke upload.
- Background worker owns separate read-only SQLite connection and cache; host caret, epoch and cancellation control publication; explicit selection is required for rich candidate replacement.
- Blood isolated 6/6 policy tests and mutation proof; no claimed native runtime linking, all regressions, or measured credit savings.

## Native acceptance required before rollout

Exact source identity and build number; actual IPA resource/extension verification; native keyboard setup, manual completion, long candidate selection in verifiable host context, punctuation and literal English, stable emoji sheet and recents semantics, speech insertion and explicit fallback, secure/restricted fields, app-wide accessibility, memory and latency. Synthetic or portable tests do not establish end-to-end UI acceptance. Retain prior working IPA until physical test.

## Historical regression review (pre-native)

| Contract | Evidence / result | Remaining acceptance |
| --- | --- | --- |
| Emoji spatial stability | #351 and #352 identical buggy view reassigned visible recent array after tap; exact recovered #356 and #357 use mounted snapshot; 17 navigation, 18 catalog (+1 skip), 3 Swift recents/tone checks. | Physical tap, remove, long-press and reopen. #353–355 exact snapshots unavailable. |
| Restricted live composition and Latin | Added live checks before lookup and mutation, full caret and epoch ownership; legacy Space falls back to actual space on rejection; 7/7 new source checks vs 1/7 before, 18/18 Swift runtime checks, 275 local Latin policy checks. | Actual Dot Chat field, WhatsApp and ordinary Notes; never bypass OS secure input. |
| Host-policy regression enforcement | Actual Swift trace + Blood executable contracts: 592 synthetic probe/adoption/read rows; 3/3 unsafe Swift mutations rejected by executed Blood tests. | Real host lifecycle, insertion, and keyboard UI. |
| Long composition | Old smoke fixture assumed 96 cap; updated to verify 256 and reject 257. Actual long policy 5/5, central host mutation 16/16. | Whole noisy compact accuracy and native caret availability remain open. |
| Voice, models, startup and history | 48/48 targeted portable source checks passed; 100 actual public commits Dec1–29 inspected, #351/#352 exact sources, recovered #356. | Physical upgrade and no data loss; two inherited defects below need focused next acceptance. |

Unresolved inherited defects discovered despite passing source checks:
1. Final dictation auto/manual insertion acknowledges outbox before host mutation is proven. Intentional historic at-most-once prevents duplicates, but can lose a result when host refuses. Replace consumption with result-scoped durable claim → exact verified caret receipt → ack; preserve uncertain result for explicit manual recovery, never blind retry. Prior tests assert ack-before-write, so new regression must prove both no duplicates and no lost result across refusal/process death. Native test mandatory.
2. Processing-stage voice progress truncates source and draft to 240 characters and one line. Replace with bounded full progress and scrollable review; preserve output origin, stage/cancellation and real-time responsiveness. Native 300+ character processing/translation test mandatory.

No claim to have physically tested hundreds of versions. The current native build is deliberately paused. The public README attribution distinguishes the fork and original App Store project; no historical screenshots are shown as current app evidence.

## Follow-up hardening candidate (source only)

The inherited voice defects identified above now have source-level fixes: result-level durable exclusive claim, distinct expected caret receipt before acknowledging final delivery, explicit copy recovery instead of replay after uncertain insertion; full bounded original processing preview plus scrollable original/draft display. New portable receipt tests (8), preview tests (5), and updated source ownership tests verify these contracts. Native iPhone confirmation (including host-refusal, repeated-text context, process death, translation and long preview) remains necessary. The source preview is not a new binary release.

Additional highest-standard audit patches and remaining gates are documented in [Holistic interaction and contextual-memory review](altcanto-357-holistic-review.md).
