import SwiftUI
import UIKit

struct AlphabeticTouchRow: View {
  let letters: [String]
  let appearanceRevision: Int
  let uppercase: Bool
  var currentUppercase: (() -> Bool)? = nil
  var swipeContext: (() -> String?)? = nil
  let horizontalInset: CGFloat
  let topHitInset: CGFloat
  let bottomHitInset: CGFloat
  let typedContext: String?
  let completionWords: [String]
  let adaptiveTouchEnabled: Bool
  let swipeEnabled: Bool
  let swipeArrangement: LetterKeyArrangement
  let swipeRowIndex: Int
  let chineseInputMode: ChineseInputMode
  let onSwipe: ([String]) -> Void
  let onSwipePath: ([LatinSwipePoint]) -> Void
  let onInsert: (String) -> Void

  @State private var activeIndex: Int?
  @State private var releasedHighlightIndex: Int?
  @State private var releaseHighlightTask: Task<Void, Never>?
  @State private var showingAlternates = false
  @State private var alternateIndex = 0
  @State private var initialX: CGFloat = 0
  @State private var holdTask: Task<Void, Never>?
  @State private var swipeSession = LatinSwipeSession()
  @State private var isGliding = false

  private var insertionUppercase: Bool { self.currentUppercase?() ?? self.uppercase }

  private var bandHeight: CGFloat {
    KeyboardChromeMetrics.keyHeight + self.topHitInset + self.bottomHitInset
  }

  var body: some View {
    GeometryReader { geometry in
      let weights = KeyTouchPrediction.weights(
        typed: self.typedContext, completions: self.completionWords, row: self.letters
      )
      HStack(spacing: 0) {
        ForEach(Array(self.letters.enumerated()), id: \.offset) { index, letter in
          AlphabeticLetterKey(
            letter: letter,
            uppercase: self.uppercase,
            column: index,
            rowCount: self.letters.count,
            secondarySymbol: LetterKeySecondary.symbol(row: self.swipeRowIndex, index: index) ?? "",
            hintOverride: ChineseShapeKeys.hint(for: letter, mode: self.chineseInputMode),
            pressed: self.activeIndex == index || self.releasedHighlightIndex == index,
            choosing: self.activeIndex == index && self.showingAlternates,
            selected: self.alternateIndex
          )
          .frame(maxWidth: .infinity)
          .accessibilityAddTraits(.isButton)
          .accessibilityAction {
            KeyboardHaptics.key()
            self.onInsert(self.insertionUppercase ? letter.uppercased() : letter.lowercased())
          }
        }
      }
      .padding(.horizontal, self.horizontalInset)
      .padding(.top, self.topHitInset)
      .frame(width: geometry.size.width, height: self.bandHeight, alignment: .top)
      .contentShape(Rectangle())
      .overlay {
        ImmediateKeyTouchSurface(
          resetToken: self.appearanceRevision,
          allowsRollover: true,
          onBegan: { point in
            self.beginTouch(at: point, width: geometry.size.width, weights: weights)
          },
          onMoved: { point, start in
            self.moveTouch(at: point, startingAt: start,
                           width: geometry.size.width, weights: weights)
          },
          onEnded: { point in
            self.finishTouch(at: point, width: geometry.size.width, weights: weights)
          },
          onCancelled: {
            KeyboardTouchLearning.shared.invalidate()
            self.onSwipePath([])
            self.reset()
          }
        )
        .frame(width: geometry.size.width, height: self.bandHeight)
        .accessibilityHidden(true)
      }
    }
    .frame(height: self.bandHeight)
    .zIndex(self.activeIndex == nil ? 0 : 10)
    .onAppear {
      FeatureDiagnostics.record(.keyboardRender, .letterRowMounted)
    }
    .onChange(of: self.appearanceRevision) { _, _ in self.cancelTouch() }
    .onDisappear { self.cancelTouch() }
  }

  private func cancelTouch() {
    self.onSwipePath([])
    self.releaseHighlightTask?.cancel()
    self.releasedHighlightIndex = nil
    self.reset()
  }

