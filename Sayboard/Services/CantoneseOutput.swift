import Foundation

enum CantoneseOutput {
  static func normalizeForOutput(
    _ text: String, options: VoiceOutputConfiguration
  ) -> String {
    if options.isSimplifiedChinese {
      return VoiceOutputScriptPolicy.simplify(text)
    }
    switch options.effectiveTarget {
    case .cantonese:
      return CantoneseCorrections.normalizeColloquialSpelling(normalize(text))
    case .traditionalChinese:
      return normalize(text)
    case .custom:
      let code = options.customLanguage.lowercased()
      return ["zh-hant", "zh-hk", "zh-tw"].contains(code) ? normalize(text) : text
    case .original, .english, .german:
      return text
    }
  }

  static func normalizeDictation(
    _ text: String, options: VoiceOutputConfiguration, preferredLanguages: [String]
  ) -> String {
    if options.target == .original {
      return sourceText(text, preferredLanguages: preferredLanguages).text
    }
    return normalizeForOutput(text, options: options)
  }

  /// Display/translation source only. Never write these derived glyphs back into ASR history.
  static func sourceText(
    _ text: String, preferredLanguages: [String]
  ) -> (text: String, isCantonese: Bool) {
    guard hasChineseText(text) else { return (text, false) }
    // A Latin-language preference above Cantonese cannot explain Han output.
    // Where Cantonese competes with Mandarin or Japanese, use the saved priority.
    if let firstHanLanguage = Self.firstHanLanguage(in: preferredLanguages) {
      if LanguagePriority.code(firstHanLanguage) == "yue" {
        return (CantoneseCorrections.normalizeColloquialSpelling(traditionalize(text)), true)
      }
      switch SpeechLanguages.explicitMandarinScript(firstHanLanguage) {
      case "zh-hant": return (traditionalize(text), false)
      case "zh-hans": return (VoiceOutputScriptPolicy.simplify(text), false)
      default: break
      }
    }
    return (text, false)
  }

  private static func firstHanLanguage(in preferredLanguages: [String]) -> String? {
    preferredLanguages.first { ["yue", "zh", "ja"].contains(LanguagePriority.code($0)) }
  }

  /// Matches the same preference order used before corrections. A Latin
  /// choice preceding Mandarin is not a request to give up the selected script.
  static func originalMandarinScript(preferredLanguages: [String]) -> String? {
    Self.firstHanLanguage(in: preferredLanguages).flatMap(SpeechLanguages.explicitMandarinScript)
  }

  struct DictationInferenceSource {
    let text: String
    let knownCantonese: Bool?
    let languageHint: String?
    fileprivate let translates: Bool

    var previewText: String {
      guard self.translates else { return self.text }
      return CantoneseOutput.translationSource(
        self.text, knownCantonese: self.knownCantonese, detectedLanguage: self.languageHint
      ).text
    }
  }

  /// Display script belongs to Same as Spoken, not the source a translator interprets.
  /// Multiple competing Han preferences are not a detection of the spoken language.
  static func sourceForDictation(
    _ text: String, preferredLanguages: [String], target: VoiceOutputTarget
  ) -> DictationInferenceSource {
    if target == .original {
      let source = sourceText(text, preferredLanguages: preferredLanguages)
      let languageHint = preferredLanguages.count == 1 ? preferredLanguages.first : nil
      return .init(text: source.text, knownCantonese: source.isCantonese,
                   languageHint: languageHint, translates: false)
    }
    return sourceForDictationTranslation(text, preferredLanguages: preferredLanguages)
  }

