import SwiftUI
import UIKit

struct AlphabeticKeyboardLayout: View {
  let proxy: KeyboardProxy
  @ObservedObject var keyboardState: KeyboardState

  @AppStorage(
    SharedKey.keyboardLetterArrangement,
    store: UserDefaults(suiteName: AppGroup.identifier)
  )
  private var arrangementRaw = LetterKeyArrangement.qwertz.rawValue
  @AppStorage(
    SharedKey.keyboardAutoCapitalizationEnabled,
    store: UserDefaults(suiteName: AppGroup.identifier)
  )
  private var autoCapitalize = true

  #if !APPSTORE
  @AppStorage(SharedKey.keyboardFieldDiagnostics, store: AppGroup.sharedDefaults)
  private var fieldDiagnosticsEnabled = false
  #endif

  @State private var page = AlphabeticPage.letters
  @State private var showsEmojiPage = false
  @State private var emojiReturnPage = AlphabeticPage.letters
  @State private var lastInputWasSymbol = false
  @State private var shiftActive = true
  @State private var capsLock = false
  @State private var lastShiftTap: Date?
  @AppStorage(
    SharedKey.keyboardChineseInputMode,
    store: UserDefaults(suiteName: AppGroup.identifier)
  )
  private var chineseModeRaw = ChineseInputMode.phonetic.rawValue
  @AppStorage(SharedKey.keyboardChineseInputModeCycle, store: UserDefaults(suiteName: AppGroup.identifier))
  private var chineseModeCycleRaw = ChineseInputMode.defaultCycleRaw
  @AppStorage(SharedKey.keyboardChineseInputModeLocked, store: UserDefaults(suiteName: AppGroup.identifier))
  private var chineseModeLocked = false
  @AppStorage(SharedKey.keyboardAutoCorrectionEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var autoCorrectionEnabled = false
  @AppStorage(SharedKey.keyboardSpellCheckingEnabled, store: UserDefaults(suiteName: AppGroup.identifier))
  private var spellCheckingEnabled = false
  @AppStorage(HongKongShorthand.enabledKey, store: AppGroup.sharedDefaults)
  private var hongKongShorthandEnabled = false
  @AppStorage(HongKongShorthand.ambiguousEnabledKey, store: AppGroup.sharedDefaults)
  private var hongKongAmbiguousShorthandEnabled = false
  @State private var typedHongKongShorthand: HongKongShorthand.TypedTrigger?
  @State private var shapeBuffer = ""
  @State private var shapeLatinBuffer = ""
  @State private var shapeCandidates = [ChineseShapeCandidate]()
  @State private var expandedShapeCandidates = [ChineseShapeCandidate]()
  @State private var shapeHostAnchor: String?
  @State private var unmatchedShapeLiteralCaret: ChineseShapeBoundaryPolicy.Caret?
  @State private var composition = JyutpingComposition()
  @State private var candidates = [JyutpingCandidate]()
  @State private var candidateLookupSpelling = ""
  @State private var exactPhraseSpelling: String?
  @State private var recognizedLatinSpelling: String?
  @State private var expandedCandidates = [JyutpingCandidate]()
  private struct HeldSpelling: Equatable {
    let word: String
    let readings: [String]
    let proposed: String
    let caret: ChineseShapeBoundaryPolicy.Caret
    let anchor: CGRect
  }
  @State private var heldSpelling: HeldSpelling?
  @State private var editingSpelling = false
  private struct VocabularyRequest: Equatable {
    let spelling: String
    let caret: ChineseShapeBoundaryPolicy.Caret
  }
  @State private var vocabularyRequest: VocabularyRequest?
  @State private var expandedLatinSuggestions = [LatinWordSuggestion]()
  @State private var showsCandidateGrid = false
  @State private var activeLatinWord: String?
  @State private var typingEmojiIndexReady = false
  @State private var latinSuggestions = [LatinWordSuggestion]()
  @State private var swipeAlternatives = [String]()
  @State private var swipeCaret: ChineseShapeBoundaryPolicy.Caret?
  @StateObject private var swipeTrail = SwipeTrailState()
  @State private var nextCantoneseWords = [String]()
  @State private var nextLatinWords = [LatinWordSuggestion]()
  @State private var nextCantoneseCaret: ChineseShapeBoundaryPolicy.Caret?
  @State private var nextLatinCaret: ChineseShapeBoundaryPolicy.Caret?
  @State private var nextChineseQuoteCloses = false
  private let swipeTypingEnabled = true
  @State private var contextualLatinPhrase: LatinPhraseSuggestionPolicy.Match?
  @State private var contextualPhraseAnchor: String?
  @State private var contextualPhraseEpoch: UUID?
  @State private var latinRefreshTask: Task<Void, Never>?
  @State private var cantoneseRefreshTask: Task<Void, Never>?
  @State private var cursorRefreshTask: Task<Void, Never>?
  @State private var isCursorTracking = false
  @AppStorage(
    SharedKey.keyboardAdaptiveTouchEnabled,
    store: UserDefaults(suiteName: AppGroup.identifier)
  )
  private var adaptiveTouchEnabled = false

  private var arrangement: LetterKeyArrangement {
    LetterKeyArrangement(rawValue: self.arrangementRaw) ?? .qwertz
  }

  private var showsSpellingCorrections: Bool {
    self.spellCheckingEnabled && !self.keyboardState.hostInputTraits.disallowsAutoCorrection
  }

  private var explicitLatinSpellCheckingEnabled: Bool {
    self.spellCheckingEnabled && self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions
  }

  private var offersCantonese: Bool {
    InputMethodCatalog.isAvailable(
      for: SharedSettings().preferredTypingLanguages,
      asciiOnly: self.keyboardState.hostInputTraits.usesASCIITypingOnly
    )
  }

  private var chineseModeCycle: [ChineseInputMode] {
    ChineseInputMode.cycleModes(self.chineseModeCycleRaw)
  }

  private var chineseMode: ChineseInputMode {
    guard self.offersCantonese else { return .phonetic }
    return ChineseInputMode.effectiveMode(stored: self.chineseModeRaw, enabled: self.chineseModeCycle)
  }

  private var usesShapeMode: Bool {
    !self.keyboardState.hostInputTraits.usesASCIITypingOnly
      && self.chineseMode.usesShapeTable && self.page == .letters
  }

  private var shapeDisplay: String {
    self.chineseMode == .stroke
      ? ChineseStrokeKeys.glyphs(for: self.shapeBuffer)
      : self.shapeBuffer.uppercased()
  }

  private var usesChinesePunctuation: Bool {
    !Set(SharedSettings().preferredTypingLanguages).isDisjoint(with: ["yue", "zh"])
  }

  private var isChineseSymbolsPage: Bool {
    self.page == .symbols && self.usesChinesePunctuation
  }

  private var smartChineseQuote: String {
    self.nextChineseQuoteCloses ? "」" : "「"
  }

  private var isLatinGrid: Bool {
    self.page == .letters && !self.usesShapeMode && self.activeLatinWord != nil
      && (!self.offersCantonese || self.composition.isEmpty
        || self.recognizedLatinSpelling == self.composition.buffer
        || (self.candidateLookupSpelling == self.composition.buffer
          && self.candidates.isEmpty))
  }

  private var trackedTextMatches: Bool {
    LiveCantoneseSafety.matches(
      buffer: self.composition.buffer,
      hostContext: self.proxy.documentContextBeforeInput()
    )
  }

  private var chrome: KeyboardChromeMetrics {
    KeyboardChromeMetrics(keyboardState: self.keyboardState)
  }

  private static let rowSpacing = KeyboardLayoutGeometry.alphabetRowSpacing
  private static let edgeInset = KeyboardLayoutGeometry.alphabetEdgeInset
  private static let secondInset = KeyboardLayoutGeometry.alphabetSecondInset
  private static let specialGap = KeyboardLayoutGeometry.alphabetSpecialGap

  private var fieldDiagnosticLines: [String]? {
    #if !APPSTORE
    guard self.fieldDiagnosticsEnabled, self.page == .letters else { return nil }
    let context = self.proxy.fieldDiagnosticContext()
    if let hidden = context.hiddenLines { return hidden }
    guard let traits = self.keyboardState.hostInputTraits.fieldDiagnosticTraits,
          case let .available(before, after, selection) = context else {
      return KeyboardFieldDiagnosticContext.restrictedCached.hiddenLines
    }
    let host = self.keyboardState.hostInputTraits
    func bit(_ value: Bool) -> Int { value ? 1 : 0 }
    let anchor = self.activeLatinWord.map { self.proxy.explicitLatinAnchor($0) != nil } ?? false
    // Keep an actual configured locale tag (including its region/script if
    // provided), but never render arbitrary defaults as diagnostic text.
    let language = SharedSettings().preferredTypingLanguages.compactMap { value -> String? in
      let parts = value.replacingOccurrences(of: "_", with: "-").split(separator: "-")
      guard let first = parts.first, (2...3).contains(first.count),
            first.allSatisfy({ $0.isASCII && $0.isLetter }),
            parts.count <= 3,
            parts.dropFirst().allSatisfy({ part in
              ((2...4).contains(part.count) && part.allSatisfy { $0.isASCII && $0.isLetter })
                || (part.count == 3 && part.allSatisfy { $0.isASCII && $0.isNumber })
            }) else { return nil }
      return parts.joined(separator: "-")
    }.prefix(3).joined(separator: "/")
    return [
      traits,
      "\(bit(host.allowsManualTextSuggestions)) · \(bit(host.allowsExplicitLatinTextSuggestions)) · \(bit(host.showsAutoFillBar)) · \(bit(self.explicitLatinSpellCheckingEnabled))",
      "\(language) · \(self.chineseMode.rawValue) · \(bit(self.isLatinGrid))",
      "\(bit(self.showsTypingCandidateStrip)) · \(bit(self.activeLatinWord != nil)) · \(self.latinSuggestions.count) · \(bit(anchor))",
      "\(bit(before)) · \(bit(after)) · \(bit(selection))"
    ]
    #else
    return nil
    #endif
  }

  var body: some View {
    VStack(spacing: 0) {
      if self.showsEmojiPage {
        EmojiKeyboardView(
          proxy: self.proxy,
          keyboardState: self.keyboardState,
          onAlphabet: { self.closeEmojiPage(returningTo: .letters) },
          onNumbers: { self.closeEmojiPage(returningTo: .numbers) },
          onClose: { self.closeEmojiPage(returningTo: self.emojiReturnPage) },
          onInsertEmoji: { self.insertEmoji($0) }
        )
      } else {
      self.toolbar
        .padding(.top, KeyboardLayoutGeometry.alphabetToolbarTopInset.kbScaled)
        .padding(.bottom, KeyboardLayoutGeometry.alphabetToolbarBottomInset.kbScaled)
      Group {
        if self.page == .letters && self.usesShapeMode && self.chineseMode == .stroke {
          ChineseStrokeGrid(
            proxy: self.proxy,
            onStroke: { self.appendShapeCode($0) },
            onPunctuation: { self.insertShapePunctuation($0) },
            onDelete: {
              guard !self.shapeBuffer.isEmpty else { return false }
              self.deleteShapeStroke()
              return true
            },
            onHostDeletion: { self.handleHostDeletion() }
          )
          .onAppear {
            FeatureDiagnostics.record(.keyboardRender, .strokeGridMounted)
          }
        } else {
          VStack(spacing: 0) {
            self.firstKeyRow
              .frame(height: KeyboardChromeMetrics.keyHeight + Self.rowSpacing.kbScaled / 2,
                     alignment: .top)
            self.secondKeyRow
              .frame(height: KeyboardChromeMetrics.keyHeight + Self.rowSpacing.kbScaled,
                     alignment: .center)
            self.thirdKeyRow
              .frame(height: KeyboardChromeMetrics.keyHeight + Self.rowSpacing.kbScaled / 2,
                     alignment: .bottom)
          }
          .id(self.keyboardState.keyboardTouchRowsRecoveryRevision)
          .overlay {
            if self.page == .letters && self.swipeTypingEnabled
              && self.chineseMode == .phonetic {
              SwipeTrailOverlay(trail: self.swipeTrail)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onAppear {
                  FeatureDiagnostics.record(.keyboardRender, .trailOverlayMounted)
                }
            }
          }
        }
      }
      .frame(height: 3 * KeyboardChromeMetrics.keyHeight
        + 2 * Self.rowSpacing.kbScaled)

      KeyboardBottomRow(
        proxy: self.proxy,
        metrics: self.chrome,
        keyboardState: self.keyboardState,
        alphabeticModeLabel: self.page == .letters ? "?123" : "ABC",
        onAlphabeticModeSwitch: { self.toggleNumberPage() },
        onEmojiAction: { self.openEmojiPage() },
        showsAlphabetIndicator: self.page == .letters,
        onSpaceAction: { self.handleSpace() },
        onShortcutAction: { self.handleCharacter($0) },
        onReturnAction: { self.handleReturn() },
        onCursorTrackingBegan: { self.beginCursorTracking() },
        onCursorTrackingEnded: { self.endCursorTracking() },
        fieldDiagnosticLines: self.fieldDiagnosticLines
      )
      .padding(.top, Self.rowSpacing.kbScaled)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .overlay(alignment: .top) {
      if !self.showsEmojiPage, self.showsCandidateGrid,
         !self.keyboardState.hostInputTraits.showsAutoFillBar,
         (!self.expandedCandidates.isEmpty || !self.expandedShapeCandidates.isEmpty
           || !self.expandedLatinSuggestions.isEmpty),
         self.page == .letters {
        Group {
          if self.usesShapeMode {
            self.expandedShapeCandidateGrid
          } else if self.isLatinGrid {
            self.expandedLatinCandidateGrid
          } else {
            self.expandedCandidateGrid
          }
        }
          .padding(.top, (
            KeyboardLayoutGeometry.alphabetToolbarTopInset
            + KeyboardLayoutGeometry.keyHeight
            + KeyboardLayoutGeometry.alphabetToolbarBottomInset
          ).kbScaled)
          .zIndex(10)
      }
    }
    .accessibilityHidden(self.editingSpelling || self.vocabularyRequest != nil)
    .overlay(alignment: .top) {
      if let request = self.vocabularyRequest {
        CantoneseVocabularyPad(spelling: request.spelling, onSave: {
          self.saveVocabulary($0, request: request)
        }, onCancel: { self.vocabularyRequest = nil })
          .padding(.horizontal, 5.kbScaled)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
          .background(Color(uiColor: KeyboardPalette.backdrop))
          .contentShape(Rectangle())
          .zIndex(20)
      } else if let held = self.heldSpelling {
        if self.editingSpelling {
          CantonesePersonalSpellingPad(word: held.word, canonical: held.readings[0],
            spelling: held.proposed, onSave: { self.saveHeldSpelling($0, held: held) },
            onCancel: self.dismissHeldSpelling)
            .padding(.horizontal, 5.kbScaled)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Color(uiColor: KeyboardPalette.backdrop))
            .contentShape(Rectangle())
            .zIndex(20)
        } else {
          CantoneseSpellingTooltipLayout(anchor: held.anchor) {
            self.heldSpellingTooltip(held)
          }
          .allowsHitTesting(false)
          .zIndex(20)
        }
      }
    }
    .coordinateSpace(name: "cantonese-keyboard-content")
    .onAppear {
      FeatureDiagnostics.record(.keyboardRender, .layoutMounted)
      self.isCursorTracking = false
      self.applyHostKeyboardLayout()
      self.syncExpectedLetterRows()
    }
    .task {
      await EmojiCatalog.prepareTypingSuggestions()
      if !Task.isCancelled { self.typingEmojiIndexReady = true }
    }
    .onChange(of: self.page) { _, _ in
      self.dismissHeldSpelling()
      self.vocabularyRequest = nil
      self.syncExpectedLetterRows()
    }
    .onChange(of: self.showsEmojiPage) { _, _ in
      self.dismissHeldSpelling()
      self.vocabularyRequest = nil
      self.syncExpectedLetterRows()
    }
    .onChange(of: self.keyboardState.documentEpoch) { _, _ in
      self.dismissHeldSpelling()
      self.vocabularyRequest = nil
      self.typedHongKongShorthand = nil
      self.clearComposition()
      self.clearShapeComposition()
      self.latinRefreshTask?.cancel()
      self.cantoneseRefreshTask?.cancel()
      self.cursorRefreshTask?.cancel()
      self.swipeAlternatives.removeAll()
      self.swipeCaret = nil
      self.clearCantoneseContinuations()
      self.clearLatinContinuations()
      self.latinSuggestions.removeAll()

      self.swipeTrail.clear()
    }
    .onChange(of: self.keyboardState.keyboardAppearanceRevision) { _, _ in
      self.dismissHeldSpelling()
      self.vocabularyRequest = nil
      if self.showsEmojiPage {
        self.showsEmojiPage = false
        FeatureDiagnostics.record(.keyboardEmoji, .cancelled)
      }
      self.isCursorTracking = false
      self.cursorRefreshTask?.cancel()
      self.swipeTrail.clear()
    }
    .onChange(of: self.keyboardState.hostInputTraits.keyboardType) { _, _ in
      self.dismissHeldSpelling()
      self.vocabularyRequest = nil
      self.applyHostKeyboardLayout()
    }
    .onChange(of: self.keyboardState.hostInputTraits.contentType) { _, _ in
      self.dismissHeldSpelling()
      self.vocabularyRequest = nil
      self.applyHostKeyboardLayout()
    }
    .onChange(of: self.keyboardState.hostInputTraits.showsAutoFillBar) { _, _ in
      self.dismissHeldSpelling()
      self.vocabularyRequest = nil
      self.dismissCandidates()
    }
    .onChange(of: self.keyboardState.hostInputTraits.autocapitalizationType) { _, _ in
      self.refreshAutomaticShift()
    }
    .onChange(of: self.chineseMode) { _, _ in
      self.dismissHeldSpelling()
      self.vocabularyRequest = nil
      self.syncExpectedLetterRows()
      self.clearComposition()
      self.clearShapeComposition()
      self.clearCantoneseContinuations()
      self.clearLatinContinuations()
      self.swipeTrail.clear()
      self.updateCandidates()
    }
    .onChange(of: SharedSettings().preferredTypingLanguages) { previous, current in
      self.vocabularyRequest = nil
      self.latinRefreshTask?.cancel()
      self.cantoneseRefreshTask?.cancel()
      // Changing Latin suggestions doesn't change the meaning of an ongoing Yue code.
      if InputMethodCatalog.shouldResetComposition(
        from: previous, to: current,
        asciiOnly: self.keyboardState.hostInputTraits.usesASCIITypingOnly
      ) {
        self.clearComposition()
        self.clearShapeComposition()
      }
      self.clearCantoneseContinuations()
      self.clearLatinContinuations()
      self.expandedLatinSuggestions.removeAll()
      self.swipeAlternatives.removeAll()
      self.swipeCaret = nil
      self.swipeTrail.clear()
      self.syncExpectedLetterRows()
      self.updateCandidates()
    }
    .onChange(of: self.autoCapitalize) { _, _ in self.refreshAutomaticShift() }
    .onChange(of: self.keyboardState.textContextRevision) { _, _ in
      if let request = self.vocabularyRequest, request.caret != self.proxy.shapeLiteralCaret() {
        self.vocabularyRequest = nil
      }
      if let held = self.heldSpelling, held.caret != self.proxy.shapeLiteralCaret() {
        self.dismissHeldSpelling()
      }
      if !self.swipeAlternatives.isEmpty && !self.hasOwnedSwipeContext(self.swipeCaret) {
        self.clearSwipeAlternatives()
      }
      if !self.nextCantoneseWords.isEmpty &&
          !self.matchesContinuationCaret(self.nextCantoneseCaret) {
        self.clearCantoneseContinuations()
      }
      if !self.nextLatinWords.isEmpty && !self.matchesContinuationCaret(self.nextLatinCaret) {
        self.clearLatinContinuations()
      }
      if !self.shapeBuffer.isEmpty &&
         self.shapeHostAnchor != self.proxy.documentContextBeforeInput() {
        self.clearShapeComposition()
      }
      if !self.composition.isEmpty && !self.trackedTextMatches {
        self.clearComposition()
      }
      self.refreshAutomaticShift()
      self.updateCandidates()
    }
    .onDisappear {
      self.dismissHeldSpelling()
      self.vocabularyRequest = nil
      self.keyboardState.expectsAlphabeticTouchRows = false
      self.isCursorTracking = false
      self.clearShapeComposition()
      self.swipeTrail.clear()
      self.latinRefreshTask?.cancel()
      self.cursorRefreshTask?.cancel()
      self.activeLatinWord = nil
      self.swipeAlternatives.removeAll()
      self.swipeCaret = nil
      self.clearCantoneseContinuations()
      self.clearLatinContinuations()
      self.latinSuggestions.removeAll()
      self.composition.clear()
      self.candidates.removeAll()
      self.expandedCandidates.removeAll()
      self.candidateLookupSpelling = ""
      self.showsCandidateGrid = false
    }
  }

  private var showsLetterCandidates: Bool {
    self.page == .letters && !self.keyboardState.showsVoiceStatus
  }

  private var committedTypingEmoji: EmojiTypingIndex.Match? {
    guard self.typingEmojiIndexReady, self.showsLetterCandidates, !self.isCursorTracking,
          self.composition.isEmpty, self.shapeBuffer.isEmpty,
          !self.keyboardState.hostInputTraits.disallowsAutoCorrection else { return nil }
    return EmojiCatalog.typingMatch(before: self.proxy.documentContextBeforeInput())
  }

  private func typingEmojiCell(_ match: EmojiTypingIndex.Match, context: String,
                               width: CGFloat? = nil) -> some View {
    let epoch = self.keyboardState.documentEpoch
    return self.suggestionCell(match.emoji, width: width, showDivider: true) {
      self.chooseTypingEmoji(match.emoji, replacing: match.source, in: context,
                             expectedEpoch: epoch)
    }
  }

  private var hasActiveLetterComposition: Bool {
    self.page == .letters && ((self.offersCantonese && !self.composition.isEmpty)
      || (self.usesShapeMode && !self.shapeBuffer.isEmpty) || (self.activeLatinWord != nil && self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions))
  }

  private var showsTypingCandidateStrip: Bool {
    self.showsLetterCandidates && self.hasActiveLetterComposition
  }

  private var canShowHongKongShorthand: Bool {
    self.hongKongShorthandEnabled && self.offersCantonese
      && !self.isCursorTracking && !self.keyboardState.isStartingRecording
      && !self.keyboardState.isRecording && !self.keyboardState.isProcessing
      && self.keyboardState.hostInputTraits.allowsManualTextSuggestions
  }

  private var currentHongKongShorthand: HongKongShorthand.Request? {
    guard self.canShowHongKongShorthand,
          let before = self.proxy.documentContextBeforeInput() else { return nil }
    let request: HongKongShorthand.Request
    guard self.page == .letters || self.page == .numbers else { return nil }
    if self.shapeBuffer.isEmpty, let confirmed = self.typedHongKongShorthand?.request(
      before: before, epoch: self.keyboardState.documentEpoch,
      includeAmbiguous: self.hongKongAmbiguousShorthandEnabled
    ) {
      request = confirmed
    } else {
      guard self.page == .letters else { return nil }
      if self.usesShapeMode && !self.shapeBuffer.isEmpty {
        guard self.chineseMode.isAlphabetic, self.shapeHostAnchor == before,
              let match = HongKongShorthand.literal(
                self.shapeLatinBuffer, includeAmbiguous: self.hongKongAmbiguousShorthandEnabled
              ) else { return nil }
        request = .init(match: match, before: before, epoch: self.keyboardState.documentEpoch,
                        placement: .pendingShape)
      } else {
        guard let match = HongKongShorthand.match(
          before: before, includeAmbiguous: self.hongKongAmbiguousShorthandEnabled
        ) else { return nil }
        request = .init(match: match, before: before, epoch: self.keyboardState.documentEpoch,
                        placement: .replaceSuffix)
      }
    }
    guard ConfirmedChoiceLearning.HiddenWords(defaults: AppGroup.sharedDefaults)
      .allows(request.match.expansion),
      self.proxy.hongKongShorthand(request, .validate) else { return nil }
    return request
  }

  private var committedHongKongShorthand: HongKongShorthand.Request? {
    guard let request = self.currentHongKongShorthand, request.placement == .replaceSuffix,
          request.match.source.contains(where: { !$0.isASCII })
    else { return nil }
    return request
  }

  private var visibleHongKongShorthand: HongKongShorthand.Request? {
    guard let request = self.currentHongKongShorthand else { return nil }
    // A real key press can offer the confirmed alias even if the host delayed
    // publishing it or the numeric branch cleared the Latin/phonetic buffers.
    if self.hasActiveLetterComposition || self.typedHongKongShorthand?.request(
      before: request.before, epoch: request.epoch,
      includeAmbiguous: self.hongKongAmbiguousShorthandEnabled
    ) == request { return request }
    return self.committedHongKongShorthand
  }

  private func hongKongShorthandCell(_ request: HongKongShorthand.Request,
                                    width: CGFloat? = nil) -> some View {
    self.suggestionCell(request.match.expansion, width: width, showDivider: true) {
      // The visible suggestion can outlive a view update or caret movement.
      guard self.currentHongKongShorthand == request,
            self.proxy.hongKongShorthand(request, .commit) else { return }
      KeyboardTouchLearning.shared.invalidate()
      self.latinRefreshTask?.cancel()
      self.clearComposition()
      self.clearShapeComposition()
      self.typedHongKongShorthand = nil
      self.clearCantoneseContinuations()

      self.refreshAutomaticShift()
      self.updateCandidates()
    }
  }

  private var toolbar: some View {
    let shorthand = self.visibleHongKongShorthand
    return HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
      if self.keyboardState.showGlobeKey || self.keyboardState.needsInputModeSwitchKey {
        if !self.keyboardState.showLLMActions && !self.keyboardState.hostInputTraits.showsAutoFillBar {
          NativeInputModeSwitchKey(
            configure: self.keyboardState.configureInputModeListButton,
            iconName: "globe"
          )
          .frame(width: self.chrome.sideButtonWidth, height: KeyboardChromeMetrics.keyHeight)
        }
      }
      if self.keyboardState.hostInputTraits.showsAutoFillBar {
        KeyboardAutoFillBar(keyboardState: self.keyboardState)
      } else if let shorthand,
                !self.keyboardState.showLLMActions,
                !self.showsTypingCandidateStrip || self.keyboardState.recoverableDictationPreview != nil {
        if self.keyboardState.recoverableDictationPreview == nil {
          self.idleCantoneseModeKey
        }
        self.hongKongShorthandCell(shorthand)
        if self.keyboardState.recoverableDictationPreview != nil {
          SavedDictationRecoveryButton(keyboardState: self.keyboardState)
        } else {
          Spacer(minLength: 0)
        }
      } else if self.keyboardState.recoverableDictationPreview != nil
          && !self.keyboardState.isProcessing && !self.keyboardState.isRecording
          && !self.keyboardState.isStartingRecording {
        SavedDictationRecoveryButton(keyboardState: self.keyboardState)
      } else if self.keyboardState.showLLMActions && !self.keyboardState.showsVoiceStatus {
        KeyboardLLMActionsToolbar(proxy: self.proxy, keyboardState: self.keyboardState)
      } else if self.showsTypingCandidateStrip &&
          (shorthand != nil || (self.swipeAlternatives.isEmpty
            && self.nextCantoneseWords.isEmpty && self.nextLatinWords.isEmpty)) {
        self.candidateStrip(shorthand: shorthand)
        Button {
          self.toggleCandidateGrid()
        } label: {
          Image(systemName: self.showsCandidateGrid ? "chevron.up" : "chevron.down")
            .font(.system(size: 12.kbScaled, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 30.kbScaled, height: KeyboardChromeMetrics.keyHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(self.showsCandidateGrid ? "Collapse candidates" : "Show all candidates")
        Button {
          self.dismissCandidates()
        } label: {
          Image(systemName: "xmark")
            .font(.system(size: 11.kbScaled, weight: .semibold))
            .foregroundStyle(.secondary)
            .frame(width: 25.kbScaled, height: KeyboardChromeMetrics.keyHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss candidate suggestions")
      } else if self.showsLetterCandidates && self.keyboardState.hostInputTraits.allowsManualTextSuggestions && !self.swipeAlternatives.isEmpty {
        self.idleCantoneseModeKey
        self.swipeCandidateStrip
      } else if self.showsLetterCandidates && !self.nextCantoneseWords.isEmpty {
        self.idleCantoneseModeKey
        self.nextCantoneseCandidateStrip
      } else if self.showsLetterCandidates && self.keyboardState.hostInputTraits.allowsManualTextSuggestions && !self.nextLatinWords.isEmpty {
        self.idleCantoneseModeKey
        self.nextLatinCandidateStrip
      } else if let emoji = self.committedTypingEmoji, self.activeLatinWord == nil,
                let context = self.proxy.documentContextBeforeInput() {
        self.idleCantoneseModeKey
        self.typingEmojiCell(emoji, context: context)
        Spacer(minLength: 0)
      } else {
        if !self.keyboardState.showsVoiceStatus {
          if self.keyboardState.showSettingsKey {
            KeyButton(content: .systemImage("gearshape"),
                      fixedWidth: self.chrome.sideButtonWidth) {
              if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
            }
          }

          if self.offersCantonese {
            self.cantoneseModeKey
          }

        }
        if self.keyboardState.showOutputLanguageButton {
          if self.keyboardState.hasFullAccess
              && self.keyboardState.isMicrophoneAuthorized
              && self.keyboardState.hasUsableModel {
            TranslateToggleButton(
              fixedWidth: self.chrome.sideButtonWidth,
              compactStyle: true,
              keyboardState: self.keyboardState,
              onHiddenSettings: self.keyboardState.showSettingsKey ? nil : {
                if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
              }
            )
          } else {
            KeyButton(
              content: .systemImage("character.bubble"),
              fixedWidth: self.chrome.sideButtonWidth
            ) {
              if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
            }
            .opacity(0.42)
            .accessibilityLabel("Output language unavailable. Open AltCanto Board")
          }
        }
        if !self.keyboardState.showsVoiceStatus {
          if self.keyboardState.showsAIButton {
            AIButton(
              fixedWidth: self.chrome.sideButtonWidth,
              onTap: { KeyboardActions.tapLLM(state: self.keyboardState, proxy: self.proxy) },
              onLongPress: { KeyboardActions.longPressLLM(state: self.keyboardState, proxy: self.proxy) },
              longPressEnabled: self.keyboardState.longPressLLMAction.isSet,
              isActive: self.keyboardState.showLLMActions
            )
          } else if self.keyboardState.showAIButton {
            KeyButton(
              content: .systemImage("sparkles"),
              fixedWidth: self.chrome.sideButtonWidth
            ) {
              if let url = DeepLink.settingsURL { self.proxy.openURL(url) }
            }
            .opacity(0.42)
            .accessibilityLabel("AI actions unavailable. Open AltCanto Board")
          }
        }
        if self.keyboardState.isRecording {
          LiveDictationNoticeView(keyboardState: self.keyboardState)
            .layoutPriority(self.keyboardState.hasLiveSourcePreview ? 1 : -1)
            .frame(maxWidth: .infinity)
          LongRecordingNotice(startedAt: self.keyboardState.recordingStartedAt)
        } else if self.keyboardState.showsVoiceStatus {
          KeyboardStatusStrip(keyboardState: self.keyboardState, compact: true)
            .frame(maxWidth: .infinity, maxHeight: KeyboardChromeMetrics.keyHeight)
        } else {
          Spacer(minLength: 2.kbScaled)
        }
        if self.keyboardState.hasFullAccess && self.keyboardState.isMicrophoneAuthorized
            && self.keyboardState.hasUsableModel {
          MicAnimatedButton(
            sizing: .alphabet,
            proxy: self.proxy,
            keyboardState: self.keyboardState
          )
        } else {
          KeyButton(content: .systemImage("mic.slash"), fixedWidth: 86.kbScaled) {
            if let url = DeepLink.setupMicURL ?? DeepLink.settingsURL {
              self.proxy.openURL(url)
            }
          }
          .accessibilityLabel("Open AltCanto Board to enable speech recognition")
        }
      }
    }
    .padding(.horizontal, Self.edgeInset.kbScaled)
    .frame(height: KeyboardChromeMetrics.keyHeight)
    .transaction { $0.animation = nil }
  }

  private var cantoneseModeKey: some View {
    ChineseInputModeKey(
      mode: self.chineseMode, locked: self.chineseModeLocked,
      fixedWidth: self.chrome.sideButtonWidth,
      onTap: self.cycleChineseMode, onToggleLock: self.toggleChineseModeLock
    )
  }

  // Optional post-commit suggestions may outlive a caret pause. They must not
  // strand the input-method control, but active preedit still owns the strip.
  @ViewBuilder
  private var idleCantoneseModeKey: some View {
    if InputMethodCatalog.showsAlongsideIdleSuggestions(
      cantoneseAvailable: self.offersCantonese,
      hasActiveTypingInteraction: self.hasActiveLetterComposition
        || self.showsCandidateGrid || self.isCursorTracking,
      showsVoiceStatus: self.keyboardState.showsVoiceStatus
    ) {
      self.cantoneseModeKey
    }
  }

  private func toggleCandidateGrid() {
    self.showsCandidateGrid.toggle()
    guard self.showsCandidateGrid else { return }
    if self.usesShapeMode {
      let all = ChineseShapeDictionary.shared.candidates(
        for: self.shapeBuffer, mode: self.chineseMode, limit: 200
      )
      self.expandedShapeCandidates = all
      self.shapeCandidates = Array(all.prefix(12))
    } else if self.isLatinGrid, let typed = self.activeLatinWord {
      let all = LatinWordSuggestions.shared.choices(
        for: typed, preferred: SharedSettings().preferredTypingLanguages, limit: 48,
        spellCheckEnabled: self.explicitLatinSpellCheckingEnabled
      )
      self.expandedLatinSuggestions = all
      self.latinSuggestions = Array(all.prefix(9))
    } else if self.offersCantonese && !self.composition.isEmpty {
      let all = JyutpingDictionary.shared.candidates(
        for: self.composition.buffer, limit: 200
      )
      self.expandedCandidates = all
      self.candidates = Array(all.prefix(12))
    }
  }

  private func dismissCandidates() {
    self.typedHongKongShorthand = nil
    self.cantoneseRefreshTask?.cancel()
    self.latinRefreshTask?.cancel()
    if self.usesShapeMode { self.clearShapeComposition() }
    else { self.clearComposition() }
    self.activeLatinWord = nil
    self.latinSuggestions.removeAll()
    self.expandedLatinSuggestions.removeAll()
  }

  private var learnableLatinWord: String? {
    guard self.keyboardState.hostInputTraits.allowsManualTextSuggestions, self.isLatinGrid, let word = self.activeLatinWord,
          (3...32).contains(word.count),
          LatinWordSuggestions.shared.canSuggest(word),
          !LatinWordSuggestions.shared.recognizesWholeWord(
            word, preferred: SharedSettings().preferredTypingLanguages
          ) else { return nil }
    return word
  }

  private var swipeCandidateStrip: some View {
    GeometryReader { geometry in
      let width = geometry.size.width / 3
      let owner = self.swipeCaret
      HStack(spacing: 0) {
        ForEach(Array(self.swipeAlternatives.prefix(3).enumerated()), id: \.offset) { index, value in
          self.suggestionCell(
            value, width: width, showDivider: index < 2, nativeTap: true
          ) {
            self.acceptSwipeAlternative(value, owner: owner)
          }
        }
      }
    }
    .frame(height: KeyboardChromeMetrics.keyHeight)
  }

  private func clearSwipeAlternatives() {
    self.swipeAlternatives.removeAll()
    self.swipeCaret = nil
  }

  private func hasOwnedSwipeContext(_ owner: ChineseShapeBoundaryPolicy.Caret?) -> Bool {
    guard let word = self.swipeAlternatives.first,
          owner?.before?.hasSuffix(word + " ") == true else { return false }
    return ChineseShapeBoundaryPolicy.canCommitUnmatchedLiteral(
      at: owner, current: self.proxy.shapeLiteralCaret()
    )
  }

  private func acceptSwipeAlternative(_ value: String, owner: ChineseShapeBoundaryPolicy.Caret?) {
    guard self.swipeAlternatives.contains(value),
          owner == self.swipeCaret,
          self.canSelectSuggestion(value),
          let current = self.swipeAlternatives.first,
          self.hasOwnedSwipeContext(owner) else {
      // An old callback must not dismiss a newer owner's alternatives.
      if owner == self.swipeCaret { self.clearSwipeAlternatives() }
      return
    }
    KeyboardTouchLearning.shared.invalidate()
    if current != value {
      for _ in 0..<(current.count + 1) { self.proxy.deleteBackward() }
      self.proxy.insertText(value + " ")
    }
    LatinWordSuggestions.shared.rememberSwipeAlternative(
      value, preferred: SharedSettings().preferredTypingLanguages
    )
    self.clearSwipeAlternatives()
    self.refreshAutomaticShift()
    self.updateCandidates()
  }

  private func commitSwipe(_ alternatives: [String]) {
    guard !alternatives.isEmpty else {
      FeatureDiagnostics.record(.swipe, .fallback)
      return
    }
    let shouldCapitalize = self.shiftActive || self.capsLock
    let adjusted = alternatives.map { word in
      shouldCapitalize ? word.prefix(1).uppercased() + word.dropFirst() : word
    }
    guard let chosen = adjusted.first else { return }
    KeyboardTouchLearning.shared.invalidate()
    self.clearComposition()
    self.clearSwipeAlternatives()
    let beforeInsertion = self.proxy.shapeLiteralCaret()
    let separator = LatinWordSuggestionPolicy.swipeLeadingSeparator(
      in: self.proxy.documentContextBeforeInput()
    )
    let payload = separator + chosen + " "
    self.proxy.insertText(payload)
    // Do not arm a destructive replacement or word undo without proof that
    // this swipe owns the exact current range, including the following text.
    self.swipeCaret = ChineseShapeBoundaryPolicy.rebaseAfterOwnInsertion(
      original: beforeInsertion, beforeInsertion: beforeInsertion,
      afterInsertion: self.proxy.shapeLiteralCaret(), inserted: payload
    )
    self.swipeAlternatives = self.swipeCaret == nil ? [] : adjusted
    self.lastShiftTap = nil
    if !self.capsLock { self.shiftActive = false }
    self.updateCandidates()
  }

  private var nextCantoneseCandidateStrip: some View {
    GeometryReader { geometry in
      let owner = self.nextCantoneseCaret
      ScrollView(.horizontal) {
        HStack(spacing: 0) {
          if let shorthand = self.committedHongKongShorthand {
            self.hongKongShorthandCell(shorthand)
          }

          if let emoji = self.committedTypingEmoji,
             let context = self.proxy.documentContextBeforeInput() {
            self.typingEmojiCell(emoji, context: context)
          }
          ForEach(Array(self.nextCantoneseWords.enumerated()), id: \.offset) { index, word in
            self.suggestionCell(
              word, width: nil, showDivider: true
            ) {
              self.chooseContinuation(word, owner: owner)
            }
            .modifier(CantoneseSpellingHold(identity: .init(word: word, code: "continuation", caret: owner), select: {
              KeyboardHaptics.key()
              self.chooseContinuation(word, owner: owner)
            }, showReading: { anchor in
              guard self.nextCantoneseWords.contains(word), self.matchesContinuationCaret(owner) else { return }
              self.presentHeldSpelling(word, canonical: nil, typed: nil, owner: owner, anchor: anchor, edit: false)
            }, editAlias: { anchor in
              guard self.nextCantoneseWords.contains(word), self.matchesContinuationCaret(owner) else { return }
              self.presentHeldSpelling(word, canonical: nil, typed: nil, owner: owner, anchor: anchor, edit: true)
            }, hideReading: { self.hideHeldReading(word, owner: owner) }))
          }
        }
      }
      .scrollIndicators(.hidden)
    }
    .frame(height: KeyboardChromeMetrics.keyHeight)
  }

  private func canSelectSuggestion(_ word: String) -> Bool {
    let hidden = ConfirmedChoiceLearning.HiddenWords(defaults: AppGroup.sharedDefaults)
    guard hidden.allows(word) else {
      FeatureDiagnostics.record(.wordSuggestions, .blocked)
      self.updateCandidates()
      return false
    }
    return true
  }

  private func clearCantoneseContinuations() {
    self.nextCantoneseWords.removeAll()
    self.nextCantoneseCaret = nil
  }

  private func clearLatinContinuations() {
    self.nextLatinWords.removeAll()
    self.nextLatinCaret = nil
  }

  private func matchesContinuationCaret(_ owner: ChineseShapeBoundaryPolicy.Caret?) -> Bool {
    ChineseShapeBoundaryPolicy.canCommitUnmatchedLiteral(
      at: owner, current: self.proxy.shapeLiteralCaret()
    )
  }

  private func prepareCantoneseContinuations(after text: String) {
    self.clearCantoneseContinuations()
    guard self.offersCantonese, let owner = self.proxy.shapeLiteralCaret(),
          owner.before?.hasSuffix(text) == true else { return }
    let words = JyutpingDictionary.shared.continuations(after: text)
    guard !words.isEmpty else { return }
    self.nextCantoneseCaret = owner
    self.nextCantoneseWords = words
  }

  private func chooseContinuation(_ text: String, owner: ChineseShapeBoundaryPolicy.Caret?) {
    guard owner == self.nextCantoneseCaret,
          self.nextCantoneseWords.contains(text),
          self.matchesContinuationCaret(owner),
          self.canSelectSuggestion(text) else {
      if owner == self.nextCantoneseCaret { self.clearCantoneseContinuations() }
      return
    }
    KeyboardTouchLearning.shared.invalidate()
    self.clearCantoneseContinuations()
    self.proxy.insertText(text)
    _ = ConfirmedChoiceLearning.rememberConfirmedChinese(
      text, defaults: AppGroup.sharedDefaults
    )
    self.prepareCantoneseContinuations(after: text)
    self.updateCandidates()
  }

  private var nextLatinCandidateStrip: some View {
    GeometryReader { geometry in
      let owner = self.nextLatinCaret
      ScrollView(.horizontal) {
        HStack(spacing: 0) {
          if let shorthand = self.committedHongKongShorthand {
            self.hongKongShorthandCell(shorthand)
          }

          ForEach(self.nextLatinWords) { suggestion in
            self.suggestionCell(
              suggestion.text, width: nil, showDivider: true, nativeTap: true
            ) {
              self.chooseLatinContinuation(suggestion, owner: owner)
            }
          }
        }
      }
      .scrollIndicators(.hidden)
    }
    .frame(height: KeyboardChromeMetrics.keyHeight)
  }

  private func chooseLatinContinuation(_ choice: LatinWordSuggestion,
                                       owner: ChineseShapeBoundaryPolicy.Caret?) {
    // The displayed, owned choice is already ranked. No second n-gram lookup
    // is needed on tap; hidden words still get the existing safety check.
    guard owner == self.nextLatinCaret,
          self.matchesContinuationCaret(owner),
          self.nextLatinWords.contains(where: { $0.id == choice.id }),
          self.canSelectSuggestion(choice.text) else {
      if owner == self.nextLatinCaret { self.clearLatinContinuations() }
      return
    }
    KeyboardTouchLearning.shared.invalidate()
    self.clearLatinContinuations()
    self.proxy.insertText(choice.text + " ")
    LatinWordSuggestions.shared.remember(choice)
    self.updateCandidates()
  }

  private var currentLiteral: String {
    if self.usesShapeMode && !self.shapeBuffer.isEmpty { return self.shapeDisplay }
    if self.offersCantonese, !self.composition.isEmpty, self.trackedTextMatches,
       let context = self.proxy.documentContextBeforeInput() {
      return String(context.suffix(self.composition.buffer.count))
    }
    return self.activeLatinWord ?? self.composition.buffer
  }

  private var currentLatinPhrase: LatinPhraseSuggestionPolicy.Match? {
    guard self.page == .letters, self.showsSpellingCorrections,
          !self.usesShapeMode, !self.isCursorTracking,
          !self.keyboardState.hostInputTraits.usesASCIITypingOnly,
          let context = self.proxy.documentContextBeforeInput() else { return nil }
    guard self.contextualPhraseAnchor == context,
          self.contextualPhraseEpoch == self.keyboardState.documentEpoch else { return nil }
    return self.contextualLatinPhrase
  }

  private func chooseLatinPhrase(_ match: LatinPhraseSuggestionPolicy.Match,
                                 context: String, epoch: UUID) {
    guard epoch == self.keyboardState.documentEpoch, self.currentLatinPhrase == match,
          self.canSelectSuggestion(match.replacement),
          self.proxy.replaceTrailingLatinWord(match.source, match.replacement, context)
    else { return }
    self.latinRefreshTask?.cancel()
    self.clearComposition()
    self.activeLatinWord = nil
    self.latinSuggestions.removeAll()
    KeyboardTouchLearning.shared.invalidate()
    KeyboardInputTrace.record(.latinSuggestionChosen)
    self.refreshAutomaticShift()
    self.updateCandidates()
  }

  private func candidateStrip(shorthand: HongKongShorthand.Request?) -> some View {
    GeometryReader { geometry in
      let width: CGFloat? = self.offersCantonese ? nil : geometry.size.width / 3
      let recognizedLatin = self.recognizedLatinSpelling == self.composition.buffer
      let prioritizesChinese = self.offersCantonese && !self.composition.isEmpty
        && !recognizedLatin
        && (self.candidateLookupSpelling != self.composition.buffer
          || !self.candidates.isEmpty)
      let hideLatinLiteral = CantonesePhraseCommitPolicy.hidesLatinLiteral(
        firstCandidate: self.candidates.first?.isPronunciationMatch == true
          ? nil : self.candidates.first?.text,
        isCurrentComposition: self.offersCantonese && !self.usesShapeMode
          && self.trackedTextMatches
          && !self.composition.isEmpty
          && self.candidateLookupSpelling == self.composition.buffer,
        hasExactEntry: self.exactPhraseSpelling == self.composition.buffer,
        recognizesLatinWord: recognizedLatin
      )
      let presentedLiteral = self.usesShapeMode
        || (hideLatinLiteral && prioritizesChinese && self.latinSuggestions.isEmpty)
        ? "" : self.currentLiteral
      let explicitAnchor = self.proxy.explicitLatinAnchor(presentedLiteral)
      let corrected = self.usesShapeMode || prioritizesChinese || !self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions ? nil
        : EnglishCaseSuggestion.replacement(for: presentedLiteral)
      let phrase = prioritizesChinese ? nil : self.currentLatinPhrase
      let canOfferExactEmoji = self.typingEmojiIndexReady && !self.usesShapeMode
        && !self.isCursorTracking && !self.keyboardState.hostInputTraits.disallowsAutoCorrection
      let typedContext = phrase != nil || canOfferExactEmoji
        ? self.proxy.documentContextBeforeInput() : nil
      let phraseContext = phrase == nil ? nil : typedContext
      let visiblePhrase = phrase.flatMap { LatinWordSuggestions.shared.canSuggest($0.replacement) ? $0 : nil }
      let visibleCase = LatinPhraseSuggestionPolicy.distinctCaseCorrection(
        corrected.flatMap { LatinWordSuggestions.shared.canSuggest($0) ? $0 : nil },
        phrase: visiblePhrase?.replacement
      )
      let emoji = canOfferExactEmoji
        ? typedContext.flatMap { context in EmojiCatalog.typingMatch(before: context) } : nil
      let phraseEpoch = self.keyboardState.documentEpoch
      let learnable = self.learnableLatinWord


      ScrollView(.horizontal) {
        HStack(spacing: 0) {
          if let shorthand {
            self.hongKongShorthandCell(shorthand, width: width)
          }

          if self.usesShapeMode {
            if self.chineseMode == .stroke && !self.shapeBuffer.isEmpty {
              Text(verbatim: self.shapeDisplay)
                .font(.system(size: 18.kbScaled, weight: .medium))
                .foregroundStyle(Color(uiColor: KeyboardPalette.suggestionGlyph))
                .lineLimit(1)
                .padding(.horizontal, 10.kbScaled)
                .frame(height: KeyboardChromeMetrics.keyHeight)
                .accessibilityLabel("Entered strokes: " + self.shapeDisplay)
            } else if !self.shapeLatinBuffer.isEmpty {
              self.suggestionCell(self.shapeLatinBuffer, width: width, showDivider: true, nativeTap: true) {
                self.commitShapeLatin(self.shapeLatinBuffer, addSpace: false)
              }
            }
          } else if !hideLatinLiteral {
            self.suggestionCell(learnable.map { "“" + $0 + "”" }
              ?? presentedLiteral, width: width, showDivider: true, nativeTap: true) {
              if let learnable, self.keyboardState.hostInputTraits.allowsManualTextSuggestions,
                 self.proxy.explicitLatinAnchor(learnable) != nil {
                _ = LatinWordSuggestions.shared.rememberCustom(
                  learnable, preferred: SharedSettings().preferredTypingLanguages
                )
              }
              self.latinRefreshTask?.cancel()
              self.activeLatinWord = nil
              self.latinSuggestions.removeAll()
              self.clearComposition()
              KeyboardInputTrace.record(.latinKept)
            }
          }

          if let phrase = visiblePhrase, let phraseContext {
            self.suggestionCell(phrase.replacement, width: width, showDivider: true, nativeTap: true) {
              self.chooseLatinPhrase(phrase, context: phraseContext, epoch: phraseEpoch)
            }
          }

          // The Latin strip has three visible slots. Preserve literal + top text
          // proposal + exact emoji; show secondary casing beyond that if needed.
          if let emoji, let typedContext, !prioritizesChinese || self.candidates.isEmpty {
            self.typingEmojiCell(emoji, context: typedContext, width: width)
          }

          if let visibleCase {
            self.suggestionCell(visibleCase, width: width, showDivider: true, nativeTap: explicitAnchor != nil, explicitLatinAnchor: explicitAnchor) {
              guard let explicitAnchor else { self.updateCandidates(); return }
              self.chooseLatinSuggestion(visibleCase, replacing: presentedLiteral, anchor: explicitAnchor)
            }
            .disabled(explicitAnchor == nil)
          }

          ForEach(Array(self.shapeCandidates.enumerated()), id: \.offset) { _, candidate in
            self.suggestionCell(candidate.text, width: width, showDivider: true) {
              self.chooseShape(candidate)
            }
            .modifier(self.shapeSpellingHold(for: candidate, owner: self.proxy.shapeLiteralCaret()))
          }

          ForEach(Array(self.candidates.enumerated()), id: \.offset) { index, candidate in
            self.suggestionCell(
              candidate.text, width: width, showDivider: true,
              pronunciationHints: candidate.pronunciationHints
            ) {
              self.choose(candidate)
            }
            .modifier(self.spellingHold(for: candidate, spelling: self.candidateLookupSpelling,
                                        owner: self.proxy.shapeLiteralCaret()))
            // Do not hide an exact tap-only emoji in mixed Cantonese typing.
            // Keep the first Chinese result ahead of it and other results intact.
            if index == 0, prioritizesChinese, let emoji, let typedContext {
              self.typingEmojiCell(emoji, context: typedContext, width: width)
            }
          }

          if (!prioritizesChinese || self.showsSpellingCorrections) && self.chineseMode != .stroke
            && (self.usesShapeMode || self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions) {
            let distinct = self.latinSuggestions.filter {
              LatinPhraseSuggestionPolicy.isDistinctCompletion(
                $0.text, from: [visiblePhrase?.replacement, visibleCase].compactMap { $0 }
              )
            }
            ForEach(Array(distinct.enumerated()), id: \.offset) { _, suggestion in
              self.suggestionCell(suggestion.text, width: width, showDivider: true, nativeTap: self.usesShapeMode || explicitAnchor != nil, explicitLatinAnchor: explicitAnchor) {
                if self.usesShapeMode {
                  if self.canSelectSuggestion(suggestion.text),
                     self.commitShapeLatin(suggestion.text, addSpace: false) {
                    LatinWordSuggestions.shared.remember(suggestion)
                  }
                } else if let explicitAnchor {
                  _ = self.chooseLatinSuggestion(
                    suggestion.text, replacing: presentedLiteral, anchor: explicitAnchor,
                    learnedSuggestion: suggestion
                  )
                }
              }
              .disabled(!self.usesShapeMode && explicitAnchor == nil)
            }
          }
          if self.canAddVocabulary { self.addVocabularyButton(grid: false) }
        }
      }
      .scrollIndicators(.hidden)
    }
    .frame(height: KeyboardChromeMetrics.keyHeight)
  }

  private var expandedLatinCandidateGrid: some View {
    let presentedLiteral = self.currentLiteral
    let explicitAnchor = self.proxy.explicitLatinAnchor(presentedLiteral)
    return ScrollView(.vertical) {
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(), spacing: 3.kbScaled), count: 3),
        spacing: 3.kbScaled
      ) {
        ForEach(self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions ? self.expandedLatinSuggestions : []) { candidate in
          let select = {
            guard let explicitAnchor else { return }
            KeyboardHaptics.key()
            _ = self.chooseLatinSuggestion(
              candidate.text, replacing: presentedLiteral, anchor: explicitAnchor, learnedSuggestion: candidate
            )
          }
          Button(action: select) {
            Text(verbatim: candidate.text)
              .font(.system(size: 17.kbScaled))
              .foregroundStyle(.primary)
              .lineLimit(1)
              .minimumScaleFactor(0.7)
              .frame(maxWidth: .infinity, minHeight: 39.kbScaled)
              .background(
                Color(uiColor: KeyboardPalette.keyFill),
                in: RoundedRectangle(cornerRadius: 6.kbScaled)
              )
          }
          .buttonStyle(.plain)
          .modifier(CandidateTap(enabled: explicitAnchor != nil, identity: self.candidateTapIdentity(candidate.text, enabled: explicitAnchor != nil, explicitLatinAnchor: explicitAnchor), select: select))
          .disabled(explicitAnchor == nil)
        }
        if self.canAddVocabulary { self.addVocabularyButton(grid: true) }
      }
      .padding(6.kbScaled)
    }
    .scrollIndicators(.visible)
    .frame(height: 159.kbScaled)
    .background(
      Color(uiColor: KeyboardPalette.backdrop),
      in: RoundedRectangle(cornerRadius: 9.kbScaled)
    )
    .padding(.horizontal, KeyboardLayoutGeometry.alphabetEdgeInset.kbScaled)
  }

  private var expandedShapeCandidateGrid: some View {
    ScrollView(.vertical) {
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(), spacing: 3.kbScaled), count: 4),
        spacing: 3.kbScaled
      ) {
        ForEach(self.expandedShapeCandidates) { candidate in
          Button {
            KeyboardHaptics.key()
            self.chooseShape(candidate)
          } label: {
            Text(verbatim: candidate.text)
              .font(.system(size: 20.kbScaled))
              .foregroundStyle(.primary)
              .lineLimit(1)
              .minimumScaleFactor(0.7)
              .frame(maxWidth: .infinity, minHeight: 39.kbScaled)
              .background(
                Color(uiColor: KeyboardPalette.keyFill),
                in: RoundedRectangle(cornerRadius: 6.kbScaled)
              )
          }
          .buttonStyle(.plain)
          .modifier(self.shapeSpellingHold(for: candidate, owner: self.proxy.shapeLiteralCaret()))
        }
      }
      .padding(6.kbScaled)
    }
    .scrollIndicators(.visible)
    .frame(height: 159.kbScaled)
    .background(
      Color(uiColor: KeyboardPalette.backdrop),
      in: RoundedRectangle(cornerRadius: 9.kbScaled)
    )
  }