  private func target(at x: CGFloat, width: CGFloat, weights: [Double]) -> Int? {
    KeyTouchMap.keyIndex(
      at: Double(x),
      width: Double(width),
      keyCount: self.letters.count,
      horizontalInset: Double(self.horizontalInset),
      weights: weights,
      calibrations: self.adaptiveTouchEnabled
        ? KeyboardExperimentMetrics.calibration(
            row: self.swipeRowIndex, keyCount: self.letters.count
          ) : []
    )
  }

  private func swipeWidth(for rowWidth: CGFloat) -> Double {
    if self.swipeRowIndex == 2 {
      return Double(rowWidth
        + (2 * (KeyboardLayoutGeometry.alphabetSpecialRowInset + 50
          + KeyboardLayoutGeometry.alphabetSpecialGap)).kbScaled)
    }
    return Double(rowWidth)
  }

  private func swipePoint(_ local: CGPoint) -> LatinSwipePoint {
    let xOffset: CGFloat = self.swipeRowIndex == 2
      ? (KeyboardLayoutGeometry.alphabetSpecialRowInset + 50
        + KeyboardLayoutGeometry.alphabetSpecialGap).kbScaled : 0
    let key = KeyboardChromeMetrics.keyHeight
    let gap = KeyboardLayoutGeometry.alphabetRowSpacing.kbScaled
    let yOffset: CGFloat = self.swipeRowIndex == 0 ? 0
      : self.swipeRowIndex == 1 ? key + gap / 2
      : 2 * key + 1.5 * gap
    return LatinSwipePoint(x: Double(local.x + xOffset),
                           y: Double(local.y + yOffset))
  }

  private func beginTouch(at point: CGPoint, width: CGFloat, weights: [Double]) {
    self.onSwipePath([])
    self.reset()
    if self.swipeEnabled {
      self.swipeSession.begin(
        self.swipePoint(point), arrangement: self.swipeArrangement,
        width: self.swipeWidth(for: width)
      )
    }
    self.handleTouch(at: point.x, startingAt: point.x, width: width, weights: weights)
  }

  private func moveTouch(
    at point: CGPoint, startingAt start: CGPoint,
    width: CGFloat, weights: [Double]
  ) {
    if self.swipeEnabled && !self.showingAlternates {
      self.swipeSession.append(
        self.swipePoint(point), arrangement: self.swipeArrangement,
        width: self.swipeWidth(for: width)
      )
      if self.swipeSession.travelDistance >= 16 {
        self.onSwipePath(self.swipeSession.points)
      }
      if self.isGliding || self.swipeSession.isLikelyGlide {
        self.isGliding = true
        KeyboardTouchLearning.shared.invalidate()
        self.holdTask?.cancel()
        self.activeIndex = nil
        return
      }
    }
    self.handleTouch(at: point.x, startingAt: start.x, width: width, weights: weights)
  }

  private func finishTouch(at point: CGPoint, width: CGFloat, weights: [Double]) {
    self.onSwipePath([])
    if self.swipeEnabled && !self.showingAlternates {
      self.swipeSession.append(
        self.swipePoint(point), arrangement: self.swipeArrangement,
        width: self.swipeWidth(for: width), forceEndpoint: true
      )
    }
    if !self.showingAlternates && (self.isGliding
        || (self.swipeEnabled && self.swipeSession.isLikelyGlide)) {
      let startedAt = ProcessInfo.processInfo.systemUptime
      let vocabulary = LatinWordSuggestions.shared.swipeVocabulary(
        path: self.swipeSession.points, arrangement: self.swipeArrangement,
        width: self.swipeWidth(for: width), preferred: SharedSettings().preferredTypingLanguageIdentifiers,
        context: self.swipeContext?()
      )
      let matches = LatinSwipeDecoder.rank(
        path: self.swipeSession.points, arrangement: self.swipeArrangement,
        fullWidth: self.swipeWidth(for: width), words: vocabulary.words,
        lexicalBonuses: vocabulary.bonuses
      )
      FeatureDiagnostics.record(.swipe, matches.isEmpty ? .fallback : .completed,
                                durationMs: Int((ProcessInfo.processInfo.systemUptime - startedAt) * 1_000))
      self.reset()
      if !matches.isEmpty {
        self.onSwipe(matches)
      }
      return
    }
    self.endTouch(at: point.x, width: width, weights: weights)
    self.swipeSession.reset()
  }

