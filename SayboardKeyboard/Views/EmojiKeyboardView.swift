import SwiftUI

struct EmojiKeyboardView: View {
  let proxy: KeyboardProxy
  @ObservedObject var keyboardState: KeyboardState
  let onAlphabet: () -> Void
  let onNumbers: () -> Void
  let onClose: () -> Void
  let onInsertEmoji: (String) -> Void

  @State private var search = ""
  @State private var searchActive = false
  @State private var searchResults = [EmojiCatalogEntry]()
  @State private var searchShift = false
  @State private var selectedGroup = "Recent"
  @State private var recent = Array(EmojiCatalog.common.prefix(EmojiRecentsStore.pageSize))
  @State private var pageIndex: Int? = 0
  @State private var tonePickerCells = Set<String>()
  @State private var pendingRecentRemoval: EmojiCatalogEntry?

  private let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 8)
  private static let categories: [(name: String, icon: String)] = [
    ("Recent", "clock"), ("Smileys & Emotion", "face.smiling"),
    ("People & Body", "hand.raised"), ("Animals & Nature", "pawprint"),
    ("Food & Drink", "fork.knife"), ("Travel & Places", "car"),
    ("Activities", "sportscourt"), ("Objects", "lightbulb"),
    ("Symbols", "heart"), ("Flags", "flag")
  ]

  private var pages: [(group: String, entries: [EmojiCatalogEntry])] {
    if !self.search.isEmpty {
      let values = self.searchResults
      return stride(from: 0, to: values.count, by: 24).map { start in
        ("Search", Array(values[start..<min(start + 24, values.count)]))
      }
    }
    let recentEntries = self.recent.map {
      EmojiCatalogEntry(group: "Recent", name: $0, emoji: $0)
    }
    var entries: [(group: String, entries: [EmojiCatalogEntry])] = [("Recent", recentEntries)]
    entries += EmojiCatalog.categorizedPages.map {
      (group: $0.group, entries: $0.emoji)
    }
    return entries
  }

  var body: some View {
    VStack(spacing: 0) {
      self.searchToolbar
        .padding(.top, KeyboardLayoutGeometry.alphabetToolbarTopInset.kbScaled)
        .padding(.bottom, KeyboardLayoutGeometry.alphabetToolbarBottomInset.kbScaled)

      ZStack {
        Group {
          if self.searchActive {
            self.searchKeypad
          } else {
            self.emojiPager
          }
        }
        .allowsHitTesting(self.pendingRecentRemoval == nil)
        .accessibilityHidden(self.pendingRecentRemoval != nil)

        if let entry = self.pendingRecentRemoval {
          self.recentRemovalPrompt(entry)
        }
      }
      .frame(height: 3 * KeyboardChromeMetrics.keyHeight
        + 2 * KeyboardLayoutGeometry.alphabetRowSpacing.kbScaled)

      self.bottomRow
        .padding(.top, KeyboardLayoutGeometry.alphabetRowSpacing.kbScaled)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .onAppear { self.recent = EmojiCatalog.recent() }
    .onDisappear {
      self.tonePickerCells.removeAll()
      self.pendingRecentRemoval = nil
    }
    .onChange(of: self.searchActive) { _, _ in self.pendingRecentRemoval = nil }
    .onChange(of: self.search) { previous, query in
      self.pendingRecentRemoval = nil
      self.pageIndex = 0
      self.refreshSearchShift()
      self.searchResults = self.results(for: query)
      if previous.isEmpty && !query.isEmpty {
        FeatureDiagnostics.record(.keyboardEmoji, .firstUpdate)
      }
    }
    .onChange(of: self.pageIndex) { _, index in
      self.pendingRecentRemoval = nil
      guard let index, self.pages.indices.contains(index) else { return }
      self.selectedGroup = self.pages[index].group
    }
  }

  private func refreshSearchShift() {
    self.searchShift = SharedSettings().keyboardAutoCapitalizationEnabled
      && SentenceCapitalization.shouldUseUppercase(after: self.search)
  }

  private func results(for text: String) -> [EmojiCatalogEntry] {
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { return [] }
    let direct = EmojiCatalog.search(query, group: nil)
    guard direct.isEmpty, (3...24).contains(query.count),
          query.allSatisfy({ $0.isASCII && $0.isLetter }),
          SharedSettings().preferredTypingLanguages.contains("yue") else { return direct }
    var seen = Set<String>()
    return JyutpingDictionary.shared.candidates(for: query, limit: 6).flatMap {
      EmojiCatalog.search($0.text, group: nil)
    }.filter { seen.insert($0.emoji).inserted }
  }

  private var emojiPager: some View {
    GeometryReader { geometry in
      let pages = self.pages
      if pages.isEmpty {
        Text("No Emoji found")
          .font(.callout)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ScrollView(.horizontal) {
          LazyHStack(spacing: 0) {
            ForEach(pages.indices, id: \.self) { index in
              self.emojiPage(pages[index], index: index, size: geometry.size)
            }
          }
          .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: self.$pageIndex)
        .scrollIndicators(.hidden)
        .scrollDisabled(!self.tonePickerCells.isEmpty)
        .scrollClipDisabled()
      }
    }
  }

  private func emojiPage(
    _ page: (group: String, entries: [EmojiCatalogEntry]), index: Int, size: CGSize
  ) -> some View {
    let isRecentPage = page.group == "Recent"
    return LazyVGrid(columns: self.columns,
              spacing: KeyboardLayoutGeometry.alphabetRowSpacing.kbScaled) {
      ForEach(Array(page.entries.enumerated()),
              id: \.offset) { column, entry in
        EmojiTouchCell(
          entry: entry,
          column: column % 8,
          row: column / 8,
          cellWidth: max(1, (size.width - 10.kbScaled) / 8),
          pagerSize: size,
          onChoosingChanged: { choosing in
            let id = "\(index):\(column)"
            if choosing { self.tonePickerCells.insert(id) }
            else { self.tonePickerCells.remove(id) }
          },
          onChoose: { choice, tone in
            self.selectEmoji(choice, tone: tone)
          },
          onHoldRecent: isRecentPage ? { self.showRecentRemoval(entry) } : nil,
        )
        .id(entry.emoji)
      }
    }
    .padding(.horizontal, 5.kbScaled)
    .frame(width: size.width, height: size.height,
           alignment: .top)
    .overlay {
      if isRecentPage, page.entries.isEmpty {
        Text("No recent emoji", tableName: "EmojiRecents")
          .font(.callout)
          .foregroundStyle(.secondary)
      }
    }
    .id(index)
  }

  private func showRecentRemoval(_ entry: EmojiCatalogEntry) {
    guard self.pendingRecentRemoval == nil, self.recent.contains(entry.emoji) else { return }
    self.pendingRecentRemoval = entry
  }

  private func removeRecent(_ emoji: String) {
    self.pendingRecentRemoval = nil
    EmojiCatalog.removeRecent(emoji)
    self.recent.removeAll { $0 == emoji }
  }

  private func recentRemovalPrompt(_ entry: EmojiCatalogEntry) -> some View {
    ScrollView {
      VStack(spacing: 5.kbScaled) {
        Text(verbatim: entry.emoji)
          .font(.system(size: 30.kbScaled))
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 12.kbScaled) { self.recentRemovalActions(entry) }
          VStack(spacing: 4.kbScaled) { self.recentRemovalActions(entry) }
        }
      }
      .padding(.vertical, 8.kbScaled)
      .padding(.horizontal, 12.kbScaled)
      .frame(maxWidth: .infinity)
    }
    .scrollBounceBehavior(.basedOnSize)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Color(uiColor: KeyboardPalette.backdrop))
    .accessibilityElement(children: .contain)
    .accessibilityAddTraits(.isModal)
  }

  @ViewBuilder
  private func recentRemovalActions(_ entry: EmojiCatalogEntry) -> some View {
    Button(role: .cancel) {
      self.pendingRecentRemoval = nil
    } label: {
      Text("Cancel", tableName: "EmojiRecents")
        .frame(minHeight: 44.kbScaled)
    }
    .buttonStyle(.bordered)
    Button(role: .destructive) {
      self.removeRecent(entry.emoji)
    } label: {
      Text("Remove from Recents", tableName: "EmojiRecents")
        .frame(minHeight: 44.kbScaled)
    }
    .buttonStyle(.borderedProminent)
  }

  private func selectEmoji(_ choice: String, tone: Int? = nil) {
    KeyboardHaptics.key()
    if let tone { EmojiCatalog.preferredTone = tone }
    self.onInsertEmoji(choice)
    FeatureDiagnostics.record(.keyboardEmoji, .selected)
    self.recent = EmojiCatalog.remember(choice)
  }

  private var searchToolbar: some View {
    HStack(spacing: 4.kbScaled) {
      if self.keyboardState.needsInputModeSwitchKey || self.keyboardState.showGlobeKey {
        NativeInputModeSwitchKey(
          configure: self.keyboardState.configureInputModeListButton,
          iconName: "globe"
        )
        .frame(width: 44.kbScaled, height: KeyboardChromeMetrics.keyHeight)
      }
      HStack(spacing: 4.kbScaled) {
        Image(systemName: "magnifyingglass")
          .foregroundStyle(.secondary)
        Button {
          if !self.searchActive {
            self.refreshSearchShift()
            FeatureDiagnostics.record(.keyboardEmoji, .queued)
          }
          self.searchActive = true
        } label: {
          Text(verbatim: self.search.isEmpty ? "Search Emoji" : self.search)
            .font(.system(size: 16.kbScaled))
            .foregroundStyle(self.search.isEmpty ? .secondary : .primary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        if !self.search.isEmpty {
          Button {
            self.search = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
              .font(.system(size: 16.kbScaled))
              .foregroundStyle(.secondary)
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Clear search text")
        }
      }
      .padding(.horizontal, 8.kbScaled)
      .frame(maxWidth: self.searchActive && !self.search.isEmpty ? 116.kbScaled : .infinity)
      .frame(height: KeyboardChromeMetrics.keyHeight)
      .background(Color(uiColor: KeyboardPalette.keyFill),
                  in: RoundedRectangle(cornerRadius: 12.kbScaled))

      if self.searchActive && !self.search.isEmpty {
        self.searchSuggestions
      }

      Button {
        if self.search.isEmpty {
          self.onClose()
        } else {
          self.search = ""
          self.searchActive = false
        }
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 17.kbScaled, weight: .semibold))
          .frame(width: 44.kbScaled, height: KeyboardChromeMetrics.keyHeight)
          .background(Color(uiColor: KeyboardPalette.keyFill),
                      in: Capsule())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(self.search.isEmpty ? "Close Emoji" : "Clear Emoji search")
    }
    .padding(.horizontal, KeyboardLayoutGeometry.alphabetEdgeInset.kbScaled)
    .frame(height: KeyboardChromeMetrics.keyHeight)
  }

  private var searchSuggestions: some View {
    Group {
      if self.searchResults.isEmpty {
        Text("No Emoji found")
          .font(.caption)
          .foregroundStyle(.secondary)
          .frame(maxWidth: .infinity)
      } else {
        let tone = EmojiCatalog.preferredTone
        ScrollView(.horizontal) {
          HStack(spacing: 0) {
            ForEach(Array(self.searchResults.prefix(12)), id: \.emoji) { entry in
              let emoji = EmojiCatalog.emoji(entry.emoji, withTone: tone)
              Button {
                self.selectEmoji(emoji)
              } label: {
                Text(verbatim: emoji)
                  .font(.system(size: 23.kbScaled))
                  .frame(width: 44.kbScaled, height: KeyboardChromeMetrics.keyHeight)
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityLabel(Text(verbatim: entry.name))
            }
          }
        }
        .scrollIndicators(.hidden)
      }
    }
  }

  private var searchKeypad: some View {
    let arrangement = SharedSettings().keyboardLetterArrangement
    let geometry = KeyboardLayoutGeometry.self
    let halfGap = geometry.alphabetRowSpacing / 2
    return VStack(spacing: 0) {
      self.searchRow(arrangement, row: 0, inset: geometry.alphabetEdgeInset, top: 0, bottom: halfGap)
      self.searchRow(arrangement, row: 1, inset: geometry.alphabetSecondInset, top: halfGap, bottom: halfGap)
      HStack(alignment: .bottom, spacing: geometry.alphabetSpecialGap.kbScaled) {
        KeyButton(
          content: .systemImage(self.searchShift ? "shift.fill" : "shift"),
          fixedWidth: 50.kbScaled, fillOnPress: self.searchShift, sound: .modifier
        ) { self.searchShift.toggle() }
        .accessibilityLabel("Shift")
        self.searchRow(arrangement, row: 2, inset: 0, top: halfGap, bottom: 0)
        RepeatDeleteButton(
          proxy: self.proxy, fixedWidth: 50.kbScaled,
          onDeleteIntercept: self.deleteSearchCharacter,
          onTapDeleteIntercept: self.deleteSearchCharacter,
          hasLocalDeletion: { !self.search.isEmpty }
        )
        .accessibilityLabel("Delete search text")
      }
      .padding(.horizontal, geometry.alphabetSpecialRowInset.kbScaled)
    }
  }

  private func searchRow(
    _ arrangement: LetterKeyArrangement, row: Int, inset: CGFloat, top: CGFloat, bottom: CGFloat
  ) -> some View {
    AlphabeticTouchRow(
      letters: arrangement.rows[row],
      appearanceRevision: self.keyboardState.keyboardAppearanceRevision,
      uppercase: self.searchShift, currentUppercase: { self.searchShift },
      horizontalInset: inset.kbScaled,
      topHitInset: top.kbScaled, bottomHitInset: bottom.kbScaled,
      typedContext: nil, completionWords: [],
      adaptiveTouchEnabled: false, swipeEnabled: false, swipeArrangement: arrangement,
      swipeRowIndex: row, chineseInputMode: .phonetic, onSwipe: { _ in }, onSwipePath: { _ in }
    ) { text in
      self.search += text
      self.refreshSearchShift()
    }
    .frame(height: KeyboardChromeMetrics.keyHeight + top.kbScaled + bottom.kbScaled)
  }

  private func deleteSearchCharacter() -> Bool {
    if !self.search.isEmpty { self.search.removeLast() }
    return true
  }

  private var bottomRow: some View {
    HStack(spacing: KeyboardChromeMetrics.buttonSpacing) {
      KeyButton(content: .symbol("ABC", fontSize: 16), fixedWidth: 50.kbScaled) {
        self.onAlphabet()
      }
      KeyButton(content: .symbol("123", fontSize: 16), fixedWidth: 48.kbScaled) {
        self.onNumbers()
      }
      if self.searchActive {
        KeyButton(content: .text("Space"), sound: .modifier) {
          self.search += " "
        }
        .accessibilityLabel("Space in Emoji search")
      } else {
        ScrollView(.horizontal) {
          HStack(spacing: 4.kbScaled) {
            ForEach(Array(Self.categories.enumerated()), id: \.offset) { _, category in
              Button {
                self.selectedGroup = category.name
                self.search = ""
                self.searchActive = false
                self.pageIndex = self.pages.firstIndex { $0.group == category.name }
              } label: {
                Image(systemName: category.icon)
                  .font(.system(size: 19.kbScaled, weight: .regular))
                  .foregroundStyle(
                    self.selectedGroup == category.name ? Color.primary : Color.secondary
                  )
                  .frame(width: 44.kbScaled, height: KeyboardChromeMetrics.keyHeight)
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityLabel(category.name)
            }
          }
        }
        .scrollIndicators(.hidden)
      }

      if !self.searchActive {
        KeyButton(content: .systemImage("delete.left"), fixedWidth: 46.kbScaled, sound: .delete) {
          self.proxy.deleteBackward()
        }
        .accessibilityLabel("Delete backward")
      }
      KeyButton(content: .systemImage("return.left"), fixedWidth: 48.kbScaled, sound: .modifier) {
        if self.searchActive {
          self.searchActive = false
        } else {
          self.proxy.insertText("\n")
        }
      }
      .accessibilityLabel(self.searchActive ? "Show Emoji results" : "Return")
    }
    .padding(.horizontal, KeyboardLayoutGeometry.alphabetSpecialRowInset.kbScaled)
    .padding(.bottom, 4.kbScaled)
  }
}

private struct EmojiTouchCell: View {
  let entry: EmojiCatalogEntry
  let column: Int
  let row: Int
  let cellWidth: CGFloat
  let pagerSize: CGSize
  let onChoosingChanged: (Bool) -> Void
  let onChoose: (String, Int?) -> Void
  let onHoldRecent: (() -> Void)?

  @Environment(\.layoutDirection) private var layoutDirection
  @State private var pressed = false
  @State private var choosing = false
  @State private var selection = 0
  @State private var latestTouch = CGPoint.zero
  @State private var holdTask: Task<Void, Never>?
  @State private var touchOrigin: CGPoint?

  private var variants: [EmojiCatalogEntry] {
    guard self.onHoldRecent == nil else { return [] }
    return EmojiCatalog.skinVariants(for: self.entry.emoji)
  }

  private var displayedEmoji: String {
    EmojiRecentsStore.presentationGlyph(self.entry.emoji, isRecent: self.onHoldRecent != nil) {
      EmojiCatalog.emoji($0, withTone: EmojiCatalog.preferredTone)
    }
  }

  private var accessibilityHint: Text {
    if self.onHoldRecent != nil {
      return Text("Use Actions to remove this emoji from Recents.", tableName: "EmojiRecents")
    }
    return self.variants.isEmpty ? Text("") : Text("Additional actions choose a skin tone")
  }

  private var pickerGeometry: EmojiTonePickerGeometry {
    let physicalColumn = self.layoutDirection == .leftToRight ? self.column : 7 - self.column
    let cellX = 5.kbScaled + CGFloat(physicalColumn) * self.cellWidth
    let cellY = CGFloat(self.row) * (
      KeyboardChromeMetrics.keyHeight + KeyboardLayoutGeometry.alphabetRowSpacing.kbScaled
    )
    let toolbarHeight = KeyboardChromeMetrics.keyHeight
      + KeyboardLayoutGeometry.alphabetToolbarTopInset.kbScaled
      + KeyboardLayoutGeometry.alphabetToolbarBottomInset.kbScaled
    return EmojiTonePickerGeometry(
      cellWidth: Double(self.cellWidth), itemWidth: Double(36.kbScaled),
      itemHeight: Double((self.variants.count > 6 ? 36 : 43).kbScaled),
      padding: Double(6.kbScaled), itemCount: self.variants.count,
      alignRight: physicalColumn >= 4,
      bounds: .init(
        minX: Double(-cellX), maxX: Double(self.pagerSize.width - cellX),
        minY: Double(-toolbarHeight - cellY), maxY: Double(self.pagerSize.height - cellY)
      )
    )
  }

  var body: some View {
    Text(verbatim: self.displayedEmoji)
      .font(.system(size: 34.kbScaled))
      .frame(maxWidth: .infinity)
      .frame(height: KeyboardChromeMetrics.keyHeight)
      .background {
        if self.pressed {
          RoundedRectangle(cornerRadius: 8.kbScaled)
            .fill(Color(uiColor: KeyboardPalette.pressedFill).opacity(0.4))
        }
      }
      .contentShape(Rectangle())
      .overlay {
        ImmediateKeyTouchSurface(
          onBegan: { point in self.begin(at: point) },
          onMoved: { point, _ in self.trackTouch(at: point) },
          onEnded: { point in self.end(at: point) },
          onCancelled: { self.cancel() }
        )
        .accessibilityHidden(true)
      }
      .overlay(alignment: .top) {
        if self.choosing {
          self.skinPopup
            .offset(x: CGFloat(self.pickerGeometry.centerOffsetX),
                    y: CGFloat(self.pickerGeometry.originY))
            .allowsHitTesting(false)
        }
      }
      .zIndex(self.choosing ? 100 : 0)
      .accessibilityElement()
      .accessibilityAddTraits(.isButton)
      .accessibilityLabel(self.onHoldRecent != nil ? self.displayedEmoji : self.entry.name)
      .accessibilityHint(self.accessibilityHint)
      .accessibilityAction { self.onChoose(self.displayedEmoji, nil) }
      .accessibilityActions {
        if let showRemoval = self.onHoldRecent {
          Button(role: .destructive) {
            self.cancel()
            showRemoval()
          } label: {
            Text("Remove from Recents", tableName: "EmojiRecents")
          }
        }
        ForEach(self.variants) { variant in
          Button(variant.name) {
            self.cancel()
            self.onChoose(variant.emoji, EmojiCatalog.selectedTone(for: variant.emoji))
          }
        }
      }
      .onDisappear { self.cancel() }
  }

  private var skinPopup: some View {
    let geometry = self.pickerGeometry
    let variants = self.variants
    return VStack(alignment: .leading, spacing: 0) {
      ForEach(0..<geometry.rows, id: \.self) { row in
        HStack(spacing: 0) {
          ForEach(row * geometry.columns..<min((row + 1) * geometry.columns, variants.count),
                  id: \.self) { index in
            Text(verbatim: variants[index].emoji)
              .font(.system(size: 25.kbScaled))
              .frame(width: CGFloat(geometry.resolvedItemWidth),
                     height: CGFloat(geometry.resolvedItemHeight))
              .background {
                if index == self.selection {
                  RoundedRectangle(cornerRadius: 7.kbScaled)
                    .fill(Color(uiColor: KeyboardPalette.pressedFill))
                }
              }
          }
        }
        .frame(width: CGFloat(geometry.popupWidth - 2 * geometry.padding), alignment: .leading)
      }
    }
    .fixedSize(horizontal: true, vertical: true)
    .padding(CGFloat(geometry.padding))
    .environment(\.layoutDirection, .leftToRight)
    .background(
      Color(uiColor: KeyboardPalette.keyFill),
      in: RoundedRectangle(cornerRadius: 18.kbScaled)
    )
    .shadow(color: .black.opacity(0.25), radius: 4.kbScaled, y: 2.kbScaled)
  }

  private func begin(at point: CGPoint) {
    self.cancel()
    self.pressed = true
    self.touchOrigin = point
    self.latestTouch = point
    let showRemoval = self.onHoldRecent
    guard showRemoval != nil || self.variants.count > 1 else { return }
    let delay = SharedSettings().keyboardHoldMilliseconds
    self.holdTask = Task { @MainActor in
      do { try await Task.sleep(for: .milliseconds(delay)) } catch { return }
      guard !Task.isCancelled, self.pressed else { return }
      FeatureDiagnostics.record(.keyboardHold, .completed)
      if let showRemoval {
        self.cancel()
        showRemoval()
        KeyboardHaptics.key()
        return
      }
      self.setChoosing(true)
      self.updateSelection()
      KeyboardHaptics.key()
    }
  }

  private func acceptsTravel(to point: CGPoint) -> Bool {
    guard let origin = self.touchOrigin else { return false }
    return EmojiTouchTravel.accepts(
      deltaX: Double(point.x - origin.x), deltaY: Double(point.y - origin.y),
      tapSlop: Double(12.kbScaled), isChoosingTone: self.choosing
    )
  }

  private func trackTouch(at point: CGPoint) {
    guard self.pressed else { return }
    guard self.acceptsTravel(to: point) else {
      // The pager can deliver an end instead of a cancellation. Once this
      // touch travelled like a swipe, neither a hold nor its release can insert.
      self.cancel()
      return
    }
    self.move(to: point)
  }

  private func move(to point: CGPoint) {
    self.latestTouch = point
    if self.choosing { self.updateSelection() }
  }

  private func updateSelection() {
    if let index = self.pickerGeometry.selection(
      atX: Double(self.latestTouch.x), y: Double(self.latestTouch.y)
    ) {
      self.selection = index
    }
  }

  private func setChoosing(_ value: Bool) {
    guard self.choosing != value else { return }
    self.choosing = value
    self.onChoosingChanged(value)
  }

  private func end(at point: CGPoint) {
    guard self.pressed else { return }
    guard self.acceptsTravel(to: point) else { self.cancel(); return }
    self.move(to: point)
    let item = self.choosing && !self.variants.isEmpty
      ? self.variants[self.selection].emoji
      : self.displayedEmoji
    let tone = self.choosing ? EmojiCatalog.selectedTone(for: item) : nil
    self.cancel()
    self.onChoose(item, tone)
  }

  private func cancel() {
    self.holdTask?.cancel()
    self.holdTask = nil
    self.touchOrigin = nil
    self.pressed = false
    self.setChoosing(false)
  }
}
