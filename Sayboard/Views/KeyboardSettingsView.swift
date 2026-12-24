import SwiftUI

struct KeyboardSettingsView: View {
  @Binding var selectedKind: KeyboardKind
  var inline = false
  @State private var showsKeyboardCustomization = false

  @AppStorage(SharedKey.microphoneKeyboardLayout, store: UserDefaults(suiteName: AppGroup.identifier))
  private var microphoneLayoutRaw = MicrophoneKeyboardLayout.defaultLayout.rawValue
  @AppStorage(SharedKey.keyboardLetterArrangement, store: UserDefaults(suiteName: AppGroup.identifier))
  private var letterArrangementRaw = LetterKeyArrangement.qwertz.rawValue
  @AppStorage(SharedKey.keyboardHoldMilliseconds, store: AppGroup.sharedDefaults ?? .standard)
  private var holdMilliseconds = KeyboardInteractionPolicy.defaultHoldMilliseconds
  @AppStorage(SharedKey.keyboardShowGlobeKey, store: AppGroup.sharedDefaults ?? .standard)
  private var showExtraGlobeKey = false
  @AppStorage(SharedKey.keyboardShowSettingsKey, store: AppGroup.sharedDefaults ?? .standard)
  private var showSettingsKey = true
  @AppStorage(SharedKey.keyboardShowOutputLanguageButton, store: AppGroup.sharedDefaults ?? .standard)
  private var showOutputLanguageButton = true
  @AppStorage(SharedKey.keyboardShowAIButton, store: AppGroup.sharedDefaults ?? .standard)
  private var showAIButton = true

  private var chromePreferences: [Bool] {
    [self.showExtraGlobeKey, self.showSettingsKey, self.showOutputLanguageButton, self.showAIButton]
  }

  var body: some View {
    Group {
      if self.inline {
        self.sections
      } else {
        Form { self.sections }
          .navigationTitle("Keyboard")
          .navigationBarTitleDisplayMode(.inline)
      }
    }
    .onChange(of: self.chromePreferences) { _, _ in
      // Only signal a change. The extension rereads the committed preferences;
      // the notification contains no typed text and carries no preference data.
      guard AppGroup.sharedDefaults != nil else { return }
      SharedSettings().synchronize()
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.keyboardChromePreferencesChanged)
    }
  }

  @ViewBuilder
  var sections: some View {
    Section {
      Picker(selection: self.$selectedKind) {
        ForEach(KeyboardKind.allCases, id: \.self) { kind in
          Text(LocalizedStringKey(kind.displayNameKey)).tag(kind)
        }
      } label: {
        Label("Keyboard Type", systemImage: "keyboard")
      }
      .pickerStyle(.menu)

      if self.selectedKind == .standard {
        Picker(selection: self.$microphoneLayoutRaw) {
          ForEach(MicrophoneKeyboardLayout.allCases, id: \.self) { layout in
            Text(layout.displayName).tag(layout.rawValue)
          }
        } label: {
          Label("Microphone Layout", systemImage: "mic")
        }
        .pickerStyle(.menu)
      }

      if self.selectedKind == .alphabetic {
        NavigationLink {
          KeyboardInputSetupView()
        } label: {
          Label {
            Text("Typing languages and methods", tableName: "KeyboardSetup")
          } icon: {
            Image(systemName: "character.bubble")
          }
        }
      }
      DisclosureGroup(isExpanded: self.$showsKeyboardCustomization) {
        KeyboardCustomizationView(
          showsTypingOptions: self.selectedKind == .alphabetic,
          showGlobe: self.$showExtraGlobeKey,
          showSettingsKey: self.$showSettingsKey,
          showOutputButton: self.$showOutputLanguageButton,
          showAIButton: self.$showAIButton
        )
        Stepper(value: self.$holdMilliseconds, in: KeyboardInteractionPolicy.holdRange,
                step: KeyboardInteractionPolicy.holdStep) {
          LabeledContent("Long-press delay", value: "\(self.holdMilliseconds) ms")
        }
        if self.holdMilliseconds != KeyboardInteractionPolicy.defaultHoldMilliseconds {
          Button("Reset long-press delay") {
            self.holdMilliseconds = KeyboardInteractionPolicy.defaultHoldMilliseconds
          }
        }
      } label: {
        Label("Keyboard Customization", systemImage: "slider.horizontal.3")
      }
      // The preview follows the disclosure state without inheriting its child indent.
      if self.showsKeyboardCustomization {
        KeyboardTestPreview(
          kind: self.selectedKind,
          microphoneLayout: MicrophoneKeyboardLayout(rawValue: self.microphoneLayoutRaw)
            ?? .defaultLayout,
          letterArrangement: LetterKeyArrangement(rawValue: self.letterArrangementRaw)
            ?? .qwertz,
          showExtraGlobeKey: self.showExtraGlobeKey,
          showSettingsKey: self.showSettingsKey,
          showOutputLanguageButton: self.showOutputLanguageButton,
          showAIButton: self.showAIButton
        )
        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
      }
      NavigationLink {
        LearningDataSettingsView()
      } label: {
        Label {
          Text("Word Suggestions", tableName: "KeyboardSetup")
        } icon: {
          Image(systemName: "text.magnifyingglass")
        }
      }
    } header: {
      Text("Keyboard")
    }

  }
}