  private var expandedCandidateGrid: some View {
    ScrollView(.vertical) {
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(), spacing: 3.kbScaled), count: 4),
        spacing: 3.kbScaled
      ) {
        ForEach(self.expandedCandidates) { candidate in
          let hints = candidate.pronunciationHints
          Button {
            KeyboardHaptics.key()
            self.choose(candidate)
          } label: {
            self.suggestionText(candidate.text, pronunciationHints: hints)
              .font(.system(size: 20.kbScaled))
              .foregroundStyle(.primary)
              .lineLimit(1)
              .minimumScaleFactor(0.7)
              .frame(maxWidth: .infinity, minHeight: 39.kbScaled)
              .background(
                RoundedRectangle(cornerRadius: 6.kbScaled)
                  .fill(Color(uiColor: KeyboardPalette.keyFill))
              )
          }
          .buttonStyle(.plain)
          .accessibilityLabel(Text(verbatim: self.suggestionAccessibilityLabel(candidate.text, hints: hints)))
          .modifier(self.spellingHold(for: candidate, spelling: self.candidateLookupSpelling,
                                      owner: self.proxy.shapeLiteralCaret()))
        }
        if self.canAddVocabulary { self.addVocabularyButton(grid: true) }
      }
      .padding(6.kbScaled)
    }
    .scrollIndicators(.visible)
    .frame(height: 159.kbScaled)
    .background(
      Color(uiColor: KeyboardPalette.backdrop),
      in: RoundedRectangle(cornerRadius: 9.kbScaled, style: .continuous)
    )
    .overlay {
      RoundedRectangle(cornerRadius: 9.kbScaled, style: .continuous)
        .stroke(Color(uiColor: KeyboardPalette.suggestionSeparator), lineWidth: 1)
    }
    .padding(.horizontal, KeyboardLayoutGeometry.alphabetEdgeInset.kbScaled)
    .shadow(color: .black.opacity(0.20), radius: 4, y: 2)
  }

  private var canAddVocabulary: Bool {
    self.offersCantonese && !self.usesShapeMode && self.showsLetterCandidates
      && self.keyboardState.hostInputTraits.allowsManualTextSuggestions
      && !self.isCursorTracking && self.trackedTextMatches
      && CantonesePersonalSpelling.normalized(self.composition.buffer) != nil
      && self.proxy.shapeLiteralCaret() != nil && AppGroup.sharedDefaults != nil
  }

  private func addVocabularyButton(grid: Bool) -> some View {
    Button {
      guard self.canAddVocabulary, let caret = self.proxy.shapeLiteralCaret(),
            let spelling = CantonesePersonalSpelling.normalized(self.composition.buffer) else { return }
      KeyboardHaptics.key()
      self.dismissHeldSpelling()
      self.vocabularyRequest = VocabularyRequest(spelling: spelling, caret: caret)
    } label: {
      Image(systemName: "plus")
        .font(.system(size: 17.kbScaled, weight: .medium))
        .foregroundStyle(Color(uiColor: KeyboardPalette.suggestionGlyph))
        .frame(minWidth: 44.kbScaled, maxWidth: grid ? .infinity : nil,
               minHeight: grid ? 39.kbScaled : KeyboardChromeMetrics.keyHeight)
        .background(grid ? Color(uiColor: KeyboardPalette.keyFill) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6.kbScaled))
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text("Add personal vocabulary", tableName: "KeyboardSetup"))
    .accessibilityIdentifier(grid ? "add-personal-vocabulary-grid" : "add-personal-vocabulary-strip")
  }

  private func saveVocabulary(_ entry: CantonesePersonalSpelling.Entry, request: VocabularyRequest) -> Bool {
    guard self.canAddVocabulary, request == self.vocabularyRequest,
          request.caret == self.proxy.shapeLiteralCaret(),
          CantonesePersonalSpelling.save(entry, defaults: AppGroup.sharedDefaults) else { return false }
    self.vocabularyRequest = nil
    self.updateCandidates()
    return true
  }

  private func shapeSpellingHold(for candidate: ChineseShapeCandidate,
                                 owner: ChineseShapeBoundaryPolicy.Caret?) -> CantoneseSpellingHold {
    CantoneseSpellingHold(identity: .init(word: candidate.text, code: self.shapeBuffer, caret: owner), select: {
      guard owner == self.proxy.shapeLiteralCaret(),
            self.shapeHostAnchor == self.proxy.documentContextBeforeInput(),
            self.shapeCandidates.contains(candidate) || self.expandedShapeCandidates.contains(candidate) else { return }
      KeyboardHaptics.key(); self.chooseShape(candidate)
    }, showReading: { anchor in
      guard self.shapeHostAnchor == self.proxy.documentContextBeforeInput(),
            self.shapeCandidates.contains(candidate) || self.expandedShapeCandidates.contains(candidate) else { return }
      self.presentHeldSpelling(candidate.text, canonical: nil, typed: nil, owner: owner, anchor: anchor, edit: false)
    }, editAlias: { anchor in
      guard self.shapeHostAnchor == self.proxy.documentContextBeforeInput(),
            self.shapeCandidates.contains(candidate) || self.expandedShapeCandidates.contains(candidate) else { return }
      self.presentHeldSpelling(candidate.text, canonical: nil, typed: nil, owner: owner, anchor: anchor, edit: true)
    }, hideReading: { self.hideHeldReading(candidate.text, owner: owner) })
  }

  private func spellingHold(for candidate: JyutpingCandidate, spelling: String,
                            owner: ChineseShapeBoundaryPolicy.Caret?) -> CantoneseSpellingHold {
    CantoneseSpellingHold(identity: .init(word: candidate.text, code: spelling, caret: owner), select: {
      guard owner == self.proxy.shapeLiteralCaret(), self.candidateLookupSpelling == spelling,
            self.trackedTextMatches,
            self.candidates.contains(candidate) || self.expandedCandidates.contains(candidate) else { return }
      KeyboardHaptics.key(); self.choose(candidate)
    }, showReading: { anchor in
      guard self.candidateLookupSpelling == spelling, self.trackedTextMatches,
            self.candidates.contains(candidate) || self.expandedCandidates.contains(candidate) else { return }
      self.presentHeldSpelling(candidate.text, canonical: candidate.romanization, typed: spelling,
                               owner: owner, anchor: anchor, edit: false)
    }, editAlias: { anchor in
      guard self.candidateLookupSpelling == spelling, self.trackedTextMatches,
            self.candidates.contains(candidate) || self.expandedCandidates.contains(candidate) else { return }
      self.presentHeldSpelling(candidate.text, canonical: candidate.romanization, typed: spelling,
                               owner: owner, anchor: anchor, edit: true)
    }, hideReading: { self.hideHeldReading(candidate.text, owner: owner) })
  }

  private func hideHeldReading(_ word: String, owner: ChineseShapeBoundaryPolicy.Caret?) {
    if let held = self.heldSpelling, !self.editingSpelling, held.word == word, held.caret == owner {
      self.dismissHeldSpelling()
    }
  }

  private func presentHeldSpelling(_ word: String, canonical: String?, typed: String?,
                                   owner: ChineseShapeBoundaryPolicy.Caret?, anchor: CGRect, edit: Bool) {
    guard self.offersCantonese, self.showsLetterCandidates,
          self.keyboardState.hostInputTraits.allowsManualTextSuggestions,
          let owner, owner == self.proxy.shapeLiteralCaret(), self.canSelectSuggestion(word) else { return }
    if let held = self.heldSpelling, held.word == word, held.caret == owner {
      if edit { self.editingSpelling = true }
      return
    }
    let known = JyutpingDictionary.shared.canonicalReadings(for: word)
    var readings = [String]()
    for reading in [canonical].compactMap({ $0 }) + known where !readings.contains(reading) {
      if CantonesePersonalSpelling.make(spelling: "a", text: word, canonical: reading) != nil {
        readings.append(reading)
      }
    }
    guard let first = readings.first else { return }
    let previous = JyutpingDictionary.shared.personalSpellings().priorSpellings(text: word, canonical: first)
    let proposed = typed.flatMap(CantonesePersonalSpelling.normalized) ?? previous.first ?? ""
    self.heldSpelling = HeldSpelling(word: word, readings: Array(readings.prefix(4)), proposed: proposed, caret: owner, anchor: anchor)
    self.editingSpelling = edit
  }

  private func dismissHeldSpelling() {
    self.heldSpelling = nil
    self.editingSpelling = false
  }

  private func saveHeldSpelling(_ spelling: String, held: HeldSpelling) -> Bool {
    guard self.offersCantonese, self.keyboardState.hostInputTraits.allowsManualTextSuggestions,
          held == self.heldSpelling, held.caret == self.proxy.shapeLiteralCaret(),
          let entry = CantonesePersonalSpelling.make(spelling: spelling, text: held.word, canonical: held.readings[0]),
          CantonesePersonalSpelling.save(entry, defaults: AppGroup.sharedDefaults) else { return false }
    self.dismissHeldSpelling()
    self.updateCandidates()
    return true
  }

  private func heldSpellingTooltip(_ held: HeldSpelling) -> some View {
    let snapshot = JyutpingDictionary.shared.personalSpellings()
    let saved = snapshot.aliases.filter { $0.text == held.word && $0.canonical == held.readings[0] }.map(\.spelling)
    let observed = snapshot.observed.filter { $0.text == held.word && $0.canonical == held.readings[0]
      && !saved.contains($0.spelling) }.map(\.spelling)
    return VStack(alignment: .leading, spacing: 2.kbScaled) {
      Text(verbatim: held.word + " · " + held.readings.joined(separator: " / "))
        .font(.system(size: 13.kbScaled, weight: .semibold))
        .lineLimit(2)
      if !saved.isEmpty {
        HStack(spacing: 2) {
          Text("Saved spelling:", tableName: "KeyboardSetup")
          Text(verbatim: saved.prefix(3).joined(separator: ", "))
        }.font(.caption2).foregroundStyle(.secondary).lineLimit(1)
      }
      if !observed.isEmpty {
        HStack(spacing: 2) {
          Text("Previously selected:", tableName: "KeyboardSetup")
          Text(verbatim: observed.prefix(3).joined(separator: ", "))
        }.font(.caption2).foregroundStyle(.secondary).lineLimit(1)
      }
    }
    .padding(6.kbScaled)
    .foregroundStyle(.primary)
    .background(Color(uiColor: KeyboardPalette.keyFill), in: RoundedRectangle(cornerRadius: 8.kbScaled))
    .shadow(radius: 3, y: 1)
    .accessibilityIdentifier("cantonese-pronunciation-tooltip")
  }

  private func suggestionCell(
    _ value: String,
    width: CGFloat?,
    showDivider: Bool,
    pronunciationHints: [Int: String] = [:],
    nativeTap: Bool = false,
    explicitLatinAnchor: LatinWordSuggestionPolicy.ExplicitAnchor? = nil,
    onSelect: @escaping () -> Void
  ) -> some View {
    let select = {
      KeyboardHaptics.key()
      onSelect()
    }
    return Button(action: select) {
      self.suggestionText(value, pronunciationHints: pronunciationHints)
        .font(.system(size: 19.kbScaled, weight: .regular))
        .foregroundStyle(Color(uiColor: KeyboardPalette.suggestionGlyph))
        .lineLimit(1)
        .minimumScaleFactor(0.72)
        .padding(.horizontal, self.offersCantonese ? 10.kbScaled : 6.kbScaled)
        .frame(minWidth: self.offersCantonese ? 28.kbScaled : nil)
        .frame(width: width, height: KeyboardChromeMetrics.keyHeight)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(verbatim: self.suggestionAccessibilityLabel(value, hints: pronunciationHints)))
    .modifier(CandidateTap(enabled: nativeTap, identity: self.candidateTapIdentity(value, enabled: nativeTap, explicitLatinAnchor: explicitLatinAnchor), select: select))
    .overlay(alignment: .trailing) {
      if showDivider {
        Rectangle()
          .fill(Color(uiColor: KeyboardPalette.suggestionSeparator))
          .frame(
            width: KeyboardPalette.suggestionSeparatorWidth.kbScaled,
            height: KeyboardPalette.suggestionSeparatorHeight.kbScaled
          )
          .padding(.trailing, 0.67.kbScaled)
          .allowsHitTesting(false)
      }
    }
  }

  private func candidateTapIdentity(_ value: String, enabled: Bool = true,
                                    explicitLatinAnchor: LatinWordSuggestionPolicy.ExplicitAnchor? = nil) -> CantoneseSpellingHold.Identity {
    .init(word: value, code: enabled ? self.keyboardState.documentEpoch.uuidString + "|" + (explicitLatinAnchor?.typed ?? self.currentLiteral) : "",
          caret: enabled && explicitLatinAnchor == nil ? self.proxy.shapeLiteralCaret() : nil,
          explicitLatinAnchor: explicitLatinAnchor)
  }

  @ViewBuilder
  private func suggestionText(_ value: String, pronunciationHints: [Int: String]) -> some View {
    if pronunciationHints.isEmpty {
      Text(verbatim: value)
    } else {
      HStack(spacing: 0) {
        ForEach(Array(value.enumerated()), id: \.offset) { index, character in
          VStack(spacing: 0) {
            Text(verbatim: String(character))
            Text(verbatim: pronunciationHints[index] ?? " ")
              .font(.system(size: 9.kbScaled))
              .foregroundStyle(Color(uiColor: .secondaryLabel))
          }
        }
      }
      .accessibilityHidden(true)
    }
  }

  private func suggestionAccessibilityLabel(_ value: String, hints: [Int: String]) -> String {
    guard !hints.isEmpty else { return value }
    let readings = value.enumerated().compactMap { index, character in
      hints[index].map { "\(character) \($0)" }
    }
    return ([value] + readings).joined(separator: ", ")
  }

  @ViewBuilder
  private var firstKeyRow: some View {
    switch self.page {
    case .letters:
      self.letterRow(self.arrangement.rows[0], inset: Self.edgeInset,
                     top: 0, bottom: Self.rowSpacing / 2, rowIndex: 0)
    case .numbers: self.characterRow(Self.numbersRow1)
    case .symbols: self.characterRow(Self.symbolsRow1, chineseAlternates: self.isChineseSymbolsPage)
    }
  }

  @ViewBuilder
  private var secondKeyRow: some View {
    switch self.page {
    case .letters:
      self.letterRow(self.arrangement.rows[1], inset: Self.secondInset,
                     top: Self.rowSpacing / 2, bottom: Self.rowSpacing / 2, rowIndex: 1)
    case .numbers: self.characterRow(Self.numbersRow2,
      chineseAlternates: self.usesChinesePunctuation)
    case .symbols: self.characterRow(Self.symbolsRow2, chineseAlternates: self.isChineseSymbolsPage)
    }
  }

  @ViewBuilder
  private var thirdKeyRow: some View {
    switch self.page {
    case .letters:
      HStack(alignment: .bottom, spacing: Self.specialGap.kbScaled) {
        KeyButton(
          content: .systemImage(self.capsLock ? "capslock.fill"
            : self.shiftActive ? "shift.fill" : "shift"),
          fixedWidth: 50.kbScaled,
          fillOnPress: self.shiftActive || self.capsLock, sound: .modifier
        ) { self.tapShift() }
        .accessibilityLabel(self.capsLock ? "Caps Lock" : "Shift")

        self.letterRow(self.arrangement.rows[2], inset: 0,
                       top: Self.rowSpacing / 2, bottom: 0, rowIndex: 2)
        RepeatDeleteButton(
          proxy: self.proxy,
          fixedWidth: 50.kbScaled,
          onDeleteIntercept: { self.deleteCompositionCharacter() },
          onTapDeleteIntercept: { self.interceptAlphabeticDelete() },
          onHostDeletion: { self.handleHostDeletion() }
        )
      }
      .padding(.horizontal, KeyboardLayoutGeometry.alphabetSpecialRowInset.kbScaled)

    case .numbers, .symbols:
      GeometryReader { geometry in
        let inset = KeyboardLayoutGeometry.alphabetSymbolsRowInset.kbScaled
        let wideWidth = KeyboardLayoutGeometry.alphabetSymbolsWideKeyWidth.kbScaled
        let groupGap = KeyboardLayoutGeometry.alphabetSymbolsGroupGap.kbScaled
        let keyGap = KeyboardChromeMetrics.buttonSpacing
        let punctuationWidth = max(
          10.kbScaled,
          (geometry.size.width - 2 * inset - 2 * wideWidth
            - 2 * groupGap - 4 * keyGap) / 5
        )
        HStack(spacing: 0) {
          KeyButton(
            content: .symbol(self.page == .numbers ? "#+=" : "123", fontSize: 15),
            fixedWidth: wideWidth
          ) {
            self.page = self.page == .numbers ? .symbols : .numbers
          }
          Color.clear.frame(width: groupGap)
          HStack(spacing: keyGap) {
            ForEach(0..<5, id: \.self) { index in
              let value = self.isChineseSymbolsPage
                ? ["。", "，", "？", "！", self.smartChineseQuote][index]
                : [".", ",", "?", "!", "'"][index]
              SymbolHoldKey(
                symbol: value,
                face: self.nativeSymbolFace(value),
                fixedWidth: punctuationWidth,
                column: index, columnCount: 5,
                chineseAlternates: self.usesChinesePunctuation
              ) { selected in
                self.handleCharacter(selected)
              }
            }
          }
          Color.clear.frame(width: groupGap)
          RepeatDeleteButton(
            proxy: self.proxy,
            fixedWidth: wideWidth,
            onDeleteIntercept: { self.deleteCompositionCharacter() },
            onHostDeletion: { self.handleHostDeletion() }
          )
        }
        .padding(.horizontal, inset)
      }
      .frame(height: KeyboardChromeMetrics.keyHeight)
    }
  }

  private var touchPredictionPrefix: String? {
    if self.usesShapeMode { return nil }
    if self.offersCantonese && !self.composition.isEmpty {
      return nil
    }
    return self.activeLatinWord
  }

  private var touchPredictionWords: [String] {
    if self.usesShapeMode { return [] }
    if self.offersCantonese && !self.composition.isEmpty {
      return []
    }
    return self.latinSuggestions.map(\.text)
  }

  private func letterRow(
    _ letters: [String], inset: CGFloat, top: CGFloat, bottom: CGFloat,
    rowIndex: Int
  ) -> some View {
    AlphabeticTouchRow(
      letters: letters,
      appearanceRevision: self.keyboardState.keyboardAppearanceRevision,
      uppercase: self.shiftActive || self.capsLock,
      currentUppercase: { self.shiftActive || self.capsLock },
      swipeContext: { self.proxy.documentContextBeforeInput() },
      horizontalInset: inset.kbScaled,
      topHitInset: top.kbScaled,
      bottomHitInset: bottom.kbScaled,
      typedContext: self.touchPredictionPrefix,
      completionWords: self.touchPredictionWords,
      adaptiveTouchEnabled: self.adaptiveTouchEnabled,
      swipeEnabled: self.swipeTypingEnabled && self.chineseMode == .phonetic,
      swipeArrangement: self.arrangement,
      swipeRowIndex: rowIndex,
      chineseInputMode: self.chineseMode,
      onSwipe: { words in
        self.commitSwipe(words)
      },
      onSwipePath: { path in
        self.swipeTrail.update(path)
      }
    ) { typed in
      self.handleCharacter(typed)
      self.lastShiftTap = nil
    }
  }

  private func characterRow(_ characters: [String], chineseAlternates: Bool = false) -> some View {
    HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
      ForEach(Array(characters.enumerated()), id: \.offset) { index, character in
        SymbolHoldKey(
          symbol: character, face: self.nativeSymbolFace(character),
          column: index, columnCount: characters.count,
          chineseAlternates: chineseAlternates
        ) { value in
          self.handleCharacter(value)
        }
      }
    }
    .padding(.horizontal, KeyboardLayoutGeometry.alphabetSymbolsRowInset.kbScaled)
    .frame(height: KeyboardChromeMetrics.keyHeight)
  }

  private func nativeSymbolFace(_ character: String) -> String {
    switch character {
    case "\"": "”"
    case "'": "’"
    default: character
    }
  }

  private func handleCharacter(_ character: String) {
    self.dismissHeldSpelling()
    self.typedHongKongShorthand = nil
    if self.isCursorTracking { self.isCursorTracking = false }
    if character.count == 1, ".,!?;:。！？、，；：".contains(character) {
      self.applyAutomaticLatinCorrection(allowSymbolBoundary: true)
    }
    if !character.allSatisfy({ $0.isASCII && $0.isLetter }) {
      KeyboardTouchLearning.shared.invalidate()
    }
    if self.usesShapeMode,
       character.count == 1, character.allSatisfy({ $0.isASCII && $0.isLetter }) {
      self.appendShapeCode(character)
      return
    }
    if self.usesShapeMode && !self.shapeBuffer.isEmpty {
      self.clearShapeComposition()
    }
    self.swipeAlternatives.removeAll()
    self.swipeCaret = nil
    self.clearCantoneseContinuations()
    self.clearLatinContinuations()

    if self.usesChinesePunctuation {
      if character == "「" || character == "『" { self.nextChineseQuoteCloses = true }
      if character == "」" || character == "』" { self.nextChineseQuoteCloses = false }
    }
    let tracksLetter = self.page == .letters
      && character.count == 1
      && character.allSatisfy { $0.isASCII && $0.isLetter }
    let tracksTone = self.page == .numbers
      && !self.composition.isEmpty
      && character.count == 1
      && character.allSatisfy { "123456".contains($0) }
    if self.canShowHongKongShorthand,
       tracksLetter || (self.page == .numbers && character.first?.isNumber == true) {
      // Read before insertText; the next host snapshot may arrive asynchronously.
      self.typedHongKongShorthand = .init(
        key: character, before: self.proxy.documentContextBeforeInput(),
        epoch: self.keyboardState.documentEpoch,
        includeAmbiguous: self.hongKongAmbiguousShorthandEnabled
      )
    }
    if self.offersCantonese && (tracksLetter || tracksTone)
      && self.composition.append(character) {
      self.proxy.insertText(character)
    } else {
      self.clearComposition()
      self.proxy.insertText(character)
    }
    self.lastInputWasSymbol = self.page != .letters
      && !character.allSatisfy({ $0.isNumber })
    self.didInsertLiteral(character)
    self.updateCandidates()
  }

  private func didInsertLiteral(_ character: String) {
    if !self.capsLock { self.shiftActive = false }
    if self.autoCapitalize && ".!?。！？\n".contains(character) {
      self.refreshAutomaticShift()
    }
  }

  private func updateCandidates() {
    guard !self.isCursorTracking else { return }
    guard self.keyboardState.hostInputTraits.suggestionAccess.canProbeContext else {
      self.dismissCandidates()
      self.clearCantoneseContinuations()
      self.clearLatinContinuations()
      self.clearSwipeAlternatives()
      self.contextualLatinPhrase = nil
      self.contextualPhraseAnchor = nil
      self.contextualPhraseEpoch = nil
      return
    }
    let lookupEpoch = self.keyboardState.documentEpoch
    self.cantoneseRefreshTask?.cancel()
    if self.usesShapeMode && self.keyboardState.hostInputTraits.allowsManualTextSuggestions {
      self.clearLatinContinuations()
      self.candidates.removeAll()
      self.expandedCandidates.removeAll()
      self.expandedLatinSuggestions.removeAll()
      self.latinRefreshTask?.cancel()
      self.activeLatinWord = nil
      let shapeLimit = self.chineseMode == .quick ? 2 : 6
      let canLookupShape = !self.shapeBuffer.isEmpty
        && (self.chineseMode == .stroke || self.shapeBuffer.count <= shapeLimit)
      let found = canLookupShape
        ? ChineseShapeDictionary.shared.candidates(
            for: self.shapeBuffer, mode: self.chineseMode
          ) : []
      if self.shapeCandidates != found { self.shapeCandidates = found }
      if self.showsCandidateGrid && canLookupShape {
        self.expandedShapeCandidates = ChineseShapeDictionary.shared.candidates(
          for: self.shapeBuffer, mode: self.chineseMode, limit: 200
        )
      } else {
        self.expandedShapeCandidates.removeAll()
      }
      guard self.chineseMode != .stroke, !self.shapeLatinBuffer.isEmpty else {
        self.latinSuggestions.removeAll()
        return
      }
      let typed = self.shapeLatinBuffer
      let preferred = SharedSettings().preferredTypingLanguages
      let immediate = LatinWordSuggestions.shared.fastChoices(
        for: typed, preferred: preferred, spellCheckEnabled: self.showsSpellingCorrections
      )
      if self.latinSuggestions != immediate { self.latinSuggestions = immediate }
      self.latinRefreshTask = Task { @MainActor in
        do { try await Task.sleep(for: .milliseconds(45)) } catch { return }
        guard !Task.isCancelled, self.keyboardState.documentEpoch == lookupEpoch,
              self.keyboardState.hostInputTraits.allowsManualTextSuggestions,
              self.shapeLatinBuffer == typed,
              self.usesShapeMode else { return }
        let values = LatinWordSuggestions.shared.choices(
          for: typed, preferred: preferred, spellCheckEnabled: self.showsSpellingCorrections
        )
        guard !Task.isCancelled, self.keyboardState.documentEpoch == lookupEpoch,
              self.keyboardState.hostInputTraits.allowsManualTextSuggestions,
              self.shapeLatinBuffer == typed else { return }
        if self.latinSuggestions != values {
          var transaction = Transaction(animation: nil)
          transaction.disablesAnimations = true
          withTransaction(transaction) { self.latinSuggestions = values }
        }
      }
      return
    }
    self.shapeCandidates.removeAll()
    self.expandedShapeCandidates.removeAll()
    if self.offersCantonese && self.keyboardState.hostInputTraits.allowsManualTextSuggestions
       && !self.composition.isEmpty {
      let prefix = self.composition.buffer
      self.cantoneseRefreshTask = Task { @MainActor in
        do { try await Task.sleep(for: .milliseconds(24)) } catch { return }
        guard !Task.isCancelled, self.keyboardState.documentEpoch == lookupEpoch,
              self.keyboardState.hostInputTraits.allowsManualTextSuggestions, !self.isCursorTracking,
              self.composition.buffer == prefix else { return }
        let gridVisible = self.showsCandidateGrid
        let startedAt = ProcessInfo.processInfo.systemUptime
        let ranked = JyutpingDictionary.shared.candidates(
          for: prefix, limit: gridVisible ? 200 : 12
        )
        guard !Task.isCancelled, self.keyboardState.documentEpoch == lookupEpoch,
              self.keyboardState.hostInputTraits.allowsManualTextSuggestions,
              self.composition.buffer == prefix else { return }
        let compact = Array(ranked.prefix(12))
        let exactPhrase = (compact.first?.text.count ?? 0) >= 2
          && compact.first?.requiresSelection == false
          && compact.first?.isPronunciationMatch == false
          && JyutpingDictionary.shared.hasExactEntry(for: prefix)
        let recognizedLatin = exactPhrase
          && LatinWordSuggestions.shared.recognizesWholeWord(
            prefix, preferred: SharedSettings().preferredTypingLanguages
          )
        guard !Task.isCancelled, self.keyboardState.documentEpoch == lookupEpoch,
              self.keyboardState.hostInputTraits.allowsManualTextSuggestions,
              self.composition.buffer == prefix else { return }
        let durationMs = Int((ProcessInfo.processInfo.systemUptime - startedAt) * 1_000)
        if durationMs >= 24 {
          FeatureDiagnostics.record(.chineseInput, .slow, durationMs: durationMs)
        }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
          if self.candidates != compact { self.candidates = compact }
          self.candidateLookupSpelling = prefix
          self.exactPhraseSpelling = exactPhrase ? prefix : nil
          self.recognizedLatinSpelling = recognizedLatin ? prefix : nil
          let expanded = gridVisible ? ranked : []
          if self.expandedCandidates != expanded { self.expandedCandidates = expanded }
        }
      }
    } else {
      if !self.candidates.isEmpty { self.candidates.removeAll() }
      if !self.expandedCandidates.isEmpty { self.expandedCandidates.removeAll() }
      self.candidateLookupSpelling = ""
      self.exactPhraseSpelling = nil
      self.recognizedLatinSpelling = nil
    }

    let typed = self.page == .letters
      ? LatinWordSuggestionPolicy.trailingWord(in: self.proxy.documentContextBeforeInput())
      : nil
    self.activeLatinWord = typed
    self.latinRefreshTask?.cancel()
    if typed == nil, self.page == .letters, self.composition.isEmpty,
       let owner = self.proxy.shapeLiteralCaret(), owner.before?.last?.isWhitespace == true {
      self.nextLatinWords = LatinWordSuggestions.shared.nextWords(
        after: owner.before,
        preferred: SharedSettings().preferredTypingLanguages
      )
      self.nextLatinCaret = self.nextLatinWords.isEmpty ? nil : owner
    } else {
      self.clearLatinContinuations()
    }
    guard let typed else {
      self.latinSuggestions.removeAll()
      self.expandedLatinSuggestions.removeAll()
      return
    }
    let preferred = SharedSettings().preferredTypingLanguages
    let immediate = LatinWordSuggestions.shared.fastChoices(
      for: typed, preferred: preferred, spellCheckEnabled: self.explicitLatinSpellCheckingEnabled
    )
    if self.latinSuggestions != immediate { self.latinSuggestions = immediate }

    self.latinRefreshTask = Task { @MainActor in
      do { try await Task.sleep(for: .milliseconds(45)) } catch { return }
      guard !Task.isCancelled, self.keyboardState.documentEpoch == lookupEpoch,
            self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions,
            self.activeLatinWord == typed,
            LatinWordSuggestionPolicy.trailingWord(
              in: self.proxy.documentContextBeforeInput()
            ) == typed else { return }
      let startedAt = ProcessInfo.processInfo.systemUptime
      let context = self.proxy.documentContextBeforeInput()
      let epoch = lookupEpoch
      let contextualPhrase: LatinPhraseSuggestionPolicy.Match?
      if self.showsSpellingCorrections && !self.isCursorTracking {
        let authored = LatinPhraseSuggestionPolicy.suggestion(
          before: context,
          allowsEnglishPhrases: LatinWordSuggestionPolicy.preferredCodes(preferred).contains("en")
        )
        contextualPhrase = authored
          ?? LatinWordSuggestions.shared.contextualPhrase(before: context, preferred: preferred)
      } else {
        contextualPhrase = nil
      }
      let values = LatinWordSuggestions.shared.choices(
        for: typed, preferred: preferred,
        context: context, limit: 48,
        spellCheckEnabled: self.explicitLatinSpellCheckingEnabled
      )
      guard !Task.isCancelled, self.keyboardState.documentEpoch == lookupEpoch,
            self.keyboardState.hostInputTraits.allowsExplicitLatinTextSuggestions,
            self.activeLatinWord == typed else { return }
      let durationMs = Int((ProcessInfo.processInfo.systemUptime - startedAt) * 1_000)
      if durationMs >= 45 {
        FeatureDiagnostics.record(.language, .slow, durationMs: durationMs)
      }
      let compact = Array(values.prefix(9))
      var noAnimation = Transaction(animation: nil)
      noAnimation.disablesAnimations = true
      withTransaction(noAnimation) {
        if compact != self.latinSuggestions { self.latinSuggestions = compact }
        self.contextualLatinPhrase = contextualPhrase
        self.contextualPhraseAnchor = contextualPhrase == nil ? nil : context
        self.contextualPhraseEpoch = contextualPhrase == nil ? nil : epoch
        let expanded = self.showsCandidateGrid && self.isLatinGrid ? values : []
        if expanded != self.expandedLatinSuggestions {
          self.expandedLatinSuggestions = expanded
        }
      }
    }
  }

  private func beginCursorTracking() {
    self.clearShapeComposition()
    self.swipeAlternatives.removeAll()
    self.swipeCaret = nil
    self.cursorRefreshTask?.cancel()
    self.latinRefreshTask?.cancel()
    self.cantoneseRefreshTask?.cancel()
    self.isCursorTracking = true
    self.swipeTrail.clear()
    self.clearCantoneseContinuations()
    self.clearLatinContinuations()
    self.activeLatinWord = nil
    self.latinSuggestions.removeAll()
    self.expandedLatinSuggestions.removeAll()
    self.candidates.removeAll()
    self.expandedCandidates.removeAll()
    self.candidateLookupSpelling = ""
    self.showsCandidateGrid = false
  }

  private func endCursorTracking() {
    self.isCursorTracking = false
    self.cursorRefreshTask?.cancel()
    self.cursorRefreshTask = Task { @MainActor in
      do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
      guard !Task.isCancelled, !self.isCursorTracking else { return }
      if !self.composition.isEmpty && !self.trackedTextMatches {
        self.clearComposition()
      }
      self.refreshAutomaticShift()
      self.updateCandidates()
    }
  }

  private func clearComposition() {
    self.composition.clear()
    self.cantoneseRefreshTask?.cancel()
    self.candidates.removeAll()
    self.expandedCandidates.removeAll()
    self.candidateLookupSpelling = ""
    self.exactPhraseSpelling = nil
    self.recognizedLatinSpelling = nil
    self.showsCandidateGrid = false
  }

  private func interceptAlphabeticDelete() -> Bool {
    if self.usesShapeMode && !self.shapeBuffer.isEmpty {
      self.shapeBuffer.removeLast()
      if !self.shapeLatinBuffer.isEmpty { self.shapeLatinBuffer.removeLast() }
      self.updateCandidates()
      return true
    }
    if let word = self.swipeAlternatives.first,
       self.hasOwnedSwipeContext(self.swipeCaret) {
      self.clearSwipeAlternatives()
      for _ in 0..<(word.count + 1) { self.proxy.deleteBackward() }
      self.updateCandidates()
      self.refreshAutomaticShift()
      return true
    }
    self.clearSwipeAlternatives()
    return false
  }

  private func deleteCompositionCharacter() -> Bool {
    if self.usesShapeMode && !self.shapeBuffer.isEmpty {
      self.shapeBuffer.removeLast()
      if !self.shapeLatinBuffer.isEmpty { self.shapeLatinBuffer.removeLast() }
      self.updateCandidates()
      return true
    }
    guard self.offersCantonese, self.trackedTextMatches,
      let canonical = JyutpingDictionary.shared.exactRomanization(for: self.composition.buffer),
      let count = CantoneseSyllableEditing.lastSyllableLength(
        typed: self.composition.buffer, canonical: canonical
      )
    else { return false }

    self.composition.removeLast(count)
    KeyboardInputTrace.record(.syllableDeleted)
    for _ in 0..<count { self.proxy.deleteBackward() }
    self.updateCandidates()
    self.refreshAutomaticShift()
    return true
  }

  private func handleHostDeletion() {
    self.typedHongKongShorthand = nil
    self.clearCantoneseContinuations()

    if !self.composition.isEmpty { _ = self.composition.backspace() }
    if !self.composition.isEmpty && !self.trackedTextMatches {
      self.clearComposition()
    } else {
      self.updateCandidates()
    }
    self.refreshAutomaticShift()
  }

  @discardableResult
  private func chooseLatinSuggestion(
    _ text: String, replacing typed: String, anchor: LatinWordSuggestionPolicy.ExplicitAnchor,
    learnedSuggestion: LatinWordSuggestion? = nil
  ) -> Bool {
    let mayLearn = self.keyboardState.hostInputTraits.allowsManualTextSuggestions
    guard self.keyboardState.documentEpoch == anchor.epoch, !self.isCursorTracking,
          self.canSelectSuggestion(text), anchor.typed == typed,
          self.proxy.replaceExplicitLatinWord(typed, text, anchor) else {
      // The visible candidate may outlive its host selection or cursor position.
      // Refresh instead of applying any edit or training on a rejected tap.
      self.updateCandidates()
      return false
    }
    self.latinRefreshTask?.cancel()
    self.clearComposition()
    self.activeLatinWord = nil
    self.latinSuggestions.removeAll()
    KeyboardTouchLearning.shared.invalidate()
    if let learnedSuggestion, mayLearn, self.keyboardState.hostInputTraits.allowsManualTextSuggestions {
      LatinWordSuggestions.shared.remember(learnedSuggestion)
    }
    KeyboardInputTrace.record(.latinSuggestionChosen)
    self.refreshAutomaticShift()
    self.updateCandidates()
    return true
  }

  private func chooseTypingEmoji(
    _ emoji: String, replacing word: String, in context: String, expectedEpoch: UUID
  ) {
    guard self.keyboardState.documentEpoch == expectedEpoch,
          self.showsLetterCandidates, !self.isCursorTracking, self.shapeBuffer.isEmpty,
          self.proxy.documentContextBeforeInput() == context,
          EmojiCatalog.typingMatch(before: context) == EmojiTypingIndex.Match(source: word, emoji: emoji),
          self.proxy.replaceTrailingLatinWord(word, emoji, context) else { return }
    _ = EmojiCatalog.remember(emoji)
    KeyboardTouchLearning.shared.invalidate()
    self.latinRefreshTask?.cancel()
    self.clearComposition()
    self.clearCantoneseContinuations()

    self.refreshAutomaticShift()
    self.updateCandidates()
  }

  private func choose(_ candidate: JyutpingCandidate, explicitSelection: Bool = true) {
    self.dismissHeldSpelling()
    guard self.canSelectSuggestion(candidate.text) else { return }
    guard self.candidateLookupSpelling == self.composition.buffer else {
      FeatureDiagnostics.record(.chineseInput, .rejected)
      return
    }
    guard self.trackedTextMatches else {
      FeatureDiagnostics.record(.chineseInput, .rejected)
      self.clearComposition()
      return
    }
    let typedSpelling = self.composition.buffer
    let count = typedSpelling.count
    self.clearComposition()
    KeyboardTouchLearning.shared.invalidate()
    for _ in 0..<count { self.proxy.deleteBackward() }
    self.proxy.insertText(candidate.text)
    self.prepareCantoneseContinuations(after: candidate.text)
    KeyboardInputTrace.record(.candidateChosen)
    JyutpingDictionary.shared.remember(candidate, typed: typedSpelling, explicitSelection: explicitSelection && self.keyboardState.hostInputTraits.allowsManualTextSuggestions)
    self.refreshAutomaticShift()
    self.updateCandidates()
  }


  private func toggleChineseModeLock() {
    guard self.offersCantonese else { return }
    self.chineseModeLocked.toggle()
    FeatureDiagnostics.record(.chineseInput, self.chineseModeLocked ? .started : .stopped)
  }

  private func cycleChineseMode() {
    guard self.offersCantonese else { return }
    guard !self.chineseModeLocked else {
      FeatureDiagnostics.record(.chineseInput, .blocked)
      return
    }
    let next = ChineseInputMode.nextInCycle(
      after: self.chineseMode, enabled: self.chineseModeCycle, locked: self.chineseModeLocked
    )
    guard next != self.chineseMode else { return }
    FeatureDiagnostics.record(.chineseInput, .selected)
    self.clearComposition()
    self.clearShapeComposition()
    self.clearCantoneseContinuations()
    self.swipeAlternatives.removeAll()
    self.swipeCaret = nil
    self.chineseModeRaw = next.rawValue
    self.updateCandidates()
  }

  private func appendShapeCode(_ raw: String) {
    guard self.usesShapeMode else { return }
    let code = raw.lowercased()
    let allowed = self.chineseMode == .stroke ? "nm,./"
      : "abcdefghijklmnopqrstuvwxyz"
    let maximum = self.chineseMode == .stroke ? 64 : 32
    guard code.count == 1, code.allSatisfy({ allowed.contains($0) }),
          self.shapeBuffer.count < maximum else { return }
    if self.shapeBuffer.isEmpty {
      self.shapeHostAnchor = self.proxy.documentContextBeforeInput()
      self.unmatchedShapeLiteralCaret = self.chineseMode == .stroke ? nil : self.proxy.shapeLiteralCaret()
    }
    self.shapeBuffer += code
    if self.chineseMode != .stroke { self.shapeLatinBuffer += raw }
    self.clearCantoneseContinuations()
    self.swipeAlternatives.removeAll()
    self.swipeCaret = nil
    self.lastShiftTap = nil
    self.shiftActive = false
    self.updateCandidates()
  }

  private func deleteShapeStroke() {
    if self.shapeBuffer.isEmpty {
      self.proxy.deleteBackward()
    } else {
      self.shapeBuffer.removeLast()
      if !self.shapeLatinBuffer.isEmpty { self.shapeLatinBuffer.removeLast() }
      self.updateCandidates()
    }
  }

  private func clearShapeComposition() {
    self.shapeBuffer = ""
    self.shapeLatinBuffer = ""
    self.latinRefreshTask?.cancel()
    self.latinSuggestions.removeAll()
    self.shapeHostAnchor = nil
    self.unmatchedShapeLiteralCaret = nil
    self.shapeCandidates.removeAll()
    self.expandedShapeCandidates.removeAll()
    self.showsCandidateGrid = false
  }

  @discardableResult
  private func commitShapeLatin(
    _ text: String, addSpace: Bool, requiresVerifiedCaret: Bool = false
  ) -> Bool {
    if requiresVerifiedCaret && !ChineseShapeBoundaryPolicy.canCommitUnmatchedLiteral(
      at: self.unmatchedShapeLiteralCaret, current: self.proxy.shapeLiteralCaret()
    ) {
      return false
    }
    guard self.usesShapeMode, self.chineseMode != .stroke,
          !self.shapeLatinBuffer.isEmpty,
          self.shapeHostAnchor == self.proxy.documentContextBeforeInput() else {
      if !requiresVerifiedCaret { self.clearShapeComposition() }
      return false
    }
    self.clearShapeComposition()
    self.proxy.insertText(ChineseShapeBoundaryPolicy.literalPayload(text, addSpace: addSpace))
    self.clearCantoneseContinuations()

    KeyboardInputTrace.record(.latinKept)
    self.refreshAutomaticShift()
    self.updateCandidates()
    return true
  }

  private func insertShapePunctuation(_ symbol: String) {
    self.clearShapeComposition()
    self.handleCharacter(symbol)
  }

  private func chooseShape(_ candidate: ChineseShapeCandidate) {
    guard self.canSelectSuggestion(candidate.text) else { return }
    guard self.usesShapeMode, !self.shapeBuffer.isEmpty,
          candidate.mode == self.chineseMode else { return }
    guard self.shapeHostAnchor == self.proxy.documentContextBeforeInput() else {
      FeatureDiagnostics.record(.chineseInput, .rejected)
      self.clearShapeComposition()
      return
    }
    let typedCode = self.shapeBuffer
    self.clearShapeComposition()
    KeyboardTouchLearning.shared.invalidate()
    self.proxy.insertText(candidate.text)
    ChineseShapeDictionary.shared.remember(candidate, typedCode: typedCode)
    self.prepareCantoneseContinuations(after: candidate.text)
    KeyboardInputTrace.record(.candidateChosen)
    self.refreshAutomaticShift()
    self.updateCandidates()
  }

  private func commitShapeBoundary(addSpace: Bool) -> Bool {
    let first = self.shapeCandidates.first
    if self.chineseMode != .stroke,
       first?.requiresSelection == true || LatinWordSuggestions.shared.recognizesWholeWord(
         self.shapeLatinBuffer, preferred: SharedSettings().preferredTypingLanguages
       ) {
      return self.commitShapeLatin(self.shapeLatinBuffer, addSpace: addSpace)
    }
    if let literal = ChineseShapeBoundaryPolicy.unmatchedLiteral(
      mode: self.chineseMode, typed: self.shapeLatinBuffer, hasShapeCandidate: first != nil
    ) {
      return self.commitShapeLatin(literal, addSpace: addSpace, requiresVerifiedCaret: true)
    }
    if let first {
      guard !first.requiresSelection else { return false }
      self.chooseShape(first)
    } else {
      self.clearShapeComposition()
      self.updateCandidates()
    }
    return true
  }

  private func handleSpace() {
    KeyboardTouchLearning.shared.invalidate()
    if self.usesShapeMode && !self.shapeBuffer.isEmpty {
      _ = self.commitShapeBoundary(addSpace: true)
      return
    }
    if self.offersCantonese && !self.usesShapeMode && !self.composition.isEmpty {
      let spelling = self.composition.buffer
      let available = self.candidateLookupSpelling == spelling && !self.candidates.isEmpty
        ? self.candidates : JyutpingDictionary.shared.candidates(for: spelling)
      if let first = available.first,
         first.text.count >= 2,
         !first.requiresSelection,
         !first.isPronunciationMatch,
         !JyutpingDictionary.shared.requiresExplicitSelection(for: first.text),
         CantonesePhraseCommitPolicy.commitsFirstOnSpace(
           spelling: spelling, firstCandidate: first.text,
           hasExactEntry: JyutpingDictionary.shared.hasExactEntry(for: spelling),
           hostMatches: self.trackedTextMatches,
           recognizesLatinWord: LatinWordSuggestions.shared.recognizesWholeWord(
             spelling, preferred: SharedSettings().preferredTypingLanguages
           )
         ) {
        self.candidateLookupSpelling = spelling
        self.choose(first, explicitSelection: false)
        return
      }
    }
    self.swipeAlternatives.removeAll()
    self.swipeCaret = nil
    self.clearCantoneseContinuations()

    let returnToLetters = self.page != .letters && self.lastInputWasSymbol
    self.applyAutomaticLatinCorrection()
    self.clearComposition()
    self.proxy.insertSpace()
    if returnToLetters { self.page = .letters }
    self.lastInputWasSymbol = false
    KeyboardInputTrace.record(.spaceCommitted)
    self.refreshAutomaticShift()
    self.updateCandidates()
  }

  private func applyAutomaticLatinCorrection(allowSymbolBoundary: Bool = false) {
    guard self.autoCorrectionEnabled, self.page == .letters || allowSymbolBoundary,
          !self.usesShapeMode, !self.isCursorTracking,
          !self.keyboardState.hostInputTraits.disallowsAutoCorrection,
          let context = self.proxy.documentContextBeforeInput(),
          let typed = LatinWordSuggestionPolicy.trailingWord(in: context),
          LatinWordSuggestionPolicy.canReplace(typed, in: context) else { return }
    if self.offersCantonese && !self.composition.isEmpty {
      // Evaluate the current spelling, not a possibly stale debounced grid.
      guard self.trackedTextMatches,
            self.composition.buffer.caseInsensitiveCompare(typed) == .orderedSame,
            !JyutpingDictionary.shared.hasExactEntry(for: self.composition.buffer) else { return }
    }
    let epoch = self.keyboardState.documentEpoch
    let startedAt = ProcessInfo.processInfo.systemUptime
    guard let correction = LatinWordSuggestions.shared.automaticCorrection(
      for: typed, preferred: SharedSettings().preferredTypingLanguages, context: context
    ) else { return }
    guard epoch == self.keyboardState.documentEpoch,
          self.proxy.replaceTrailingLatinWord(typed, correction, context) else {
      FeatureDiagnostics.record(.latinCorrection, .rejected)
      return
    }
    self.clearComposition()
    self.latinRefreshTask?.cancel()
    self.activeLatinWord = nil
    self.latinSuggestions.removeAll()
    FeatureDiagnostics.record(.latinCorrection, .completed,
                              durationMs: Int((ProcessInfo.processInfo.systemUptime - startedAt) * 1_000))
  }

  private func handleReturn() {
    if self.usesShapeMode && !self.shapeBuffer.isEmpty,
       !self.commitShapeBoundary(addSpace: false) { return }
    self.applyAutomaticLatinCorrection()
    self.swipeAlternatives.removeAll()
    self.swipeCaret = nil
    self.clearCantoneseContinuations()

    self.lastInputWasSymbol = false
    self.clearComposition()
    self.proxy.insertText("\n")
    self.refreshAutomaticShift()
    self.updateCandidates()
  }

  private func syncExpectedLetterRows() {
    self.keyboardState.expectsAlphabeticTouchRows =
      !self.showsEmojiPage && self.page == .letters
      && !(self.usesShapeMode && self.chineseMode == .stroke)
  }

  private func openEmojiPage() {
    self.emojiReturnPage = self.page
    self.cantoneseRefreshTask?.cancel()
    self.swipeAlternatives.removeAll()
    self.swipeCaret = nil
    self.clearCantoneseContinuations()
    self.clearLatinContinuations()
    self.swipeTrail.clear()
    self.latinRefreshTask?.cancel()
    self.cursorRefreshTask?.cancel()
    self.activeLatinWord = nil
    self.showsCandidateGrid = false
    self.showsEmojiPage = true
    FeatureDiagnostics.record(.keyboardEmoji, .started)
  }

  private func insertEmoji(_ emoji: String) {
    let epoch = self.keyboardState.documentEpoch
    let preserveShape = !self.shapeBuffer.isEmpty
      && self.shapeHostAnchor == self.proxy.documentContextBeforeInput()
    let beforeInsertion = preserveShape && self.unmatchedShapeLiteralCaret != nil
      ? self.proxy.shapeLiteralCaret() : nil
    self.clearComposition()
    self.proxy.insertText(emoji)
    if preserveShape && epoch == self.keyboardState.documentEpoch {
      self.shapeHostAnchor = self.proxy.documentContextBeforeInput()
      // The emoji overlay keeps shape preedit. Rebase literal proof only for
      // our own verified insertion, never across an unproven host/caret change.
      self.unmatchedShapeLiteralCaret = ChineseShapeBoundaryPolicy.rebaseAfterOwnInsertion(
        original: self.unmatchedShapeLiteralCaret, beforeInsertion: beforeInsertion,
        afterInsertion: beforeInsertion == nil ? nil : self.proxy.shapeLiteralCaret(), inserted: emoji
      )
    } else if !self.shapeBuffer.isEmpty {
      self.clearShapeComposition()
    }

    self.refreshAutomaticShift()
  }

  private func closeEmojiPage(returningTo page: AlphabeticPage) {
    self.showsEmojiPage = false
    self.page = page
    self.updateCandidates()
    FeatureDiagnostics.record(.keyboardEmoji, .completed)
  }

  private func toggleNumberPage() {
    // Returning to ABC keeps the exact digit-started hint until the text/caret changes.
    if self.page != .numbers { self.typedHongKongShorthand = nil }
    if self.usesShapeMode && !self.shapeBuffer.isEmpty {
      self.clearShapeComposition()
    }
    self.lastInputWasSymbol = false
    self.page = self.page == .letters ? .numbers : .letters
    self.updateCandidates()
  }

  private func applyHostKeyboardLayout() {
    self.typedHongKongShorthand = nil
    self.clearComposition()
    self.clearShapeComposition()
    self.page = self.keyboardState.hostInputTraits.prefersNumberPage
      ? .numbers : .letters
    self.refreshAutomaticShift()
    self.updateCandidates()
  }

  private func refreshAutomaticShift() {
    guard !self.capsLock else { return }
    self.shiftActive = !self.keyboardState.hostInputTraits.prefersLowercase
      && self.autoCapitalize
      && SentenceCapitalization.shouldUseUppercase(after: self.proxy.documentContextBeforeInput())
  }

  private func tapShift() {
    let now = Date()
    if let lastShiftTap, now.timeIntervalSince(lastShiftTap) < 0.38 {
      self.capsLock = !self.capsLock
      self.shiftActive = self.capsLock
      self.lastShiftTap = nil
    } else {
      if self.capsLock {
        self.capsLock = false
        self.shiftActive = false
      } else {
        self.shiftActive.toggle()
      }
      self.lastShiftTap = now
    }
  }

  private static let numbersRow1 = ["1","2","3","4","5","6","7","8","9","0"]
  private static let numbersRow2 = ["-","/",":",";","(",")","$","&","@","\""]
  private static let symbolsRow1 = ["[","]","{","}","#","%","^","*","+","="]
  private static let symbolsRow2 = ["_","\\","|","~","<",">","€","£","¥","•"]
}

