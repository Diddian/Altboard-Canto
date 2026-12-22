import SwiftUI

struct KeyboardSettingsView: View {
  @Binding var selectedKind: KeyboardKind
  var inline = false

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
      DisclosureGroup {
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
      NavigationLink {
        LearningDataSettingsView()
      } label: {
        Label {
          Text("Word Suggestions", tableName: "KeyboardSetup")
        } icon: {
          Image(systemName: "text.magnifyingglass")
        }
      }
      DisclosureGroup {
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
        .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
        SettingsKeyboardPracticeField()
          .listRowInsets(EdgeInsets())
      } label: {
        Label("Keyboard Preview", systemImage: "eye")
      }
    } header: {
      Text("Keyboard")
    }

  }
}

private struct SettingsKeyboardPracticeField: View {
  @State private var keyboardTestingText = ""
  @FocusState private var isKeyboardTestFocused: Bool
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.colorSchemeContrast) private var contrast
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      if !self.dynamicTypeSize.isAccessibilitySize {
        Label("Keyboard", systemImage: "keyboard")
          .font(.subheadline.weight(.semibold))
          .foregroundStyle(.secondary)
          .accessibilityHidden(true)
      }

      HStack(spacing: 8) {
        TextField("Try your keyboard here", text: self.$keyboardTestingText, axis: .vertical)
          .font(.body)
          .lineLimit(1...(self.dynamicTypeSize.isAccessibilitySize ? 2 : 4))
          .frame(minHeight: 44, alignment: .leading)
          .focused(self.$isKeyboardTestFocused)
          .textInputAutocapitalization(.sentences)
          .accessibilityLabel("Keyboard test input")

        Button {
          self.isKeyboardTestFocused = false
          self.keyboardTestingText = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(.title3)
            .foregroundStyle(.secondary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close test keyboard and clear test text")
      }
      .padding(.leading, 14)
      .padding(.trailing, 4)
      .padding(.vertical, 4)
      .background {
        self.keyboardTestFieldSurface
          .allowsHitTesting(false)
          .accessibilityHidden(true)
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
    .frame(maxWidth: 680)
    .frame(maxWidth: .infinity)
    .background {
      Color(uiColor: .systemGroupedBackground)
        .ignoresSafeArea(edges: .bottom)
    }
    .onAppear {
      HistoryKeyboardTestSession.setFocused(self.isKeyboardTestFocused && self.scenePhase == .active)
    }
    .onDisappear {
      self.isKeyboardTestFocused = false
      HistoryKeyboardTestSession.setFocused(false)
    }
    .onChange(of: self.isKeyboardTestFocused) { _, focused in
      HistoryKeyboardTestSession.setFocused(focused && self.scenePhase == .active)
    }
    .onChange(of: self.scenePhase) { _, phase in
      HistoryKeyboardTestSession.setFocused(self.isKeyboardTestFocused && phase == .active)
    }
  }

  private var keyboardTestFieldSurface: some View {
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    return shape
      .fill(Color(uiColor: .secondarySystemGroupedBackground))
      .overlay {
        shape.strokeBorder(
          self.isKeyboardTestFocused ? Color.accentColor : Color(uiColor: .separator),
          lineWidth: self.isKeyboardTestFocused || self.contrast == .increased ? 2 : 1,
        )
      }
  }

}

private struct KeyboardTestPreview: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @ObservedObject private var sensoryPulse = KeyboardSensoryPulse.shared
  @State private var previewUppercase = false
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
  private var outputKeyEnabled: Bool {
    self.showOutputLanguageButton
  }

  private var compact: Bool {
    self.kind == .standard && self.microphoneLayout == .compact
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
        self.alphabetBottomRow.padding(.top, KeyboardLayoutGeometry.alphabetRowSpacing)
      } else if self.kind == .extended {
        HStack(spacing: 6) {
          if self.showExtraGlobeKey { self.key("globe", width: 45) }
          if self.showSettingsKey { self.key("gearshape", width: 45) }
          if self.outputKeyEnabled { self.key("character.bubble", width: 45) }
          if self.showAIButton {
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
          let side: CGFloat = 45
          let leftCount = (self.showExtraGlobeKey ? 1 : 0)
            + (self.showSettingsKey ? 1 : 0)
            + (self.outputKeyEnabled ? 1 : 0)
          let rightCount = (self.showAIButton ? 1 : 0) + 1
          let leftWidth = CGFloat(leftCount) * side + CGFloat(max(0, leftCount - 1)) * 6
          let rightWidth = CGFloat(rightCount) * side + CGFloat(max(0, rightCount - 1)) * 6
          let micWidth = max(45, min(160, geometry.size.width
            - 2 * max(leftWidth, rightWidth) - 14))
          ZStack {
            HStack(spacing: 6) {
              if self.showExtraGlobeKey { self.key("globe", width: side) }
              if self.showSettingsKey { self.key("gearshape", width: side) }
              if self.outputKeyEnabled { self.key("character.bubble", width: side) }
              Spacer(minLength: 0)
              if self.showAIButton {
                self.key("sparkles", width: side)
                  .opacity(self.hasUsableLLMModel ? 1 : 0.42)
              }
              self.key("delete.left", width: side)
            }
            if self.compact {
              self.key("mic.fill", width: micWidth)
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
    .animation(self.reduceMotion ? nil : .easeInOut(duration: 0.15), value: self.microphoneLayout)
    .sensoryFeedback(.selection, trigger: self.sensoryPulse.count)
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Keyboard preview; tap keys to test haptic feedback")
  }

  private var alphabetToolbar: some View {
    HStack(spacing: 6) {
      if self.showExtraGlobeKey || self.systemSwitchRequired { self.key("globe", width: 48) }
      if self.showSettingsKey { self.key("gearshape", width: 48) }
      if self.outputKeyEnabled { self.translatePreview }
      if self.showAIButton {
        self.key("sparkles", width: 48)
          .opacity(self.hasUsableLLMModel ? 1 : 0.42)
      }
      Spacer(minLength: 2)
      self.key("mic.fill", width: KeyboardLayoutGeometry.alphabetMicWidth, capsule: true)
    }
    .padding(.horizontal, 6.67)
    .frame(height: 45)
  }

  private var translatePreview: some View {
    Button { KeyboardHaptics.key() } label: {
      VStack(spacing: 0) {
        Image(systemName: "translate").font(.system(size: 17))
        Text("AUTO").font(.system(size: 8, weight: .bold, design: .rounded))
      }
      .foregroundStyle(.primary)
      .frame(width: 48, height: 45)
      .background(Color(uiColor: KeyboardPalette.keyFill),
                  in: RoundedRectangle(cornerRadius: 8, style: .continuous))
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