  private func handleTouch(
    at x: CGFloat, startingAt start: CGFloat, width: CGFloat, weights: [Double]
  ) {
    guard !self.letters.isEmpty else { return }
    if self.activeIndex == nil {
      guard let index = self.target(at: start, width: width, weights: weights) else { return }
      self.releaseHighlightTask?.cancel()
      self.releasedHighlightIndex = nil
      self.activeIndex = index
      self.initialX = start
      self.showingAlternates = false
      self.alternateIndex = 0
      KeyboardHaptics.key()
      self.scheduleAlternates(for: index)
    } else if self.showingAlternates, let index = self.activeIndex {
      self.alternateIndex = LetterHoldNavigation.selectedIndex(
        initialX: Double(self.initialX), currentX: Double(x),
        expandsLeft: LetterHoldNavigation.expandsLeft(
          column: index, keyCount: self.letters.count
        ),
        count: self.options(for: index).count, step: Double(32.kbScaled)
      )
    } else if let newIndex = self.target(at: x, width: width, weights: weights),
              self.activeIndex != newIndex {
      self.holdTask?.cancel()
      self.activeIndex = newIndex
      self.initialX = x
      KeyboardHaptics.key()
      self.scheduleAlternates(for: newIndex)
    }
  }

  private func endTouch(at x: CGFloat, width: CGFloat, weights: [Double]) {
    guard let active = self.activeIndex else { self.reset(); return }
    let index = self.showingAlternates ? active
      : (self.target(at: x, width: width, weights: weights) ?? active)
    let options = self.options(for: index)
    let output: String
    if self.showingAlternates, !options.isEmpty {
      output = options[min(self.alternateIndex, options.count - 1)]
    } else {
      output = self.insertionUppercase
        ? self.letters[index].uppercased() : self.letters[index].lowercased()
    }
    if self.showingAlternates {
      KeyboardTouchLearning.shared.invalidate()
    } else {
      KeyboardTouchLearning.shared.recordTap(
        row: self.swipeRowIndex, index: index, keyCount: self.letters.count,
        x: Double(x), width: Double(width), inset: Double(self.horizontalInset),
        enabled: self.adaptiveTouchEnabled
      )
    }
    self.reset()
    self.releasedHighlightIndex = index
    self.releaseHighlightTask?.cancel()
    self.releaseHighlightTask = Task { @MainActor in
      do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
      guard !Task.isCancelled else { return }
      self.releasedHighlightIndex = nil
    }
    self.onInsert(output)
  }

  private func options(for index: Int) -> [String] {
    LetterKeyAlternates.holdChoices(
      for: self.letters[index], uppercase: self.insertionUppercase,
      secondary: LetterKeySecondary.symbol(row: self.swipeRowIndex, index: index)
    )
  }

  private func scheduleAlternates(for index: Int) {
    self.holdTask?.cancel()
    guard !self.options(for: index).isEmpty else { return }
    let delay = SharedSettings().keyboardHoldMilliseconds
    self.holdTask = Task { @MainActor in
      do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
      guard !Task.isCancelled, self.activeIndex == index else { return }
      FeatureDiagnostics.record(.keyboardHold, .completed)
      self.showingAlternates = true
      self.alternateIndex = 0
      KeyboardHaptics.key(strength: 0.35)
    }
  }

  private func reset() {
    self.holdTask?.cancel()
    self.holdTask = nil
    self.activeIndex = nil
    self.showingAlternates = false
    self.alternateIndex = 0
    self.isGliding = false
    self.swipeSession.reset()
  }
}