  /// Applied to both the live translation source and History's saved source preview.
  static func sourceForDictationTranslation(
    _ text: String, preferredLanguages: [String]
  ) -> DictationInferenceSource {
    let languageHint = preferredLanguages.count == 1 ? preferredLanguages.first : nil
    let hanLanguages = Set(preferredLanguages.map(LanguagePriority.code).filter {
      ["yue", "zh", "ja"].contains($0)
    })
    let onlyCantoneseHanPreference = hanLanguages.count == 1 && hanLanguages.contains("yue")
    let knownCantonese: Bool? = onlyCantoneseHanPreference && hasChineseText(text) ? true : nil
    return .init(text: text, knownCantonese: knownCantonese, languageHint: languageHint,
                 translates: true)
  }

  /// Normalize a disposable inference copy, without changing history or the selected text.
  /// A known speech language wins; otherwise use the same markers as Live Translate.
  static func translationSource(
    _ text: String, knownCantonese: Bool?, detectedLanguage: String?
  ) -> (text: String, isCantonese: Bool) {
    let isCantonese = knownCantonese ?? (
      ConversationTurnPolicy.sourceLanguage(for: text, detected: detectedLanguage)
        .map(LanguagePriority.code) == "yue"
    )
    return sourceText(text, preferredLanguages: isCantonese ? ["yue"] : [])
  }

  static func normalize(_ text: String) -> String {
    guard hasChineseText(text) else { return text }
    return traditionalize(text)
  }

  private static func traditionalize(_ text: String) -> String {
    text.applyingTransform(StringTransform("Hans-Hant"), reverse: false) ?? text
  }

  private static func hasChineseText(_ text: String) -> Bool {
    let scalars = text.unicodeScalars
    let containsHan = scalars.contains { $0.properties.isIdeographic }
    let containsJapaneseKana = scalars.contains {
      (0x3040...0x30FF).contains($0.value) || (0x31F0...0x31FF).contains($0.value)
        || (0xFF66...0xFF9F).contains($0.value)
    }
    return containsHan && !containsJapaneseKana
  }
}

/// Offline hints for this language pair. Do not edit the transcript or replace
/// a term unconditionally: the intended sense depends on the surrounding turn.
enum CantoneseGermanMeaning {
  private static let grandfatherTerms = ["阿爺", "阿爷", "爺爺", "爷爷", "外公", "阿公", "公公", "祖父", "外祖父", "老爺", "老爷"]
  // Only an unambiguous stand-alone or direct-address expression is eligible for
  // a hard rejection. Brother/leader references can coexist with named entities
  // or other family members; leave those to the contextual prompt instead.
  private static let vocativeDaaiLo = try! NSRegularExpression(
    pattern: #"(?:^|[。！？!?，,；;：:\n])[\t\p{Zs}]*大佬(?:[呀啊阿喂啦喇囉㗎])?[\t\p{Zs}]*(?=$|[。！？!?，,；;：:\n你您])"#
  )
  // Explicit family words only: "Grandpark" and "Opal" are not kinship.
  // Latin boundaries handle code-switching without requiring spaces before Han.
  private static let sourceGrandfather = try! NSRegularExpression(
    pattern: #"(?<![\p{Latin}\p{N}_])(?:grandfathers?|granddads?|grandpas?|grampas?|opas?|opis?|gro(?:ß|ss)v[aä]ter(?:s|n)?)(?![\p{Latin}\p{N}_])"#,
    options: .caseInsensitive
  )
  private static let germanGrandfather = try! NSRegularExpression(
    pattern: #"\b(?:opa|opi|gro(?:ß|ss)v[aä]ter)(?:s|n)?\b"#, options: .caseInsensitive
  )

  private struct RegisterCue {
    let forms: [String]
    let guidance: String
  }

