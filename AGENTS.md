# AltCanto Board engineering contract

Use the repository's [application map](docs/APP-STRUCTURE.json),
[multimethod input architecture](docs/MULTIMETHOD_INPUT_ARCHITECTURE.md),
and current [QA evidence](docs/qa/) to identify active workflow/state owners
before changing code. The [state workflow audit](docs/state-audit/STATE-WORKFLOW.md)
is useful historical context; verify its claims against the current source.

## Work and acceptance

- Aim substantially above the brief (1,000% quality and 100× speed where
  measurable), not at unsupported numerical claims. Establish intent,
  representative baseline and affected workflows before editing.
- Identify the actual root cause. Keep one owner per operation, reusable
  policies and meaningful comments. Preserve working features, app-wide
  coherence, accessibility, data integrity and recovery. No speculative
  infrastructure for this offline app.
- Compare affected entry points, shared components, related screens, labels,
  focus, gesture priority, loading/saved states, layouts and animation.
  Changes must work through the actual owner, not just an isolated helper.
- Add a failing-before/passing-after regression and rerun the same workload.
  Report exact before/after measurements, data sizes, tradeoffs, test counts
  and untested gaps. A passed source test is not device or release acceptance.
- Use small, cumulative source checkpoints with explicit parent/tree evidence.
  Build and test the exact selected commit and stamp both app/extension.
  Reuse verified pinned assets or regenerate changed assets; check the
  actual packaged bundle. Avoid redundant hosted runs.

## AltCanto-specific invariants

- Preserve installation/upgrade identities (`app.sayboard`,
  `app.sayboard.keyboard`, `group.app.sayboard.shared`, `sayboard://`).
  User defaults, app extension state and SideStore upgrades are compatibility
  requirements, not redesign opportunities.
- Preserve the native-like keyboard layout and one touch/candidate owner.
  No implicit host text replacement: validate the active composition/caret
  and require intentional candidate selection. Treat Cantonese input methods,
  Mandarin script selection, translation and speech as distinct settings.
- Keep typing, emoji and dictionary lookup local, bounded and responsive.
  Do not log or export typed text, conversations or private vocabulary.
  Use licensed, pinned resources and synthetic/disposable test preferences.
- Check keyboard and host surfaces on real iOS when available. Clearly
  distinguish portable Python, standalone native Swift, a physical-device
  build, IPA inspection, simulator UI and actual iPhone acceptance.

<!-- universal-engineering-ethos-reference -->
## Universal Engineering Ethos

Apply [ENGINEERING_ETHOS.md](ENGINEERING_ETHOS.md) as the shared engineering, design, performance and release protocol for every task. Read its working ethos and relevant sections; Sections 6–7 define the mandatory evidence and acceptance gates, and Section 8 applies to all user-experience, interaction, visual and related release changes. Section 8.5 requires human-readable result/action hierarchy, succinct copy with complete critical information, and real-device reading, reflow, accessibility and task-comprehension evidence for new and existing user-visible designs. Keep the existing repository-specific instructions and project architecture/data/platform constraints; the universal protocol does not replace them. Where a working branch predates this protocol, read the current default branch copy without merging unrelated source or modifying historical releases. Use task-appropriate scoped reads and tests, preserve user work, and do not claim a device/published feature is verified from screenshots or compilation alone.
<!-- /universal-engineering-ethos-reference -->
