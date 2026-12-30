import Foundation

enum AppGroup {
  static let baseIdentifier = "group.app.sayboard.shared"

  static var identifier: String { resolvedGroup?.identifier ?? baseIdentifier }
  static var containerURL: URL? { resolvedGroup?.url }
  static var sharedDefaults: UserDefaults? {
    guard let group = resolvedGroup else { return nil }
    return UserDefaults(suiteName: group.identifier)
  }

  static var resolutionDescription: String {
    guard let group = resolvedGroup else { return "No authorized App Group found" }
    return group.identifier == baseIdentifier ? "Original App Group" : "SideStore-renamed App Group"
  }

  private struct Group {
    let identifier: String
    let url: URL
  }

  private static let resolvedGroup: Group? = {
    for id in AppGroup.candidateIdentifiers(for: Bundle.main.bundleIdentifier) {
      if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
        return Group(identifier: id, url: url)
      }
    }
    return nil
  }()

  static func candidateIdentifiers(for bundleIdentifier: String?) -> [String] {
    let parts = (bundleIdentifier ?? "").split(separator: ".")
    let teamSuffixes = parts.filter { part in
      part.utf8.count == 10 && part.utf8.allSatisfy { byte in
        (65...90).contains(byte) || (48...57).contains(byte)
      }
    }
    return teamSuffixes.map { baseIdentifier + "." + String($0) } + [baseIdentifier]
  }
}

enum DeepLink {
  static let scheme = "sayboard"
  static let dictateHost = "dictate"
  static let stopHost = "stop"
  static let settingsHost = "settings"
  #if !APPSTORE
  static let fieldDiagnosticsHost = "field-diagnostics"
  static var fieldDiagnosticsURL: URL? { URL(string: "\(scheme)://\(fieldDiagnosticsHost)") }
  #endif
  static let modelsHost = "models"
  static let setupMicHost = "setup-mic"
  static let unlockHost = "unlock"

  static func dictateURL(token: String) -> URL? {
    guard UUID(uuidString: token) != nil else { return nil }
    return URL(string: "\(scheme)://\(dictateHost)?request=\(token)")
  }

  static var settingsURL: URL? {
    URL(string: "\(scheme)://\(settingsHost)")
  }

  static var modelsURL: URL? {
    URL(string: "\(scheme)://\(modelsHost)")
  }

  static var setupMicURL: URL? {
    URL(string: "\(scheme)://\(setupMicHost)")
  }

  static var unlockURL: URL? {
    URL(string: "\(scheme)://\(unlockHost)")
  }
}