  // Group by communicative intent, not a single literal translation. Keep examples
  // short: these hints run inside the on-device model's existing context window.
  private static let registerCues: [RegisterCue] = [
    .init(forms: ["黐撚線", "痴撚線", "癡撚線", "黐鳩線", "痴鳩線", "黐撚綫", "痴撚綫", "黐撚线", "痴撚线"],
          guidance: "Strong vulgar incredulity or anger: e.g. „Bist du völlig durchgeknallt, verdammt?“ when addressed to someone, or „Das ist doch völlig abgefuckt!“ about a situation. Preserve the stronger register relative to 黐線; neither phrase refers to a wire or line."),
    .init(forms: ["黐線", "痴線", "癡線", "黐綫", "痴綫", "黐线", "痴线"],
          guidance: "Informal surprise or criticism, not necessarily vulgar: e.g. „Spinnst du?“ to someone, „Das ist doch irre!“ about a situation. Choose by context; never translate 線 literally as a line or wire."),
    .init(forms: ["做乜鳩", "做乜撚", "搞乜鳩", "搞乜撚"],
          guidance: "A vulgar question about someone's action, e.g. „Was zum Fick machst du da?“; retain the question and its force. 鳩/撚 are intensifiers here, not body parts."),
    .init(forms: ["仆街", "撲街", "僕街"],
          guidance: "Distinguish a curse of frustration (e.g. „Scheiße!“) from an insult directed at someone (e.g. „Arschloch!“) or literally falling down when the sentence says so. Don't turn the utterance into a literal description of a street."),
    .init(forms: ["唔係掛", "唔係啩", "有冇搞錯", "咪玩啦", "咪玩喇", "吓話"],
          guidance: "Check whether this is rhetorical disbelief, a serious question, or a request to stop joking. Use spoken German such as „Nicht dein Ernst, oder?“ or „Jetzt hör auf!“ only when the context fits."),
  ]
  private static let literalLineContext = ["電話", "电话", "線路", "线路", "電線", "电线", "網線", "网线", "路線", "路线", "條線", "条线", "線索", "线索"]
  private static let literalLineCalque = try! NSRegularExpression(
    pattern: #"\b(?:verrückt\p{L}*|irre\p{L}*|wahnsinnig\p{L}*|bekloppt\p{L}*)\s+(?:Linie|Leitung|Draht|Kabel)\b"#,
    options: .caseInsensitive
  )

  // Spoken variants may split the idiom around a question such as 邊條線.
  // Distinguish teasing/anger from an actual electrical or connectivity question.
  private static let splitLineIdiom = try! NSRegularExpression(
    pattern: #"[黐痴癡](?:[撚鳩])?(?:咗|著|着|去|住|係)?(?:邊|边)(?:一)?條[線綫线]"#
  )
  private static let technicalLineContext = ["電話", "电话", "線路", "线路", "電線", "电线", "網線", "网线", "路線", "路线", "插頭", "布線", "接駁", "光纖", "短路"]
  private static let germanLineOrRoute = try! NSRegularExpression(
    pattern: #"\b(?:leitung|kabel|draht|linie|weg|route)(?:en|e|s)?\b"#, options: .caseInsensitive
  )

  private static func hasSplitLineIdiom(_ source: String) -> Bool {
    !technicalLineContext.contains(where: source.contains) && matches(splitLineIdiom, in: source)
  }

  static func avoidsLiteralCalque(source: String, output: String, enabled: Bool) -> Bool {
    guard enabled else { return true }
    if hasSplitLineIdiom(source) {
      return !matches(germanLineOrRoute, in: output)
    }
    guard registerCues.prefix(2).contains(where: { $0.forms.contains(where: source.contains) }),
          !literalLineContext.contains(where: source.contains) else { return true }
    return !matches(literalLineCalque, in: output)
  }

