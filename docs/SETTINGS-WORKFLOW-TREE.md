# AltCanto Board: current app and Settings menu

Generated from `APP-STRUCTURE.json`; edit the JSON and run
`python3 scripts/check-app-structure.py --write`.

Last installed diagnostic baseline: `7b7aa5c5041805783358fbfeb8a38b09a2922ec4` · build 124.
Live main source may include newer changes; this menu is not device verification.

Conditions and initial expansion state appear in parentheses. Descriptions
of dynamic lists describe repeated rows, not extra navigation destinations.

- History
  - Saved voice notes: playback, copy, correction/learning and delete
  - Try your keyboard here (system-selected keyboard; not forced to AltCanto Board)
- Conversation
- Translation
  - Dominant scrollable translation output; bottom Auto/explicit source, target, delay and shared glass composer
- Meetings
  - Search meetings
  - Start a new meeting / Stop and save meeting
  - Recording information and 15-minute audio parts
  - Saved meeting
    - Playback
    - Rename
    - Transcript & Files
    - Delete (confirmation)
  - Transcript & Files
    - Name and notes / Save Name & Notes
    - Combined Transcript / Copy Transcript / Share
    - Saved Audio Parts
- Settings
  - Action Required (incomplete setup or low storage; rows depend on the condition)
    - Complete Setup
    - Low storage warning
  - Purchase section (APPSTORE configuration only)
  - Keyboard
    - Keyboard Type (Microphone Only / Symbols / Alphabet)
    - Microphone Layout (Microphone Only; Default / Compact)
    - Key Order (Alphabet; QWERTY (English) / QWERTZ / German (Ä Ö Ü ß))
    - Long-press delay / Reset long-press delay
    - Keyboard Customization (initially collapsed)
      - Auto-capitalization (Alphabet keyboard)
      - Auto-Correction (Alphabet keyboard)
      - Spell Check (Alphabet keyboard)
      - Double-Space Period (Alphabet keyboard)
      - Learn Touch Boundaries (Alphabet keyboard)
      - Extra Globe Key (off by default)
      - Settings Key
      - Output Key
      - AI Key (runtime toolbar also needs a usable text model)
    - Interactive keyboard preview (tap keys for haptics; extra Globe when enabled) (visible inline; selected layout)
    - Cantonese spelling preference: Hybrid (adaptive) / NewYale (Cantonese phonetic method enabled; default Hybrid; both accept loose phonetic aliases)
  - Speech & AI
    - Language Priority (initially expanded)
      - Preferred Languages: numbered, draggable ordering
      - Any language (empty preference)
      - Unsupported speech-model language warning
    - Active Session
    - Speech Model
      - Speech Models: filtered catalog, selected/download states
      - Advanced: Change Qwen model source
    - Text Model
      - Text Models: language filter, recommendation, selected/download states
      - Check for model updates: official publisher discovery, pinned-only download
      - Explicit vetted model Update / existing model stays selected / legacy notice
    - Dictation (initially collapsed)
      - Auto-Stop
      - Live Dictation
      - Output (initially collapsed)
        - Transcript Cleanup
        - Output Language
        - Include punctuation by language (Separate per-language overrides, previous preference preserved until changed)
        - Tone
        - Language Code (Custom output target; valid code required before Apply; Cancel preserves previous choice)
      - Word Corrections
        - Speech Corrections
          - Edit Cantonese speech corrections
        - Phrase Replacements
          - Edit phrase replacements
    - Rewrite & Translate (initially collapsed)
      - Writing Modes
        - Standard Prompts
        - Custom Prompts / Add Custom Prompt
      - Auto Action (configurable now; requires a downloaded text model to run)
      - Long Press Action (configurable now; requires a downloaded text model to run)
      - Writing Style (initially collapsed)
        - Per-App Style
  - App
    - History & Storage (initially collapsed)
      - Voice Notes
        - Export
        - Delete (confirmation)
      - Meetings
        - Export
        - Delete (confirmation)
      - Corrections & Suggestions
        - Export
        - Delete (confirmation)
      - Keep Voice Notes
      - Export All Data
      - Delete All Data (confirmation)
      - Clear Model Cache (confirmation)
    - App Language
      - Select app interface language
    - Setup & Permissions
      - Conditional setup checklist: microphone, keyboard, Full Access and speech model
    - Diagnostics
      - Permissions and Signing (app/keyboard build stamps and historical probe)
      - Offline Models
      - Audio and Device
      - Live Dictation
      - Functional Tests
        - Refresh all diagnostics
        - Test microphone without saving audio
        - Test ASR and AI cleanup / Stop and transcribe
      - Last Execution Steps
        - Refresh last execution steps
      - Export
        - Cantonese Learning & JSON Export
          - Aggregate Cantonese learning and vocabulary JSON export
        - Copy complete diagnostics
      - Field Diagnostics (Test Build): generic access reasons, no typed text (non-APPSTORE builds; strip off by default)
        - Keyboard field diagnostic strip
        - Input Field Tester
      - Development Traces (non-APPSTORE builds; initially collapsed)
        - Keyboard lifecycle / Feature milestones counts
        - Share Development Diagnostics JSON
        - Copy Development Diagnostics JSON
        - Refresh Diagnostic Counts
        - Clear Development Traces (confirmation)
      - Field Diagnostics Recording (Opt-in, bounded metadata-only recording; upper-left keyboard control; no raw host text)
        - Preview recorded JSON
    - Help
      - Report a problem: GitHub / email
    - Version
    - AltCanto Board · Source on GitHub

