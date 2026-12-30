# Manual field capture candidate — acceptance contract
Baseline recovered exact #356 831fe7e30cb502240a8f341a1a1ecf3023de2d83 (source archive supplied by root), development-only `!APPSTORE`. INTEGRATE candidate, no release claim.

Owner: KeyboardViewController (host proxy and event lifetime) → in-memory FieldCaptureSession → atomic AppGroup latest JSON → DiagnosticsView preview/share/delete. Keyboard layouts are only controls; alphabetic candidate owner supplies counts, rank and durations. Reuse existing field diagnostics opt-in. No raw typed text, candidate strings, host app identity, screenshot, document ID, credentials, or networking. Report nil/empty/nonempty context availability separately without content. Restricted/credential/specialized fields never record; a weak username composer hint is allowed only as redacted metadata when existing suggestion policy allows it. Stop on field/keyboard disappearance, opt-out, time/count cap.

Predeclared equal weight cases (mandatory *):
1. * Off by default; no recording before deliberate start.
2. * Start/stop records safe schema only, exactly one bounded session, latest local report.
3. * Secure/specialized fields checked against live proxy before reading context; stop without protected sample.
4. * No raw values/identities/automatic upload; metadata only.
5. * Limit 120 seconds/240 events, stop on disappearance/document change; stale async work cannot append after stop.
6. * JSON preview/share/delete, local file protection and error state.
7. Candidate counts/lookup and selected/rejected rank/timings on the alphabetic paths; before/after host presence evidence.
8. Related layouts, controls, existing diagnostics and candidate behavior preserved; native touch/visual gates.
9. * Real iOS host Dot actual input field reproduction + secure field transition; no host screen permission.
10. * Exact native build and upgrade proof.

Portable source and policy tests cannot substitute for iOS UI, host or build checks. No IPA or push requested in this isolated candidate.

## Evidence & handoff
- Linux Swift 6.4.4, `swiftc -swift-version 6 -strict-concurrency=complete -warnings-as-errors Shared/FieldCaptureSession.swift scripts/field-capture/main.swift` (with local module-cache path): 20/20 actual Foundation session/save/decode/delete checks. Baseline has no session type.
- `python3 scripts/test_keyboard_field_capture.py`: 7/7 changed-source wiring checks; baseline 0/7. `python3 -m unittest discover -s scripts -p 'test_keyboard_*.py'`: 84/84 (77 existing + 7 new). Swift parser passes development and APPSTORE variants. Typechecking UIKit/SwiftUI, iPhone layout, actual restricted host behavior, and exact IPA not run.
- Untangle: single controller owner and existing proxy closures, typed report model; candidate owners report count/rank only after native selection/lookup gates. No raw text/app/doc ID persisted. Document ID used exclusively in memory to prevent cross-document capture. App group report atomically replaced on successful stop; existing share sheet cleans its temporary copy. Storage diagnostics classification includes the report. Security is limited to this collector; no claim that unrelated legacy debug logs were audited.
- Current coverage: C1 source only; C2 portable runtime/source; C3 source only; C4 source + schema allowlist; C5 portable bounds + source, real host lifecycle unverified; C6 portable file roundtrip/delete + source, iOS protection/share unverified; C7 source only; C8 existing static tests, rendered UI unverified; C9 blocked; C10 blocked. No 90% acceptance claim. Source candidate **TEST-ONLY / BLOCKED** pending native integration. No build, push or deployed change.
- Native limitation: Alphabetic and Extended toolbar upper-left implemented. Noncompact Microphone Only also has a right-side control. Compact Microphone Only intentionally not modified (center mic/side controls geometry needs a native width test); emoji and LLM prompt screens stop capture when the button disappears. A killed extension before stop discards the in-memory session. Exact source field selection rank, timing and host context availability do not prove the host actually rendered a typed character. User should separately share a screenshot of a synthetic reproduction if needed, not any private text.

Manual test (exact newer build required): Settings → Diagnostics → Field Diagnostics Recording → enable Field recording button. In ChatGPT Dot composer type a synthetic phrase e.g. `hello test` or `nei hou`, watch candidate controls, tap a candidate, move caret; tap red Stop. Tap saved checkmark to request opening the containing app directly to Field Diagnostics, then Preview recorded JSON → Share. If opening is refused by iOS/host, manually return to AltCanto → Diagnostics → Refresh Recording. Repeat in Notes and compare; type in a test password field and confirm no protected samples/recording. Turn button off; ensure regular typing and settings unaffected. Test narrow width, split/accessibility modes, toolbar overflow, emoji/LLM navigation and upgrade, microphone layouts. Delete and confirm refresh shows no recording. Verify actual install build SHA before claiming resolution.

Upper-left correction: each supported toolbar conditionally places the control before the prior first item, preserving all prior control ordering with no extra child when disabled. Saved checkmark requests existing keyboard openURL navigation to a new local Diagnostics settings route, with the Field Diagnostics section first; user still explicitly chooses Share and destination. Deep link contains no report or private data. Actual host opening is unverified.

Rebase gate: preserve #356 verified-non-secure fail-closed access, known-nonsecure weak composer hint context hidden, cached/live access mismatch no context probe, local Latin append-only mutation handling, focus and selection invalidation. Test a pure gate with secure/unknown/eligible/tagged/mismatch/restricted/available cases plus unchanged runtime callbacks; native host tests remain blocked.

Rebased #356 test results: existing keyboard source tests baseline 77/77; exact candidate 84/84 (all 77 previous plus new 7/7); new test suite baseline 0/7. Swift Linux 20/20 including pure access gate; parser passed both development and APPSTORE. Manual conflict resolutions preserved existing field strip and local Latin append-only code, focus and access gate. No source changes to original #356.
