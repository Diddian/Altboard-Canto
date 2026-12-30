# AltCanto Board: holistic interaction and contextual-memory review

**Stage: Integrate, source-only candidate; no workflow or native release.** Current public preview builds on a recovered #356 source and #357 hybrid decoder. Preserve working input and user data. User acceptance includes iPhone keyboard/host behavior; portable assertions are not release approval.

| Priority | Observed gap | Source-level result / next gate |
| --- | --- | --- |
| P0 host mutation | iOS host delete/insert can be refused, yet prior controller returned success. | Explicit Cantonese/phrase/emoji controller now requires distinct expected host suffix + unchanged owner after mutation before reporting success/learning. Real receipt tests 9/9. No automatic replay. Native host and silent partial-write tests remain. |
| P0 dictation delivery | Prior final auto/manual delivery consumed outbox before host success. | Durable result claim, exact caret verification before ack, fallback to explicit copy; 8/8 synthetic actual gate tests. After uncertain insertion, never auto-replay. Physical refusal/process death required. |
| P0 literal Latin integrity | Previous policy admitted repeated or reordered English runs (`ngo ideal` → duplicated `ideal`). | Monotonic exact source range and case preservation; actual policy 20/20. Worker receives exact context-owned literal prefix rather than lowercase composition identity. |
| P0 expressive punctuation | Fast punctuation under 96 chars could discard pending expressive lookup before initial result. | Preserve identifiable expressive input across async punctuation, with same live owner, cancellation, and explicit selection gates. Native rapid tap test required. |
| P0 long input | Old 96-char cutoff; new 256-char rolling limit supports larger synthetic sentences, but overflowing key clears composition. | 256 guard is intentionally bounded; still needs explicit overflow/next-window checkpoint. Preserve every literal typed character and make pending full conversion visible; do not silently commit unverified Han. Private long sample partial, not exact. |
| P0 restricted host | Cached and live suggestion traits can differ; secure/username/unknown-security fields could be conflated. | Existing #357 adds live validation, zero-reader diagnostic, exact local Latin suffix completion, no host-name exception. Still needs separate verified ordinary no-context local Cantonese preedit if iOS allows insertion. Never bypass known or unknown password protection. |
| P0 long candidate readability | Whole sentences were squeezed into four one-line cells. | Full-width wrapping phrase rows, partial marker consistently presented; short glyph grid retained. Native 320/375/390/430 pt, VoiceOver and long scroll test required. |
| P1 spatial continuity | Late sentence group previously prepended to candidate row, shifting existing targets; offset IDs can reuse cells for different candidates. | Late sentence offers appended after current-word suggestions, stable candidate identities and immutable explicit owner/membership gates. Need touch-down/publish/spatial anchor tests; no animation on each typing update. |
| P1 learning provenance | Implicit Space commits affected scheme preference; one user's spelling did not necessarily identify scheme. | Scheme evidence now explicit-only; existing ordinary confirmed usage counts maintained to avoid changing historic ranking. Phrase cache includes actual column order. Further provenance separation for implicit usage versus explicit ranking, polyphonic characters and shared store needed. |
| P1 voice preview | Processing bridge cut first part of long text at 240 and one line. | Full bounded original/draft, explicit limit status and scrollable review; 5/5 actual text policy tests, source stage validation retained. Physical recording/translation check required. |

## Remaining independent high-value backlog

- **Memory source-of-truth:** require deliberate reading choice for polyphonic shape-origin aliases. Actual current DB exposes 行 hang4/hang6/hong4/haang4/hong6; glyph alone cannot pick the correct reading. Resolve NewYale preferred spelling display against selected preference; do not change canonical stored tones. Normalize Latin learning key for equivalent curly/straight apostrophe and NFC consistently with migration; keep language scopes separate. App/keyboard shared defaults RMW ordering and reset vs stale selection remain concurrency risks, not reproduced. Use atomic revision/transaction around existing store rather than new parallel store.
- **Spatial/touch/accessibility:** hide rows actually covered by expanded grid from accessibility/touch while preserving toolbar and bottom controls; increase discretionary touch targets without shifting the keyboard geometry; selected emoji category should scroll into view and expose selected accessibility trait. Preserve recents fixed positions through tap, removal and tone selection until sheet reopens. Add scroll anchor restoration on same composition, reset only on new input; respect Reduce Motion consistently and only show edge fades on overflow. Actual Apple HIG: https://developer.apple.com/design/human-interface-guidelines/buttons · https://developer.apple.com/design/human-interface-guidelines/motion · https://developer.apple.com/design/human-interface-guidelines/virtual-keyboards
- **Speed:** separate CPU vs actual key-to-visible suggestion latency; 24ms debounce plus scheduling and render, not just engine runtime. Cache bounded Latin lexical probes per actual token and language, do not recompute 24×3 checks on MainActor for each key. Cold/warm, cancellation, memory under keyboard extension pressure, full phrase with authentic mixed English and punctuation. Aim P95 <=70ms for final suggestions; longest private 111 compact p95 94.6ms and partial conversion means gate not proven. 202-char spaced p95 4.7ms on Linux is not iPhone latency. No new AI model without evidence.
- **Deterministic endpoints:** every recover/retry should have confirmed, denied or uncertain result; never convert an unknown host outcome into success. Verify actual installed artifact with Notes, WhatsApp, Dot Chat and deliberately restricted/password fixtures, real selection/clipboard flow, native gestures and keyboard extension lifecycle; no private text in exported debug. Use actual host flags, not host app name.