private enum AlphabeticPage {
  case letters
  case numbers
  case symbols
}


@MainActor
private final class SwipeTrailState: ObservableObject {
  @Published private(set) var points = [LatinSwipePoint]()

  func update(_ next: [LatinSwipePoint]) {
    guard self.points != next else { return }
    self.points = next
  }

  func clear() {
    guard !self.points.isEmpty else { return }
    self.points.removeAll(keepingCapacity: true)
  }
}

private struct SwipeTrailOverlay: View {
  @ObservedObject var trail: SwipeTrailState

  var body: some View {
    if self.trail.points.count > 1 {
      ActiveSwipeTrail(points: self.trail.points)
    }
  }
}

private struct ActiveSwipeTrail: UIViewRepresentable {
  let points: [LatinSwipePoint]

  func makeUIView(context: Context) -> SwipeTrailDrawingView {
    let view = SwipeTrailDrawingView(frame: .zero)
    view.backgroundColor = .clear
    view.isOpaque = false
    view.isUserInteractionEnabled = false
    return view
  }

  func updateUIView(_ view: SwipeTrailDrawingView, context: Context) {
    view.setPoints(self.points)
  }
}

private final class SwipeTrailDrawingView: UIView {
  private var points = [LatinSwipePoint]()

  func setPoints(_ next: [LatinSwipePoint]) {
    guard self.points != next else { return }
    self.points = next
    self.setNeedsDisplay()
  }

  override func draw(_ rect: CGRect) {
    guard self.points.count > 1, let context = UIGraphicsGetCurrentContext() else { return }
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setLineWidth(5.5.kbScaled)
    context.setStrokeColor(UIColor.label.withAlphaComponent(0.26).cgColor)
    let first = self.points[0]
    let last = self.points[self.points.count - 1]
    context.beginPath()
    context.move(to: CGPoint(x: first.x, y: first.y))
    // Smooth the joined centerline and stroke it once, so alpha does not
    // accumulate at individual sample boundaries.
    if self.points.count > 2 {
      for i in 1..<(self.points.count - 1) {
        let a = self.points[i]
        let b = self.points[i + 1]
        context.addQuadCurve(
          to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2),
          control: CGPoint(x: a.x, y: a.y)
        )
      }
    }
    context.addLine(to: CGPoint(x: last.x, y: last.y))
    context.strokePath()
  }
}