enum SharedKey {
  static let keyboardFieldCapture = "canto.keyboard.fieldCapture.v1"
  static let keyboardFieldDiagnostics = "canto.keyboard.fieldDiagnostics.v1"
  static let transcribedText = "transcribedText"
  static let lastDictationOutcome = "lastDictationOutcome"
  static let lastVoiceOutputProcessed = "lastVoiceOutputProcessed"
  static let isRecording = "isRecording"
  static let dictationCancellationRequested = "dictationCancellationRequested"
  static let recordingStartedAt = "recordingStartedAt"
  static let longRecordingHintSeen = "longRecordingHintSeen"
  static let selectedVariant = "selectedVariant"
  static let keyboardRequestedDictation = "keyboardRequestedDictation"
  static let keyboardRequestedDictationAt = "keyboardRequestedDictationAt"
  static let appLanguage = "appLanguage"
  static let retentionPolicy = "retentionPolicy"
  static let isSessionActive = "isSessionActive"
  static let mainAppHeartbeat = "mainAppHeartbeat"
  static let sessionAutoStopPolicy = "sessionAutoStopPolicy"
  static let voiceKeyboardActivity = "canto.voiceKeyboardActivity.v1"
  static let voiceKeyboardActivityEnded = "canto.voiceKeyboardActivityEnded.v1"
  static let whisperKitModelPath = "whisperKitModelPath"
  static let hostBundleId = "hostBundleId"
  static let canResolveHostApplication = "canResolveHostApplication"
  static let hostPid = "hostPid"
  static let hostPidVersion = "hostPidVersion"
  static let rememberedHostsByProcess = "rememberedHostsByProcess"
  static let downloadInProgressVariants = "downloadInProgressVariants"
  static let downloadStartedAt = "downloadStartedAt"
  static let preferredLanguagesPerVariant = "preferredLanguagesPerVariant"
  static let preferredSpokenLanguages = "preferredSpokenLanguages"
  static let preferredTypingLanguages = "canto.preferredTypingLanguages.v1"
  static let cantoneseCorrectionRules = "cantoneseCorrectionRules"
  static let hasUsableModel = "hasUsableModel"
  static let parakeetV3NeedsRedownload = "parakeetV3NeedsRedownload"
  static let audioLevel = "audioLevel"
  static let isMicrophoneAuthorized = "isMicrophoneAuthorized"
  static let hasCompletedOnboarding = "hasCompletedOnboarding"
  static let onboardingRecord = "onboardingRecord"
  static let onboardingPracticePid = "onboardingPracticePid"
  static let onboardingPracticeAt = "onboardingPracticeAt"
  static let onboardingKeyboardTestPid = "canto.onboardingKeyboardTestPid"
  static let onboardingKeyboardTestAt = "canto.onboardingKeyboardTestAt"
  static let micHintDismissed = "micHintDismissed"
  static let hasFullAccess = "hasFullAccess"
  static let keyboardProbeTimestamp = "canto.keyboardProbeTimestamp"
  static let keyboardProbeFullAccess = "canto.keyboardProbeFullAccess"
  static let keyboardProbeGroupAvailable = "canto.keyboardProbeGroupAvailable"
  static let keyboardBuildSHA = "canto.keyboardBuildSHA"
  static let isModelLoading = "isModelLoading"
  static let hasPreparedModelOnce = "hasPreparedModelOnce"
  static let useCustomSpaceBar = "useCustomSpaceBar"
  static let isTranslationMode = "isTranslationMode"
  static let voiceCleanupEnabled = "voiceCleanupEnabled"
  static let voiceOutputTarget = "voiceOutputTarget"
  static let voicePunctuationEnabled = "voicePunctuationEnabled"
  static let voicePunctuationOverrides = "voicePunctuationOverrides.v1"
  static let voiceOutputRegister = "voiceOutputRegister"
  static let voiceCustomLanguage = "voiceCustomLanguage"
  static let savedOutputLanguage = "voice.savedOutputLanguage"
  static let appWritingStyles = "appWritingStyles"
  static let defaultWritingStyle = "defaultWritingStyle"
  static let selectedLLMVariant = "selectedLLMVariant"
  static let hasUsableLLMModel = "hasUsableLLMModel"
  static let llmDownloadInProgressVariants = "llmDownloadInProgressVariants"
  static let completedLLMUpgradeFrom = "completedLLMUpgradeFrom"
  static let declinedLLMUpgrades = "declinedLLMUpgrades"
  static let isLLMProcessing = "isLLMProcessing"
  static let llmEnabled = "llmEnabled"
  static let defaultLLMAction = "defaultLLMAction"
  static let defaultLLMActionSelection = "defaultLLMActionSelection"
  static let llmCustomPrompts = "llmCustomPrompts"
  static let longPressLLMAction = "longPressLLMAction"
  static let disabledLLMActions = "disabledLLMActions"
  static let snippets = "snippets"
  static let dictationSessionToken = "dictationSessionToken"
  static let needsInputModeSwitchKey = "needsInputModeSwitchKey"
  static let alsoCopyToClipboard = "alsoCopyToClipboard"
  static let keyboardKind = "keyboardKind"
  static let keyboardLetterArrangement = "keyboardLetterArrangement"
  static let keyboardChineseInputMode = "canto.keyboard.chineseInputMode.v1"
  static let keyboardChineseInputModeCycle = "canto.keyboard.chineseInputModeCycle.v1"
  static let keyboardChineseInputModeLocked = "canto.keyboard.chineseInputModeLocked.v1"
  static let microphoneKeyboardLayout = "microphoneKeyboardLayout"
  static let keyboardHapticsEnabled = "keyboardHapticsEnabled"
  static let keyboardShowSettingsKey = "keyboardShowSettingsKey"
  static let keyboardShowGlobeKey = "canto.keyboard.showExtraGlobe.v1"
  static let keyboardShowOutputLanguageButton = "canto.keyboard.showOutputLanguageButton.v1"
  static let keyboardShowAIButton = "canto.keyboard.showAIButton.v1"
  static let keyboardSwipeTypingEnabled = "keyboardSwipeTypingEnabled"
  static let keyboardAdaptiveTouchEnabled = "canto.keyboard.adaptiveTouchEnabled"
  static let experimentalLiveDictationEnabled = "canto.dictation.experimentalLiveEnabled"
  static let liveFirstWindowSamples = "canto.dictation.firstWindowSamples.v1"
  static let experimentalMeetingRecordEnabled = "canto.dictation.experimentalMeetingEnabled"
  static let keyboardHapticDriver = "keyboardHapticDriver"
  static let keyboardAutoCapitalizationEnabled = "keyboardAutoCapitalizationEnabled"
  static let keyboardAutoCorrectionEnabled = "canto.keyboard.autoCorrectionEnabled.v1"
  static let keyboardSpellCheckingEnabled = "canto.keyboard.spellCheckingEnabled.v1"
  static let keyboardTypingLanguage = "keyboardTypingLanguage"
  static let keyboardRomanizationScheme = "keyboardRomanizationScheme"
  static let keyboardHapticStrength = "keyboardHapticStrength"
  static let keyboardHoldMilliseconds = "canto.keyboard.holdMilliseconds.v1"
  static let periodShortcutEnabled = "periodShortcutEnabled"
  static let entitlementStatus = "entitlementStatus"
  static let entitlementEnvironment = "entitlementEnvironment"
  static let freeWordsUsed = "freeWordsUsed"
}

