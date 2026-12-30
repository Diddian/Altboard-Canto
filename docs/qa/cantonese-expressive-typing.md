# Expressive roman spelling: candidate-only policy

## Data contract

The existing lexical lookup and literal candidate stay authoritative. Add
`Shared/CantoneseExpressiveTyping.swift` to the Swift source list (the existing
XcodeGen Shared directory group includes it by default).

Call:

```swift
let alternatives = CantoneseExpressiveTyping.expansions(
  for: sourceEdge,
  isAttested: { code in !exactLookup(code).isEmpty },
  recognizesLatin: recognizesLatin
)
```

For each alternative:
- Look up `alternative.code` using the existing source-aware exact aliases.
- When `repetitions > 1`, expand only an attested single-character candidate;
  repeat its canonical tone reading equally, maintain the source provenance,
  and prevent this flag from entering automatic commits.
- Keep the ordinary, unnormalized candidate route. Do not remove word boundaries
  or overwrite the user's composing text. Use each graph edge to handle compact
  informal phrases; do not make a whole-sentence correction based on guessing.
- Preserve the original candidate as a selectable literal, visually
  `literalTitle(raw)`; its insertion value is `raw`, not the quote-decorated
  title.
- Prefer attested 哈 for ha laughter and 屌 for diu elongation if eligible;
  do not generate those when the canonical reading is absent. Prefer attested
  喎 for wor, 得 for dak and 嘛 for ma expressive edges. The owner-attested
  dukkk spelling maps to dak only in this elongated mode; ordinary duk stays
  untouched. Keep punctuation on raw/host paths; do not strip it.

Maximum input 48 ASCII letters per edge, normalized code 24, 16 repetitions,
3 long-vowel runs, no more than 8 collapse combinations. Ordinary canonical
double vowels are untouched. Protected Latin (e.g. soooo, nooo, goood) produces
no expressive conversion. The policy does not infer a phrase meaning and never
edits host text automatically.

## Portable evidence

```
swiftc Shared/CantoneseExpressiveTyping.swift scripts/check-cantonese-expressive-typing.swift -o /tmp/check-expressive
/tmp/check-expressive
```

The injected fixture lexical closure verifies the policy itself, not device or
whole graph outcomes. Native keyboard candidate display, quoting, insertion,
learning and extended sentence graph behavior require the integrated release
tests. No native test is implied by these host checks.