  static func promptHint(source: String, enabled: Bool, retry: Bool) -> String {
    guard enabled else { return "" }
    var hint = """
      Write idiomatic spoken German. Keep the speaker's stance and address; do not make a grammatical calque. Distinguish Cantonese sentence particles from literal words. Preserve the force of a question, surprise or annoyance through normal German wording, and keep the original negation.
      """
    if source.contains("大佬") {
      hint += """
       Interpret 大佬 in context: as direct informal address, use a natural equivalent such as „Mann“, „Alter“, or „Komm schon“, depending on tone. If it actually refers to an older brother, use „älterer Bruder“; in a leadership context it may mean „Boss“. It never means „Großvater“ by itself.
      """
    }
    if hasSplitLineIdiom(source) {
      hint += " The split colloquial expression 黐（撚）咗邊條線 is a rhetorical way to ask if someone is out of their mind, not a question about a line, wire or route. Use natural German such as „Spinnst du eigentlich?“ or, when vulgar, „Bist du völlig durchgeknallt, verdammt?“"
    }
    let cues = registerCues.filter { $0.forms.contains(where: source.contains) }
    if !cues.isEmpty {
      hint += " Match the speaker's register and keep genuinely colloquial Hong Kong expressions idiomatic in German. Do not invent swearing or soften marked swearing."
      for cue in cues.prefix(3) { hint += "\n" + cue.guidance }
    }
    if retry {
      hint += " Check German verb placement and clauses before returning only the translation."
    }
    return hint
  }

  static func preservesKinship(source: String, output: String, enabled: Bool) -> Bool {
    guard enabled, matches(vocativeDaaiLo, in: source),
          !grandfatherTerms.contains(where: source.contains),
          !matches(sourceGrandfather, in: source) else { return true }
    return !matches(germanGrandfather, in: output)
  }

  private static func matches(_ expression: NSRegularExpression, in text: String) -> Bool {
    expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }
}

/// Quality gates for generated spoken Cantonese, not raw speech-recognition text.
enum CantoneseTranslationQuality {
  static func applies(to options: VoiceOutputConfiguration) -> Bool {
    options.effectiveTarget == .cantonese
  }

  static func hint(
    source: String, retry: Bool, sourceLanguage: String? = nil,
    register: VoiceOutputRegister = .faithful
  ) -> String {
    var instruction = """
      Translate into natural Hong Kong Cantonese (Traditional Chinese). Keep it spoken unless the requested \
      register is formal. Do not copy source clauses, add fillers, repeat characters or answer a question. \
      Keep a question a question and alternatives a choice. Preserve names, amounts, negation and tone.
      """
    if sourceLanguage.map(LanguagePriority.code) == "de" {
      instruction += " Preserve German politeness (du/Sie) and the emotion of particles like doch, mal and eben; do not translate those particles word for word. Keep quoted names intact."
      if register != .formal {
        instruction += " Use Cantonese grammar, not Mandarin in Traditional characters. For informal disbelief, „Ist das dein Ernst?“ can be 「你講真㗎？」. Match the context; do not make a neutral question ruder."
      }
    }
    if FoodOrderingChoice.hasSourceChoice(source, sourceLanguage: sourceLanguage, targetLanguage: "yue") {
      instruction += " In ordering food, dine-in and takeaway are 「喺度食」 and 「拎走」. Use 「定係」 to ask which one."
    }
    if retry {
      instruction += " Keep each source sentence complete. Do not copy ordinary source words. Names or technical terms may stay unchanged."
    }
    return instruction
  }

  static func usable(
    _ output: String, source: String, enabled: Bool,
    register: VoiceOutputRegister = .faithful, sourceLanguage: String? = nil
  ) -> Bool {
    guard enabled else { return true }
    // A numeric-only output is legal for other utterances, not when it has
    // dropped both explicitly spoken ordering alternatives.
    guard FoodOrderingChoice.preserves(source: source, output: output, sourceLanguage: sourceLanguage, targetLanguage: "yue") else { return false }
    guard output.count <= max(32, min(320, source.count * 3 + 12)) else { return false }
    let stream = output.unicodeScalars.filter {
      !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.punctuationCharacters.contains($0)
    }
    let han = stream.filter { $0.properties.isIdeographic }
    if han.isEmpty {
      // Preserve bare amounts/IDs composed of numbers, punctuation and spaces.
      return stream.allSatisfy { CharacterSet.decimalDigits.contains($0) }
    }
    let normalized = Array(stream)
    for length in 1...4 {
      let repeats = length == 1 ? 6 : 4
      let span = length * repeats
      guard normalized.count >= span else { continue }
      for start in 0...(normalized.count - span) {
        guard normalized[start].properties.isIdeographic else { continue }
        if (length..<span).allSatisfy({ normalized[start + $0] == normalized[start + $0 % length] }) {
          return false
        }
      }
    }
    if register != .formal && !hasSpokenRegister(output, source: source) { return false }
    return true
  }