enum HistoryRetentionPolicy: String, CaseIterable, Sendable {
  case never
  case last5
  case last25
  case last50
  case last100
  case last500
  case past24Hours
  case pastWeek
  case pastMonth
  case forever

  var displayNameKey: String {
    switch self {
    case .never: "Never"
    case .last5: "Last 5 recordings"
    case .last25: "Last 25 recordings"
    case .last50: "Last 50 recordings"
    case .last100: "Last 100 recordings"
    case .last500: "Last 500 recordings"
    case .past24Hours: "Past 24 hours"
    case .pastWeek: "Past week"
    case .pastMonth: "Past month"
    case .forever: "Forever"
    }
  }

  var shortDisplayNameKey: String {
    switch self {
    case .never: "Never"
    case .last5: "Last 5"
    case .last25: "Last 25"
    case .last50: "Last 50"
    case .last100: "Last 100"
    case .last500: "Last 500"
    case .past24Hours: "24 hours"
    case .pastWeek: "1 week"
    case .pastMonth: "1 month"
    case .forever: "Forever"
    }
  }
}

enum DarwinNotificationName {
  static let transcriptionReady = "app.sayboard.transcriptionReady"
  static let experimentalLiveTranscriptUpdated = "app.sayboard.experimentalLiveTranscriptUpdated"
  static let voiceProgressUpdated = "app.sayboard.voiceProgressUpdated"
  static let dictationStarted = "app.sayboard.dictationStarted"
  static let dictationStopped = "app.sayboard.dictationStopped"
  static let requestStartDictation = "app.sayboard.requestStartDictation"
  static let requestStopDictation = "app.sayboard.requestStopDictation"
  static let requestCancelDictation = "app.sayboard.requestCancelDictation"
  static let sessionStarted = "app.sayboard.sessionStarted"
  static let sessionEnded = "app.sayboard.sessionEnded"
  static let requestSessionStatus = "app.sayboard.requestSessionStatus"
  static let keyboardVoiceActivityChanged = "app.sayboard.keyboardVoiceActivityChanged"
  static let keyboardChromePreferencesChanged = "app.sayboard.keyboardChromePreferencesChanged"
  static let fullAccessChanged = "app.sayboard.fullAccessChanged"
  static let modelLoadingFailed = "app.sayboard.modelLoadingFailed"
  static let requestLLMProcessing = "app.sayboard.requestLLMProcessing"
  static let llmProcessingStarted = "app.sayboard.llmProcessingStarted"
  static let llmProcessingComplete = "app.sayboard.llmProcessingComplete"
  static let llmProcessingFailed = "app.sayboard.llmProcessingFailed"
  static let dictationLockChanged = "app.sayboard.dictationLockChanged"
  static let keyboardShownInPractice = "app.sayboard.keyboardShownInPractice"
}

