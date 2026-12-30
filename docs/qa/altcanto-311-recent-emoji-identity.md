# AltCanto 311: recent emoji identity
Based on exact #310 b97f21b8980e1d641377a108f0c50e92843969e9. Source candidate only; app/extension identity, permission gates, 24-item cap and native build workflow unchanged.

Previously the storage keys distinguished exact emoji, but showing/inserting recent entries reapplied the current global tone. Different saved tone variants could look and insert identically; the confirmation displayed that remapped glyph even though removal used the exact key. Also, committed selections wrote ordering to disk but the visible array stayed stale until the whole keyboard was reopened.

Now Recent controls use the exact same saved sequence for painting, tapping, VoiceOver and confirmation. A successful tap promotes the inserted entry immediately; a long hold still consumes release and prompts, with a localized VoiceOver Actions hint. Cancelling leaves storage alone. Other categories still use preferred-tone rendering, and skin-tone variant actions are unchanged.
 
- Three new source regressions fail on #310 and pass here. Scoped no-filesystem tests: 49 pass, 2 skip; 3 Swift syntax parses. Full current suite cannot create 52 temporary fixtures in read-only cloud; #310 baseline had 366 pass/3 skip in writable cloud. The older source contract is updated to require reordering only after insertion, never during a hold, while preserving the 24-entry cap.
- Run the platform Foundation fixture: swiftc -swift-version 6 -o /tmp/verify-emoji-recents SayboardKeyboard/EmojiRecentsStore.swift scripts/verify-emoji-recents.swift && /tmp/verify-emoji-recents. Then on iPhone, save 👍, 👍🏽 and 👍🏿; change the global tone; in Recents verify distinct glyphs, VoiceOver names/actions, tap inserts exact and reorders immediately, hold→Cancel preserves state and hold→Remove deletes only the shown variant across reopening. In People and Body, test ordinary tone picker gestures unchanged. No iPhone, XCTest/UI or IPA verification was run for #311.

## Superseded interaction contract (#356 onward)

Persistence of recents is immediate, but the mounted picker grid must NOT reorder when a glyph is selected. Removing a recent leaves its mounted slot empty rather than moving its neighbors; close and reopen to refresh recents. Exact glyph/tone identity remains preserved. #351/#352 changed position on tap; recovered #356 and #357 contain the corrected snapshot behavior. Physical iPhone acceptance is still required. Do not reintroduce immediate visual reordering to satisfy older instructions above.