## Ownership and known differences

- Active Session has one Settings-home owner; Dictation does not repeat the toggle.
- Keyboard behavior toggles precede the collapsed Keyboard Customization group; that group contains key visibility controls.
- History & Storage is initially collapsed under App; current three categories combine corrections/suggestions and exclude downloaded models. See AB-DOC-003.
- Language order influences supported paths; it does not implement every language or decoder. Qwen speech uses auto-detection.
- Existing download, recommended model and actively selected model are separate. No file replacement or refusal behavior is implied.
- Diagnostics has additional technical controls outside Customization. No cleanup or deletion is authorized by documenting them.
- This map records current source rather than proposed menu changes. Update owners and conditions after bounded source review; regenerate Markdown.
- The native input-mode switch remains available; an optional extra Globe appears in the live keyboard and preview when enabled.
- Swipe drawing UIView mounts only after the active trail has more than one point; this is not a confirmed ink-pad fix.
- Dictation owns Output (cleanup, compact language selection, punctuation, tone) and Word Corrections (speech rules and phrase replacements). Rewrite & Translate owns writing modes, actions and per-app writing style.
- History, Meetings and Settings change using the native tabs only; the custom horizontal page gesture was removed because it conflicted with scrolling and navigation.
- Build #124 is the last confirmed installed diagnostic baseline; subsequent source repairs require a new build and physical iPhone acceptance.
- Source owners and anchor checks are structural contracts; existing reference SHAs are historical, never a reason to rewrite current working code.
- Meetings require a supported speech model but no separate enable switch. Rewrite & Translate is controlled by the Keyboard AI Key and available downloaded model, not by a separate Enabled toggle.
- Automatic clipboard copy is no longer offered; explicit clipboard recovery after changed host inputs remains permitted.
- Custom voice output language uses Apply/Cancel without replacing the saved target on invalid input; clearing the compiled model cache requires confirmation.
- Runtime state architecture: the 44-family model, ownership contracts and seven Globe/haptic/output review areas are in `docs/state-audit/state-machines.json`; diagrams are in `docs/state-audit/STATE-WORKFLOW.md`. Build 199 CI passed; physical acceptance is pending.

Consult `KNOWN-ISSUES.json` for evidence and pending acceptance checks.