enum SessionAutoStopPolicy: String, CaseIterable, Sendable {
  case never
  case fiveMinutes
  case fifteenMinutes
  case thirtyMinutes
  case oneHour
  case twoHours
  case fourHours
  case eightHours
  case twelveHours

  var displayNameKey: String {
    switch self {
    case .never: "Never"
    case .fiveMinutes: "5 minutes"
    case .fifteenMinutes: "15 minutes"
    case .thirtyMinutes: "30 minutes"
    case .oneHour: "1 hour"
    case .twoHours: "2 hours"
    case .fourHours: "4 hours"
    case .eightHours: "8 hours"
    case .twelveHours: "12 hours"
    }
  }

  var timeoutSeconds: TimeInterval? {
    switch self {
    case .never: nil
    case .fiveMinutes: 300
    case .fifteenMinutes: 900
    case .thirtyMinutes: 1_800
    case .oneHour: 3_600
    case .twoHours: 7_200
    case .fourHours: 14_400
    case .eightHours: 28_800
    case .twelveHours: 43_200
    }
  }
}

extension Notification.Name {
  static let appLanguageChangeRequested = Notification.Name("app.sayboard.appLanguageChangeRequested")
  static let dictationFailedNoModel = Notification.Name("app.sayboard.dictationFailedNoModel")
  static let dictationFailedNoMic = Notification.Name("app.sayboard.dictationFailedNoMic")
  static let purchaseScreenRequested = Notification.Name("app.sayboard.purchaseScreenRequested")
}

enum AppLanguageConfig {

  static let supported: Set = [
    "en",
    "ru",
    "bg",
    "cs",
    "da",
    "de",
    "el",
    "es",
    "et",
    "fi",
    "fr",
    "hi",
    "hr",
    "hu",
    "it",
    "ja",
    "ko",
    "lt",
    "lv",
    "nl",
    "no",
    "pl",
    "pt",
    "ro",
    "sk",
    "sl",
    "sv",
    "tr",
    "uk",
    "zh-Hans",
    "zh-Hant",
  ]
  static let fallback = "en"

  static func migratedStoredLanguage(_ code: String) -> String {
    if code == "zh" { return "zh-Hans" }
    return code
  }

  static func resolveLanguage(from preferredLanguages: [String]) -> String {
    guard let preferred = preferredLanguages.first else { return self.fallback }
    let components = preferred.replacingOccurrences(of: "_", with: "-")
      .lowercased().split(separator: "-").map(String.init)
    if components.first == "zh" {
      if components.contains("hans") { return "zh-Hans" }
      if components.contains("hant") { return "zh-Hant" }
      return components.contains("hk") || components.contains("mo")
        || components.contains("tw") ? "zh-Hant" : "zh-Hans"
    }
    if components.first == "yue" { return "zh-Hant" }
    let systemLanguage = Locale(identifier: preferred).language.languageCode?.identifier
      ?? self.fallback
    let appLanguage = self.systemLanguageAliases[systemLanguage] ?? systemLanguage
    return self.supported.contains(appLanguage) ? appLanguage : self.fallback
  }

  private static let systemLanguageAliases = ["nb": "no", "nn": "no"]

}

enum AnimationSpeed {
  static let globalMultiplier: Float = 1.5
}
