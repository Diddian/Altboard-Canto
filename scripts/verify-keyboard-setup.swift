import Foundation

enum SharedKey {
  static let onboardingRecord = "onboarding-record-test"
}

@main
enum KeyboardSetupSmoke {
  static func main() throws {
    for (response, expected) in [
      ("nei5", ChineseInputMode.phonetic), ("NEI", .phonetic),
      (" OF ", .quick), ("人火", .quick), ("o n f", .cangjie),
      ("人弓火", .cangjie), (",/,n/", .stroke), ("丿丨丿乛丨", .stroke)
    ] {
      precondition(KeyboardSetupPolicy.suggestedMethod(for: response) == expected)
    }
    for response in ["", "ab", "日月", "明", "unknown", String(repeating: "n", count: 33)] {
      precondition(KeyboardSetupPolicy.suggestedMethod(for: response) == nil)
    }
    precondition(KeyboardSetupPolicy.example(for: .quick).contains("OF"))
    precondition(KeyboardSetupPolicy.example(for: .cangjie).contains("ONF"))
    precondition(!KeyboardSetupPolicy.canFinishTypingTest(confirmedKeyboard: false, text: "hello"))
    precondition(!KeyboardSetupPolicy.canFinishTypingTest(confirmedKeyboard: true, text: " \n "))
    precondition(KeyboardSetupPolicy.canFinishTypingTest(confirmedKeyboard: true, text: "你好"))

    let plans = [["yue", "en"], ["de", "yue"], ["yue"], ["zh", "en"], ["en"], []]
    let expectsYue = [true, true, true, false, false, false]
    for asciiOnly in [false, true] {
      for (index, languages) in plans.enumerated() {
        let eligible = !asciiOnly && expectsYue[index]
        precondition(InputMethodCatalog.isAvailable(for: languages, asciiOnly: asciiOnly) == eligible)
        let configured = InputMethodCatalog.available(for: languages)
        precondition(configured.count == (expectsYue[index] ? 4 : 0))
        if expectsYue[index] {
          precondition(configured.map(\.identifier) == [
            "yue.phonetic", "yue.quick", "yue.cangjie", "yue.stroke",
          ])
        }
        for (nextIndex, next) in plans.enumerated() {
          precondition(InputMethodCatalog.shouldResetComposition(
            from: languages, to: next, asciiOnly: asciiOnly
          ) == (!asciiOnly && expectsYue[index] != expectsYue[nextIndex]))
        }
      }
    }
    let nextModes: [ChineseInputMode] = [.quick, .cangjie, .stroke, .phonetic]
    for (mode, next) in zip(ChineseInputMode.allCases, nextModes) {
      precondition(ChineseInputMode(rawValue: mode.rawValue) == mode)
      precondition(mode.next == next)
    }

    for cantoneseAvailable in [false, true] {
      for hasActiveTypingInteraction in [false, true] {
        for showsVoiceStatus in [false, true] {
          precondition(InputMethodCatalog.showsAlongsideIdleSuggestions(
            cantoneseAvailable: cantoneseAvailable,
            hasActiveTypingInteraction: hasActiveTypingInteraction,
            showsVoiceStatus: showsVoiceStatus
          ) == (cantoneseAvailable && !hasActiveTypingInteraction && !showsVoiceStatus))
        }
      }
    }

    precondition(progress(OnboardingRecord()).currentStep == .inputMethod)
    var record = OnboardingRecord()
    record.pass(.inputMethod)
    precondition(progress(record).currentStep == .languages)
    record.postponeVoiceSetup()
    precondition(record.chosenModel == nil)
    precondition(record.postponedSteps.isSuperset(of: [.languages, .microphone]))
    precondition(progress(record).currentStep == .keyboard)
    precondition(progress(record).nextStep(after: .languages) == .keyboard)
    precondition(progress(record).nextStep(after: .keyboard) == nil)
    precondition(progress(record).shownSteps(current: .keyboard) == [.inputMethod, .languages, .keyboard])
    precondition(progress(record, ready: true).nextStep(after: .keyboard) == nil)
    record.pass(.keyboard)
    let decoded = try JSONDecoder().decode(OnboardingRecord.self, from: JSONEncoder().encode(record))
    precondition(decoded == record)
    precondition(progress(decoded, ready: true).currentStep == nil)

    let legacyJSON = #"{"passedSteps":["languages","microphone","keyboard","keyboardType","writingStyle","practice"],"chosenModel":"parakeet-v3"}"#
    let legacy = try JSONDecoder().decode(OnboardingRecord.self, from: Data(legacyJSON.utf8))
    precondition(!legacy.prefersTypingOnly)
    precondition(legacy.chosenModel == "parakeet-v3")
    precondition(progress(legacy).currentStep == nil)

    record.prefersTypingOnly = false
    record.chosenModel = "parakeet-v3"
    record.pass(.languages)
    precondition(progress(record).nextStep(after: .languages) == .microphone)
    precondition(progress(record, ready: true).nextStep(after: .languages) == .keyboard)
    precondition(progress(record, ready: true).nextStep(after: .writingStyle) == .practice)

    let suite = "app.sayboard.keyboard-setup-tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    record.postponeVoiceSetup()
    OnboardingRecordStore(defaults: defaults).save(record)
    precondition(OnboardingRecordStore(defaults: defaults).load() == record)
    OnboardingRecordStore(defaults: defaults).forgetFinishedPostponements(
      SetupChecklist(microphoneGranted: true, keyboardAdded: true,
        fullAccessGranted: true, hasUsableModel: true)
    )
    precondition(OnboardingRecordStore(defaults: defaults).load().prefersTypingOnly)
    print("Keyboard setup: method matching, typing-only route, legacy records and resumption PASS")
  }

  static func progress(_ record: OnboardingRecord, ready: Bool = false) -> OnboardingProgress {
    OnboardingProgress(record: record, microphoneGranted: ready, keyboardReady: ready,
      hasUsableModel: ready, isDictationLocked: false)
  }
}