## Evidence and gate

Run source tests, exact pure Swift cases and the existing Blood gate against actual Swift observations (592 host policy rows; 3/3 unsafe mutations rejected). Do not label a source-only green check as native release quality. Keep previous versions for physical comparison until verified; no workflow changes or CI dispatch while build paused. Exact #351/#352 emoji defect and #356/#357 fixed ordering documented separately; exact #353–355 unavailable. Public history audit sampled 100 actual commits, not 150 physically installed versions.

New portable tests can run on a Mac with `swiftc` or on a compatible Linux toolchain:

```sh
swiftc -parse-as-library Shared/FinalDictationDeliveryGate.swift scripts/verify-final-dictation-delivery.swift -o /tmp/final-delivery && /tmp/final-delivery
swiftc -parse-as-library Shared/VoiceProgressTextPolicy.swift scripts/verify-voice-progress-text.swift -o /tmp/voice-progress && /tmp/voice-progress
swiftc Shared/ChineseInputMode.swift scripts/verify-trailing-host-receipt.swift -o /tmp/host-receipt && /tmp/host-receipt
swiftc Shared/ChineseInputMode.swift scripts/verify-cantonese-phrase-replacement.swift -o /tmp/phrase-receipt && /tmp/phrase-receipt
```

## Keyboard input-click volume — source-only follow-up

Native-volume behavior takes priority over distinct key timbres in the actual keyboard. The existing calibrated WAV path (-11.5 dB asset gain) remains for standalone settings previews, not live input. Use the documented UIKit input-click API once per accepted sound event; do not infer playback failure from silence or bypass the system's feedback preference. No AVAudioSession manipulation, private sound IDs, ringer-volume guessing, or extra user settings. See https://developer.apple.com/documentation/uikit/uidevice/playinputclick%28%29 and https://developer.apple.com/design/human-interface-guidelines/virtual-keyboards.

| Case | Portable / native gate |
| --- | --- |
| Typing, modifier and delete, available or missing WAV | Exact Swift method calls native once, custom zero in extension; preview preserves existing custom/fallback behavior. Baseline 30/49, candidate 49/49. |
| Rapid delete | 120 accepted delete events each request a single native click; existing empty-field guard and task cancellation untouched. |
| Regression | 586/587 tests passed, one host-toolchain skip; no phonetic, haptic, permission, or workflow change. |
| Native device acceptance (mandatory, not run) | In App Library search and Notes, with Keyboard Feedback Sound enabled, compare same typing, space, and delete sequences at low/mid/high Ringer volume, change volume while keyboard remains open, switch native/AltCanto, and verify no sound with Sound off or silent mode according to system behavior. Repeat full-access and supported host conditions, rapid taps, mic use, and preview. Verify by listening on device; a screen recording is not acoustic calibration. |

Public preview base: `6dfbb6290bab914ca0e9667a6c69956d4a78190b`. This follow-up is an unbuilt source candidate, not native release acceptance. Do not trigger a workflow while paused.

## Multi-persona defensive pass — source follow-up

Scope: actual keyboard routes and disposable synthetic state only, no real user input, clipboard, recordings or photos. Persona labels represent tasks, not demographic predictions.

- **New phone / low digital literacy:** ordinary double-Space remains punctuation, restricted Space remains literal, no contextual probing. Delete All Voice Notes uses the existing active-operation-aware data owner so unindexed audio and pending recovery are included in the explicit confirmation. No deletion executed on owner data.
- **Office clerk / multilingual:** preserve ordinary punctuation, original text and user-selected suggestions; stale saved-result taps recheck the live clipboard presentation policy. Automatic clipboard result now verifies the copied content before acknowledgement; a refused write preserves recovery.
- **Technician / sign-in / restricted fields:** live verified context and document identity required for Space convenience and vertical cursor reads. Never gate literal Space on hidden text; document switch stops cursor traversal. Bounded cursor step magnitude avoids signed-min overflow. Previous Space context is limited to 16-character boundaries and cleared on hide, identity/access change.
- **Diaspora mixed input / accessibility / fast typing:** existing mixed phonetic, composition, emoji, voice recovery and candidate ownership checks rerun; no changes to language ranking, touch layout or haptics. VoiceOver, Dynamic Type, physical latency and actual restricted-host behavior remain unverified.

Executed production Space/cursor methods with an instrumented synthetic proxy: baseline 10/40, patched 43/43 including three additional edge checks. Clipboard and deletion routing assertions failed before, passed after. Full portable suite 589 passed, one skipped (590 total); native click route 49/49 retained. These tests are not physical iPhone acceptance. Mandatory native acceptance: Notes, App Library search, Dot Chat, password/OTP, rapid double-Space and caret drag across hosts, clipboard failure/recovery, and disposable voice-note deletion with active recording guard. No real owner data may be removed during testing.