private struct KeyboardTestPreview: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ObservedObject private var sensoryPulse = KeyboardSensoryPulse.shared
  @State private var previewUppercase = false
  @State private var cantonesePreview = KeyboardCantonesePreviewState.read()
  let kind: KeyboardKind
  let microphoneLayout: MicrophoneKeyboardLayout
  let letterArrangement: LetterKeyArrangement
  let showExtraGlobeKey: Bool
  let showSettingsKey: Bool
  let showOutputLanguageButton: Bool
  let showAIButton: Bool

  @AppStorage(SharedKey.needsInputModeSwitchKey, store: AppGroup.sharedDefaults ?? .standard)
  private var systemSwitchRequired = false
  @AppStorage(SharedKey.hasUsableLLMModel, store: UserDefaults(suiteName: AppGroup.identifier))
  private var hasUsableLLMModel = false
  private var showsAI: Bool {
    KeyboardPreviewPolicy.showsAI(
      kind: self.kind, enabled: self.showAIButton, hasUsableModel: self.hasUsableLLMModel
    )
  }

  private var compact: Bool {
    KeyboardLayoutGeometry.usesCompactMicrophone(kind: self.kind, layout: self.microphoneLayout)
  }

  private var previewHeight: CGFloat {
    KeyboardLayoutGeometry.height(kind: self.kind, microphoneLayout: self.microphoneLayout)
  }

  var body: some View {
    VStack(spacing: 0) {
      if self.kind == .alphabetic {
        self.alphabetToolbar
          .padding(.top, KeyboardLayoutGeometry.alphabetToolbarTopInset)
          .padding(.bottom, KeyboardLayoutGeometry.alphabetToolbarBottomInset)
        if self.cantonesePreview.mode == .stroke {
          KeyboardStrokePreviewGrid(interactive: true)
        } else {
          VStack(spacing: KeyboardLayoutGeometry.alphabetRowSpacing) {
            self.letterRow(self.letterArrangement.rows[0], inset: KeyboardLayoutGeometry.alphabetEdgeInset)
            self.letterRow(self.letterArrangement.rows[1], inset: KeyboardLayoutGeometry.alphabetSecondInset)
            HStack(spacing: KeyboardLayoutGeometry.alphabetSpecialGap) {
              self.shiftPreview
              HStack(spacing: 6) {
                ForEach(self.letterArrangement.rows[2], id: \.self) { self.letter($0) }
              }
              self.key("delete.left", width: 50)
            }
            .padding(.horizontal, 6.67)
          }
          .padding(.top, 0)
        }
        self.alphabetBottomRow.padding(.top, KeyboardLayoutGeometry.alphabetRowSpacing)
      } else if self.kind == .extended {
        HStack(spacing: 6) {
          if self.showExtraGlobeKey { self.key("globe", width: 45) }
          if self.showSettingsKey { self.key("gearshape", width: 45) }
          if self.showOutputLanguageButton { self.translatePreview(width: 45) }
          if self.showsAI {
            self.key("sparkles", width: 45)
              .opacity(self.hasUsableLLMModel ? 1 : 0.42)
          }
          Spacer()
          self.key("mic.fill", width: 96, capsule: true)
        }.padding(.horizontal, 6.67).frame(height: 57)
        VStack(spacing: 8.5) {
          self.previewTextRow(["1","2","3","4","5","6","7","8","9","0"])
          self.previewTextRow(["-","/",":",";","(",")","$","&","@","\""])
          HStack(spacing: 6) {
            self.labelKey("#+=", width: 53)
            ForEach([".",",","?","!","'"], id: \.self) { self.labelKey($0) }
            self.key("delete.left", width: 53)
          }.padding(.horizontal, 4)
        }
        self.standardBottomRow.padding(.top, 8.5)
      } else {
        Spacer(minLength: 0)
        if !self.compact {
          self.key("mic.fill", width: 96, height: 96)
            .padding(.bottom, 8)
        }
        GeometryReader { geometry in
          let leftCount = (self.showExtraGlobeKey ? 1 : 0)
            + (self.showSettingsKey ? 1 : 0)
            + (self.showOutputLanguageButton ? 1 : 0)
          let rightCount = (self.showsAI ? 1 : 0) + 1
          let preferredSide = KeyboardLayoutGeometry.auxiliaryKeyWidth(
            kind: self.kind, showsOutputOrAI: self.showOutputLanguageButton || self.showsAI
          )
          let sizes = KeyboardLayoutGeometry.compactMicControlWidths(
            availableWidth: geometry.size.width, leftCount: leftCount, rightCount: rightCount,
            preferredSideWidth: preferredSide
          )
          let side = self.compact ? sizes.side : preferredSide
          ZStack {
            HStack(spacing: 6) {
              if self.showExtraGlobeKey { self.key("globe", width: side) }
              if self.showSettingsKey { self.key("gearshape", width: side) }
              if self.showOutputLanguageButton { self.translatePreview(width: side) }
              Spacer(minLength: 0)
              if self.showsAI {
                self.key("sparkles", width: side)
                  .opacity(self.hasUsableLLMModel ? 1 : 0.42)
              }
              self.key("delete.left", width: side)
            }
            if self.compact {
              Button { KeyboardHaptics.key() } label: {
                KeyboardCompactMicPreview(width: sizes.mic)
              }
              .buttonStyle(.plain)
              .frame(maxWidth: .infinity, alignment: .center)
            }
          }
        }.padding(.horizontal, 4).frame(height: 45)
        self.standardBottomRow.padding(.top, 6)
        Spacer(minLength: 0)
      }
    }
    .frame(height: self.previewHeight, alignment: .top)
    .frame(maxWidth: .infinity)
    .background(Color(uiColor: KeyboardPalette.backdrop),
                in: RoundedRectangle(cornerRadius: KeyboardLayoutGeometry.topCornerRadius,
                                     style: .continuous))
    .onAppear { self.cantonesePreview = KeyboardCantonesePreviewState.read() }
    .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
      let current = KeyboardCantonesePreviewState.read()
      if self.cantonesePreview != current { self.cantonesePreview = current }
    }
    .animation(self.reduceMotion ? nil : .easeInOut(duration: 0.15), value: self.microphoneLayout)
    .sensoryFeedback(.selection, trigger: self.sensoryPulse.count)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Keyboard preview; tap keys to test haptic feedback")
  }

  private var alphabetToolbar: some View {
    GeometryReader { geometry in
      let count = (self.showExtraGlobeKey || self.systemSwitchRequired ? 1 : 0)
        + (self.showSettingsKey ? 1 : 0) + (self.cantonesePreview.available ? 1 : 0)
        + (self.showOutputLanguageButton ? 1 : 0) + (self.showsAI ? 1 : 0)
      let mic = KeyboardLayoutGeometry.alphabetMicWidth
      let side = min(48, max(0, (geometry.size.width - mic - 15.34
        - CGFloat(count + 1) * 6) / CGFloat(max(1, count))))
      HStack(spacing: 6) {
        if self.showExtraGlobeKey || self.systemSwitchRequired { self.key("globe", width: side) }
        if self.showSettingsKey { self.key("gearshape", width: side) }
        if self.cantonesePreview.available {
          KeyboardCantonesePreviewBadge(state: self.cantonesePreview, width: side)
        }
        if self.showOutputLanguageButton { self.translatePreview(width: side) }
        if self.showsAI {
          self.key("sparkles", width: side)
            .opacity(self.hasUsableLLMModel ? 1 : 0.42)
        }
        Spacer(minLength: 2)
        self.key("mic.fill", width: mic, capsule: true)
      }
      .padding(.horizontal, 6.67)
    }
    .frame(height: 45)
  }

  private func translatePreview(width: CGFloat) -> some View {
    Button { KeyboardHaptics.key() } label: {
      KeyboardOutputPreviewGlyph(kind: self.kind, width: width)
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Output language preview")
  }

  private var shiftPreview: some View {
    Button {
      self.previewUppercase.toggle()
      KeyboardHaptics.key(sound: .modifier)
    } label: {
      Image(systemName: self.previewUppercase ? "shift.fill" : "shift")
        .font(.system(size: 18))
        .foregroundStyle(.primary)
        .frame(width: 50, height: 45)
        .background(Color(uiColor: KeyboardPalette.keyFill),
          in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }.buttonStyle(.plain).accessibilityLabel("Preview Shift")
  }

  private func letterRow(_ letters: [String], inset: CGFloat) -> some View {
    HStack(spacing: 6) {
      ForEach(letters, id: \.self) { self.letter($0) }
    }
    .padding(.horizontal, inset)
  }

  private func letter(_ title: String) -> some View {
    Button { KeyboardHaptics.key() } label: {
      Text(verbatim: self.previewUppercase ? title.uppercased() : title.lowercased())
        .font(.system(size: 21, weight: .regular, design: .default))
        .foregroundStyle(.primary)
        .offset(y: -1.2)
        .frame(maxWidth: .infinity)
        .frame(height: 45)
        .background(Color(uiColor: KeyboardPalette.keyFill),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .topTrailing) {
          KeyboardPreviewRadicalHint(key: title, mode: self.cantonesePreview.mode)
        }
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title + " preview")
  }

  private func previewTextRow(_ titles: [String]) -> some View {
    HStack(spacing: 6) {
      ForEach(titles, id: \.self) { self.labelKey($0) }
    }.padding(.horizontal, 4)
  }

  private var alphabetBottomRow: some View {
    HStack(spacing: 6) {
      self.labelKey("?123", width: 48)
      self.emojiPreviewKey
      self.labelKey("", height: 45)
      self.key("return.left", width: 102)
    }.padding(.horizontal, 6.67)
  }

  private var emojiPreviewKey: some View {
    Button { KeyboardHaptics.key() } label: {
      NativeEmojiGlyph()
        .fill(.primary, style: FillStyle(eoFill: true))
        .frame(width: 18.67, height: 18.67)
        .frame(width: 48, height: 45)
        .background(Color(uiColor: KeyboardPalette.keyFill),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Emoji key preview")
  }

  private var standardBottomRow: some View {
    HStack(spacing: 6) {
      if self.systemSwitchRequired && !self.showExtraGlobeKey {
        self.key("globe", width: 45)
      }
      self.key("trash", width: 45)
      self.labelKey("", height: 45)
      self.key("return.left", width: 96)
    }.padding(.horizontal, 4)
  }

  private func key(
    _ image: String, width: CGFloat, height: CGFloat = 45, capsule: Bool = false
  ) -> some View {
    Button {
      let sound: KeyboardClickSound = switch image {
      case "delete.left", "trash": .delete
      case "return.left": .modifier
      default: .typing
      }
      KeyboardHaptics.key(sound: sound)
    } label: {
      Image(systemName: image)
        .font(.system(size: 18))
        .foregroundStyle(.primary)
        .frame(width: width, height: height)
        .background(Color(uiColor: KeyboardPalette.keyFill),
                    in: RoundedRectangle(cornerRadius: capsule || height == 96 ? height / 2 : 8,
                                        style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(image + " preview")
  }

  private func labelKey(_ title: String, width: CGFloat? = nil, height: CGFloat = 45) -> some View {
    Button { KeyboardHaptics.key(sound: title.isEmpty ? .modifier : .typing) } label: {
      Text(verbatim: title)
        .font(.system(size: 16))
        .foregroundStyle(.primary)
        .frame(maxWidth: width == nil ? .infinity : nil)
        .frame(width: width, height: height)
        .background(Color(uiColor: KeyboardPalette.keyFill),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(title.isEmpty ? "Space key preview" : title + " preview")
  }

}