  // Do not guess dialect from only one shared written expression. Reject an
  // otherwise unmarked sentence only when two distinct Mandarin grammar signals
  // agree. Preserve genuine code-switching and quoted names, not generated quotes.
  private static let writtenGrammarGroups = [
    ["我們", "我们", "你們", "你们", "他們", "他们", "她們", "她们"],
    ["沒有", "没有", "並不", "并不", "不會", "不会", "不想"],
    ["什麼", "什么", "怎麼", "怎么", "哪裡", "哪里"],
    ["現在", "现在", "剛才", "刚才", "今天", "明天", "昨天"]
  ]
  private static let spokenGrammar = [
    "哋", "喺", "冇", "唔", "佢", "嘅", "咗", "啲", "畀", "而家",
    "嚟", "嘢", "嗰", "咩", "㗎", "咁", "點解", "邊度", "聽日", "听日"
  ]
  private static let quotePattern = try! NSRegularExpression(
    pattern: #"[「『“„"]([^」』“”"\r\n]{2,120})[」』“”"]"#
  )

  private static func hasSpokenRegister(_ output: String, source: String) -> Bool {
    guard hasUnmarkedWrittenSentence(output) else { return true }
    let sourceQuotes = Self.quotePattern.matches(
      in: source, range: NSRange(source.startIndex..., in: source)
    ).compactMap { match -> String? in
      Range(match.range(at: 1), in: source).map { String(source[$0]) }
    }
    let preservedQuotes = Set(sourceQuotes)
    guard !preservedQuotes.isEmpty else { return false }
    let comparable = NSMutableString(string: output)
    let matchingQuotes = Self.quotePattern.matches(
      in: output, range: NSRange(output.startIndex..., in: output)
    )
    for match in matchingQuotes.reversed() {
      guard let content = Range(match.range(at: 1), in: output),
            preservedQuotes.contains(String(output[content])) else { continue }
      comparable.replaceCharacters(in: match.range, with: " ")
    }
    return !hasUnmarkedWrittenSentence(comparable as String)
  }

  private static func hasUnmarkedWrittenSentence(_ text: String) -> Bool {
    text.split(whereSeparator: { "。！？!?；;\n".contains($0) }).contains { sentence in
      guard !Self.spokenGrammar.contains(where: { sentence.contains($0) }) else { return false }
      return Self.writtenGrammarGroups.lazy.filter { group in
        group.contains(where: { sentence.contains($0) })
      }.prefix(2).count == 2
    }
  }

}

