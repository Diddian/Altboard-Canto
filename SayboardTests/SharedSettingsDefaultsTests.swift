import Foundation
import os
import Testing

@Suite("SharedSettings registered defaults")
struct SharedSettingsDefaultsTests {

  @Test
  func `building SharedSettings posts no defaults change`() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let posts = OSAllocatedUnfairLock(initialState: 0)
    let observer = NotificationCenter.default.addObserver(
      forName: UserDefaults.didChangeNotification,
      object: defaults,
      queue: nil,
    ) { _ in
      posts.withLock { $0 += 1 }
    }
    defer { NotificationCenter.default.removeObserver(observer) }

    _ = SharedSettings(defaults: defaults)
    _ = SharedSettings(defaults: defaults)

    #expect(posts.withLock { $0 } == 0)
  }

  @Test
  func `a fresh suite reads the registered defaults`() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    _ = SharedSettings()

    let settings = SharedSettings(defaults: defaults)

    #expect(settings.microphoneKeyboardLayout == .defaultLayout)
    #expect(settings.keyboardHapticsEnabled)
    #expect(!settings.keyboardAutoCorrectionEnabled)
    #expect(!settings.keyboardSpellCheckingEnabled)
    #expect(settings.periodShortcutEnabled)
    #expect(settings.keyboardAutoCapitalizationEnabled)
    #expect(settings.keyboardKind == .standard)
    #expect(settings.needsInputModeSwitchKey)
  }

  @Test
  func keyboardHoldDelayPersistsAndClamps() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.keyboardHoldMilliseconds == 350)
    settings.keyboardHoldMilliseconds = 525
    let restored = SharedSettings(defaults: defaults)
    #expect(restored.keyboardHoldMilliseconds == 525)
    settings.keyboardHoldMilliseconds = Int.max
    #expect(restored.keyboardHoldMilliseconds == 800)
  }

  @Test
  func microphoneLayoutDefaultsAndPersistsIndependentlyOfLegacyHeight() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.microphoneKeyboardLayout == .defaultLayout)
    defaults.set(0.70, forKey: "keyboardHeightScale")
    #expect(settings.microphoneKeyboardLayout == .defaultLayout)
    settings.microphoneKeyboardLayout = .compact
    #expect(SharedSettings(defaults: defaults).microphoneKeyboardLayout == .compact)
    defaults.set(1.10, forKey: "keyboardHeightScale")
    #expect(settings.microphoneKeyboardLayout == .compact)
    settings.microphoneKeyboardLayout = .defaultLayout
    #expect(settings.microphoneKeyboardLayout == .defaultLayout)
  }

  @Test
  func keyboardModesRetainLegacyIdentifiers() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    defaults.set("standard", forKey: SharedKey.keyboardKind)
    #expect(settings.keyboardKind == .standard)
    defaults.set("extended", forKey: SharedKey.keyboardKind)
    #expect(settings.keyboardKind == .extended)
    settings.keyboardKind = .alphabetic
    #expect(SharedSettings(defaults: defaults).keyboardKind == .alphabetic)
  }

  @Test
  func letterLayoutDefaultsToQWERTZAndCanUseQWERTY() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.keyboardLetterArrangement == .qwertz)
    #expect(LetterKeyArrangement.qwertz.rows[0][5] == "Z")
    #expect(LetterKeyArrangement.qwertz.rows[2][0] == "Y")
    #expect(LetterKeyArrangement.qwerty.rows[0][5] == "Y")
    #expect(LetterKeyArrangement.qwerty.rows[2][0] == "Z")
    settings.keyboardLetterArrangement = .qwerty
    #expect(SharedSettings(defaults: defaults).keyboardLetterArrangement == .qwerty)
    #expect(LetterKeyArrangement.qwerty.rows.flatMap { $0 }.count == 26)
    #expect(LetterKeyArrangement.qwertz.rows.flatMap { $0 }.count == 26)
    settings.keyboardLetterArrangement = .german
    #expect(SharedSettings(defaults: defaults).keyboardLetterArrangement == .german)
    #expect(LetterKeyArrangement.german.rows[0].contains("Ü"))
    #expect(LetterKeyArrangement.german.rows[1].contains("Ä"))
  }

  @Test
  func unsetAppGroupHapticsAndCapitalsDefaultToEnabled() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    #expect(defaults.object(forKey: SharedKey.keyboardHapticsEnabled) == nil)
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.keyboardHapticsEnabled)
    #expect(settings.keyboardAutoCapitalizationEnabled)
    settings.keyboardHapticsEnabled = false
    settings.keyboardAutoCapitalizationEnabled = false
    #expect(!SharedSettings(defaults: defaults).keyboardHapticsEnabled)
    #expect(!SharedSettings(defaults: defaults).keyboardAutoCapitalizationEnabled)
  }

  @Test
  func romanizationSchemePersistsAndDoesNotSwitchKeyboards() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.keyboardRomanizationScheme == .jyutping)
    settings.keyboardRomanizationScheme = .yale
    #expect(SharedSettings(defaults: defaults).keyboardRomanizationScheme == .yale)
    settings.keyboardRomanizationScheme = .yuetyam
    #expect(SharedSettings(defaults: defaults).keyboardRomanizationScheme == .yuetyam)
    #expect(settings.keyboardRomanizationScheme.visibleInputPreference == .jyutping)
    settings.keyboardRomanizationScheme = .newYale
    #expect(SharedSettings(defaults: defaults).keyboardRomanizationScheme == .newYale)
    #expect(SharedSettings(defaults: defaults).keyboardRomanizationScheme.prefersNewYaleAliases)
    defaults.set("unknown-future-mode", forKey: SharedKey.keyboardRomanizationScheme)
    #expect(SharedSettings(defaults: defaults).keyboardRomanizationScheme == .jyutping)
    #expect(defaults.string(forKey: SharedKey.keyboardRomanizationScheme) == "unknown-future-mode")
    #expect(settings.keyboardKind == .standard)
  }

  @Test
  func settingsKeyVisibilityCanBeDisabledAndRestored() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.keyboardShowSettingsKey)
    settings.keyboardShowSettingsKey = false
    #expect(!SharedSettings(defaults: defaults).keyboardShowSettingsKey)
    settings.keyboardShowSettingsKey = true
    #expect(SharedSettings(defaults: defaults).keyboardShowSettingsKey)
  }

  @Test
  func optionalKeyboardButtonsDefaultOnAndPersistIndependently() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.keyboardShowOutputLanguageButton)
    #expect(settings.keyboardShowAIButton)
    #expect(defaults.object(forKey: SharedKey.keyboardShowOutputLanguageButton) == nil)
    #expect(defaults.object(forKey: SharedKey.keyboardShowAIButton) == nil)
    settings.keyboardShowOutputLanguageButton = false
    #expect(!SharedSettings(defaults: defaults).keyboardShowOutputLanguageButton)
    #expect(SharedSettings(defaults: defaults).keyboardShowAIButton)
    settings.keyboardShowAIButton = false
    #expect(!SharedSettings(defaults: defaults).keyboardShowAIButton)
    settings.keyboardShowOutputLanguageButton = true
    #expect(SharedSettings(defaults: defaults).keyboardShowOutputLanguageButton)
    #expect(!SharedSettings(defaults: defaults).keyboardShowAIButton)
  }

  @Test
  func punctuationIsOptOutAndAIKeyControlsRewriting() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.voicePunctuationEnabled)
    settings.voicePunctuationEnabled = false
    #expect(!SharedSettings(defaults: defaults).voicePunctuationEnabled)

    #expect(settings.keyboardShowAIButton)
    #expect(settings.llmEnabled)
    settings.llmEnabled = false
    #expect(!SharedSettings(defaults: defaults).keyboardShowAIButton)
    settings.keyboardShowAIButton = true
    #expect(SharedSettings(defaults: defaults).llmEnabled)

    settings.voiceOutputTarget = .german
    settings.preferredSpokenLanguages = ["yue", "en"]
    #expect(SharedSettings(defaults: defaults).voiceOutputTarget == .german)
  }

  @Test
  func swipeTypingRemainsOptInAndKeepsStoredUserChoice() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    #expect(defaults.object(forKey: SharedKey.keyboardSwipeTypingEnabled) == nil)
    defaults.set(true, forKey: SharedKey.keyboardSwipeTypingEnabled)
    #expect(defaults.bool(forKey: SharedKey.keyboardSwipeTypingEnabled))
    defaults.set(false, forKey: SharedKey.keyboardSwipeTypingEnabled)
    #expect(!defaults.bool(forKey: SharedKey.keyboardSwipeTypingEnabled))
  }

  @Test
  func legacySpokenLanguagesRemainTheTypingDefaultWithoutWriting() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    defaults.set(["yue", "de"], forKey: SharedKey.preferredSpokenLanguages)
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.preferredTypingLanguages == ["yue", "de"])
    #expect(defaults.object(forKey: SharedKey.preferredTypingLanguages) == nil)
  }

  @Test
  func firstSpeechChangePreservesLegacyTypingLanguages() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    defaults.set(["yue", "de"], forKey: SharedKey.preferredSpokenLanguages)
    let settings = SharedSettings(defaults: defaults)
    settings.preferredSpokenLanguages = ["en"]
    #expect(settings.preferredSpokenLanguages == ["en"])
    #expect(SharedSettings(defaults: defaults).preferredTypingLanguages == ["yue", "de"])
  }

  @Test
  func explicitTypingLanguagesSurviveSpeechChangesAndReopen() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    settings.preferredTypingLanguages = ["de", "en", "de"]
    settings.preferredSpokenLanguages = ["yue"]
    settings.synchronize()
    let reopened = SharedSettings(defaults: defaults)
    #expect(reopened.preferredTypingLanguages == ["de", "en"])
    #expect(reopened.preferredSpokenLanguages == ["yue"])
  }

  @Test
  func lateKeyboardHideCannotReplaceNewVisibility() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    let previousOwner = UUID()
    let nextOwner = UUID()
    settings.voiceKeyboardActivity = .init(owner: previousOwner, updatedAt: 100, visible: true)
    settings.voiceKeyboardActivity = .init(owner: nextOwner, updatedAt: 101, visible: true)
    settings.voiceKeyboardActivity = .init(owner: previousOwner, updatedAt: 102, visible: false)
    #expect(settings.voiceKeyboardActivity?.owner == nextOwner)
    #expect(settings.voiceKeyboardActivity?.isActive(at: 103) == true)
    settings.voiceKeyboardActivity = .init(owner: nextOwner, updatedAt: 104, visible: false)
    #expect(settings.voiceKeyboardActivity?.isActive(at: 104) == false)
  }

  @Test
  func spellingPreferencesDefaultOffAndPersist() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    #expect(!settings.keyboardAutoCorrectionEnabled)
    #expect(!settings.keyboardSpellCheckingEnabled)
    settings.keyboardAutoCorrectionEnabled = true
    #expect(SharedSettings(defaults: defaults).keyboardAutoCorrectionEnabled)
    #expect(!SharedSettings(defaults: defaults).keyboardSpellCheckingEnabled)
    settings.keyboardSpellCheckingEnabled = true
    settings.keyboardAutoCorrectionEnabled = false
    #expect(SharedSettings(defaults: defaults).keyboardSpellCheckingEnabled)
    #expect(!SharedSettings(defaults: defaults).keyboardAutoCorrectionEnabled)
  }

  @Test
  func periodShortcutAndLegacyRomanizationDoNotResetOtherOptions() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    settings.keyboardShowSettingsKey = false
    settings.periodShortcutEnabled = false
    settings.keyboardAutoCapitalizationEnabled = false
    settings.keyboardRomanizationScheme = .yale
    let reopened = SharedSettings(defaults: defaults)
    #expect(reopened.keyboardRomanizationScheme == .yale)
    #expect(!reopened.keyboardShowSettingsKey)
    #expect(!reopened.periodShortcutEnabled)
    #expect(!reopened.keyboardAutoCapitalizationEnabled)
    #expect(reopened.keyboardKind == .standard)
  }

  @Test
  func hapticDriverDefaultsToCoreAndPersists() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.keyboardHapticDriver == .coreHaptics)
    settings.keyboardHapticDriver = .sensoryFeedback
    #expect(SharedSettings(defaults: defaults).keyboardHapticDriver == .sensoryFeedback)
    settings.keyboardHapticDriver = .uiKit
    #expect(SharedSettings(defaults: defaults).keyboardHapticDriver == .uiKit)
  }

  @Test
  func hapticStrengthIsClampedAndPersists() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.keyboardHapticStrength == SharedSettings.defaultKeyboardHapticStrength)
    #expect(settings.keyboardHapticStrength == 0.55)
    settings.keyboardHapticStrength = 0.01
    #expect(settings.keyboardHapticStrength == 0.15)
    settings.keyboardHapticStrength = 1.5
    #expect(settings.keyboardHapticStrength == 1.0)
    settings.keyboardHapticStrength = 0.45
    #expect(SharedSettings(defaults: defaults).keyboardHapticStrength == 0.45)
    settings.keyboardHapticStrength = SharedSettings.defaultKeyboardHapticStrength
    #expect(SharedSettings(defaults: defaults).keyboardHapticStrength == 0.55)
  }

  @Test
  func resettingHapticsPreservesOtherKeyboardSettings() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)

    settings.keyboardHapticsEnabled = false
    settings.keyboardHapticStrength = 0.95
    settings.keyboardHapticDriver = .uiKit
    settings.keyboardKind = .alphabetic
    settings.keyboardShowGlobeKey = true
    settings.keyboardShowSettingsKey = false
    settings.keyboardShowOutputLanguageButton = false
    settings.keyboardShowAIButton = false

    settings.resetKeyboardHaptics()
    let reopened = SharedSettings(defaults: defaults)
    #expect(reopened.keyboardHapticsEnabled)
    #expect(reopened.keyboardHapticStrength == SharedSettings.defaultKeyboardHapticStrength)
    #expect(reopened.keyboardHapticDriver == .coreHaptics)
    #expect(reopened.keyboardKind == .alphabetic)
    #expect(reopened.keyboardShowGlobeKey)
    #expect(!reopened.keyboardShowSettingsKey)
    #expect(!reopened.keyboardShowOutputLanguageButton)
    #expect(!reopened.keyboardShowAIButton)

    reopened.resetKeyboardHaptics()
    #expect(SharedSettings(defaults: defaults).keyboardHapticStrength == SharedSettings.defaultKeyboardHapticStrength)
    #expect(!SharedSettings(defaults: defaults).keyboardShowOutputLanguageButton)
  }

  @Test
  func explicitHapticDisableWinsOverDefaultAfterRestart() throws {
    let suiteName = Self.uniqueSuiteName()
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { Self.cleanup(suiteName: suiteName) }
    let settings = SharedSettings(defaults: defaults)
    #expect(settings.keyboardHapticsEnabled)
    settings.keyboardHapticsEnabled = false
    #expect(!SharedSettings(defaults: defaults).keyboardHapticsEnabled)
    #expect(defaults.object(forKey: SharedKey.keyboardHapticsEnabled) as? Bool == false)
  }

  private static func uniqueSuiteName() -> String {
    "app.sayboard.tests.\(UUID().uuidString)"
  }

  private static func cleanup(suiteName: String) {
    UserDefaults().removePersistentDomain(forName: suiteName)
  }
}