/// Narrow semantic omission check for explicit food-ordering alternatives.
/// Do not force particular wording, infer unrelated clauses, or edit the source.
enum FoodOrderingChoice {
  private static let deDineIn = try! NSRegularExpression(
    pattern: #"\b(?:hier(?:\s*essen)?|vor\s+ort|im\s+(?:restaurant|lokal|laden))\b"#, options: .caseInsensitive
  )
  // Require an explicit food context on the source side. The output may use
  // abbreviated ordering language like "Hier oder zum Mitnehmen?".
  private static let deSourceDineIn = try! NSRegularExpression(
    pattern: #"\b(?:hier\s*essen|vor\s+ort\s+essen|im\s+(?:restaurant|lokal)\s+essen|hier(?=\s+oder\s+zum\s+mitnehmen\b))\b"#, options: .caseInsensitive
  )
  private static let deTakeaway = try! NSRegularExpression(
    pattern: #"\b(?:mitnehmen|mit\s+nach\s+hause\s+nehmen|au(?:ß|ss)er\s+haus)\b"#, options: .caseInsensitive
  )
  private static let deAlternative = try! NSRegularExpression(
    pattern: #"\boder\b"#, options: .caseInsensitive
  )
  private static let enDineIn = try! NSRegularExpression(
    pattern: #"\b(?:for\s+here|eat(?:ing)?[ -]in|dine[ -]in|dining[ -]in|eat(?:ing)?\s+here)\b"#, options: .caseInsensitive
  )
  private static let enTakeaway = try! NSRegularExpression(
    pattern: #"\b(?:to[ -]go|take[ -]?away|take[ -]?out|take(?:\s+it)?\s+home)\b"#, options: .caseInsensitive
  )
  private static let enAlternative = try! NSRegularExpression(
    pattern: #"\bor\b"#, options: .caseInsensitive
  )
  private static let yueDineIn = try! NSRegularExpression(
    pattern: #"(?:堂食|店[內内](?:用餐|食|吃)|餐[廳厅](?:用餐|食|吃)|在[這这](?:[裡里裏]|[兒儿])(?:吃|用餐)|喺(?:[呢依]度|度)(?:食|用餐)|(?:留低|坐低|即場|即场)(?:食|用餐))"#
  )
  private static let yueTakeaway = try! NSRegularExpression(
    pattern: #"(?:拎走|攞走|[帶带]走|外[賣卖帶带]|打包|[拎攞帶带]返屋企(?:食|吃))"#
  )
  private static let yueAlternative = try! NSRegularExpression(
    pattern: #"(?:定[係系]|或者|抑或|[還还]是|(?<![決决肯一設设固規规指預预穩稳暫暂淡])定(?![要義义律額额期]))"#
  )

  private static func hasTerms(_ text: String, language: String, isSource: Bool = false) -> Bool {
    let patterns: [NSRegularExpression]
    switch language {
    case "de": patterns = [isSource ? deSourceDineIn : deDineIn, deTakeaway, deAlternative]
    case "en": patterns = [enDineIn, enTakeaway, enAlternative]
    case "yue": patterns = [yueDineIn, yueTakeaway, yueAlternative]
    default: return false
    }
    // A disconnected mention in another sentence is not an alternative.
    return text.split(whereSeparator: { "。！？!?；;\r\n.".contains($0) }).contains { clause in
      let value = String(clause)
      return patterns.allSatisfy { $0.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil }
    }
  }

  static func hasSourceChoice(_ source: String, sourceLanguage: String?, targetLanguage: String) -> Bool {
    let sourceCode = sourceLanguage.map(LanguagePriority.code)
    switch targetLanguage {
    case "yue":
      // A clearly expressed English/German choice may be detected by its actual
      // terms if recognition has no language label. Do not reclassify other languages.
      if let sourceCode { return ["de", "en"].contains(sourceCode) && hasTerms(source, language: sourceCode, isSource: true) }
      return hasTerms(source, language: "de", isSource: true) || hasTerms(source, language: "en", isSource: true)
    case "de", "en":
      return sourceCode == "yue" && hasTerms(source, language: "yue")
    default: return false
    }
  }

  static func preserves(source: String, output: String, sourceLanguage: String?, targetLanguage: String) -> Bool {
    guard hasSourceChoice(source, sourceLanguage: sourceLanguage, targetLanguage: targetLanguage) else { return true }
    guard hasTerms(output, language: targetLanguage) else { return false }
    if targetLanguage == "yue" {
      // Preserve the prior protection against copying an untranslated German
      // alternative, while allowing normal code-switching elsewhere.
      let lower = output.lowercased()
      return !lower.contains("mitnehmen") && !lower.contains("hier essen")
        && !lower.contains("hieressen") && !lower.contains("vor ort essen")
    }
    return true
  }
}
