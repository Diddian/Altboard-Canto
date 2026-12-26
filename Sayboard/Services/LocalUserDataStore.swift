import Foundation
import ZIPFoundation

@MainActor
enum LocalUserDataStore {
  enum Category: String, CaseIterable, Identifiable, Sendable {
    case voiceNotes, meetings, vocabulary, conversationDraft
    var id: String { self.rawValue }
    var title: String {
      switch self {
      case .voiceNotes: "Voice Notes"
      case .meetings: "Meetings"
      case .vocabulary: "Corrections & Suggestions"
      case .conversationDraft: "Conversation Draft"
      }
    }
  }

  private(set) static var isExporting = false

  static var hasActiveOperation: Bool {
    let settings = SharedSettings()
    let dictationPending = !settings.dictationCancellationRequested
      && settings.dictationSessionToken.flatMap { UUID(uuidString: $0) } != nil
      && (DictationCapturePolicy.isPendingStart(
        startedAt: settings.recordingStartedAt, now: Date().timeIntervalSinceReferenceDate
      ) || TranscriptionBridge.readVoiceProgress()?.isCurrent(
        for: settings.dictationSessionToken, cancelled: settings.dictationCancellationRequested
      ) == true)
    return self.isExporting || settings.isRecording || dictationPending || settings.isLLMProcessing
      || MeetingRecordingCoordinator.shared.isRecording
      || MeetingRecordingCoordinator.shared.isFinalizing
      || MeetingRecordingCoordinator.shared.translatingRecordID != nil
      || ConversationCoordinator.shared.recordingSide != nil
      || ConversationCoordinator.shared.processing
  }

  static func deleteOldTemporaryFiles() throws -> Int {
    guard !LocalUserDataStore.hasActiveOperation else { throw CocoaError(.userCancelled) }
    let fm = FileManager.default
    let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
      .resolvingSymlinksInPath().standardizedFileURL
    let temporary = fm.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL
    guard temporary.isFileURL, temporary.path.hasPrefix(home.path + "/") else {
      throw CocoaError(.fileWriteNoPermission)
    }
    let cutoff = Date().addingTimeInterval(-3600)
    let files = try fm.contentsOfDirectory(
      at: temporary, includingPropertiesForKeys: [
        .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey
      ])
    var deleted = 0
    for file in files {
      let values = try file.resourceValues(forKeys: [
        .isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey
      ])
      guard values.isSymbolicLink != true, values.isRegularFile == true,
            let modified = values.contentModificationDate, modified < cutoff else { continue }
      try fm.removeItem(at: file)
      deleted += 1
    }
    FeatureDiagnostics.record(.storage, .completed)
    return deleted
  }

  static let learnedKeys = [
    ConfirmedChoiceLearning.chineseKey,
    CantoneseSchemePreference.candidateStorageKey,
    CantoneseSchemePreference.preferenceStorageKey,
    ConfirmedChoiceLearning.shapeWordKey,
    ConfirmedChoiceLearning.shapeGenerationKey,
    ConfirmedChoiceLearning.strokePrefixKey,
    ConfirmedChoiceLearning.latinKey,
    ConfirmedChoiceLearning.customLatinKey,
    ConfirmedChoiceLearning.hiddenKey
  ]

  static func resetLearning() {
    guard let defaults = AppGroup.sharedDefaults else { return }
    for key in self.learnedKeys { defaults.removeObject(forKey: key) }
    CantonesePersonalSpelling.clearObserved(defaults: defaults)
    KeyboardExperimentMetrics.reset(defaults: defaults)
    defaults.synchronize()
  }

  static func vocabularyData() throws -> Data {
    guard let defaults = AppGroup.sharedDefaults else {
      throw CocoaError(.fileReadNoSuchFile)
    }
    func counts(for key: String) -> [String: Int] {
      defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
    }
    let manual = SharedSettings().cantoneseCorrectionRules.map {
      PersonalVocabularyExport.CorrectionEntry(
        language: "und", heard: $0.heard, intended: $0.intended
      )
    }
    let learned = LatinSpeechCorrectionLearning.read(defaults: defaults).map {
      PersonalVocabularyExport.CorrectionEntry(
        language: $0.language, heard: $0.heard, intended: $0.intended
      )
    }
    let spellingRecords = CantonesePersonalSpelling.read(defaults: defaults)
    let spellingExport = spellingRecords.aliases.map { record in
      PersonalVocabularyExport.SpellingEntry(scope: record.scope, spelling: record.spelling,
        text: record.text, canonical: record.canonical, confirmed: true)
    } + spellingRecords.observed.map { record in
      PersonalVocabularyExport.SpellingEntry(scope: record.scope, spelling: record.spelling,
        text: record.text, canonical: record.canonical, confirmed: false)
    }
    return try PersonalVocabularyExport.encode(
      cantonese: counts(for: CantoneseSchemePreference.candidateStorageKey),
      latin: ConfirmedChoiceLearning.latinCounts(defaults: defaults),
      hiddenWords: ConfirmedChoiceLearning.HiddenWords(defaults: defaults).words.sorted(),
      romanization: counts(for: CantoneseSchemePreference.preferenceStorageKey),
      confirmedChinese: ConfirmedChoiceLearning.chineseCounts(defaults: defaults),
      shapes: counts(for: ConfirmedChoiceLearning.shapeWordKey),
      shapeGenerations: counts(for: ConfirmedChoiceLearning.shapeGenerationKey),
      strokePrefixes: counts(for: ConfirmedChoiceLearning.strokePrefixKey),
      manualCorrections: manual + learned, personalSpellings: spellingExport
    )
  }

  static func delete(_ categories: [Category]) throws {
    guard !self.hasActiveOperation else { throw CocoaError(.userCancelled) }
    FeatureDiagnostics.record(.data, .started)
    do {
      guard AppGroup.sharedDefaults != nil else { throw CocoaError(.fileWriteNoPermission) }
      for category in categories {
        switch category {
        case .voiceNotes:
          let removed = HistoryStore.shared.deleteAllRecords()
          if !removed, !(try HistoryStore.shared.readRecords()).isEmpty {
            throw CocoaError(.fileWriteUnknown)
          }
          if let pending = AppGroup.containerURL?.appendingPathComponent("transcription-outbox-v1"),
             FileManager.default.fileExists(atPath: pending.path) {
            try FileManager.default.removeItem(at: pending)
          }
          if let audio = HistoryStore.shared.audioDirectoryURL {
            try FileManager.default.removeItem(at: audio)
          }
        case .meetings:
          let recorder = MeetingRecordingCoordinator.shared
          guard recorder.deleteAllRecords() else { throw CocoaError(.fileWriteUnknown) }
        case .conversationDraft:
          guard ConversationCoordinator.shared.discardDraft() else { throw CocoaError(.fileWriteUnknown) }
        case .vocabulary:
          self.resetLearning()
          AppGroup.sharedDefaults?.removeObject(forKey: CantonesePersonalSpelling.storageKey)
          SharedSettings().cantoneseCorrectionRules = []
          AppGroup.sharedDefaults?.removeObject(forKey: LatinSpeechCorrectionLearning.storageKey)
          AppGroup.sharedDefaults?.synchronize()
        }
      }
      FeatureDiagnostics.record(.data, .completed)
    } catch {
      FeatureDiagnostics.record(.data, .failed)
      throw error
    }
  }

  static func export(_ categories: [Category]) async throws -> URL {
    guard !self.hasActiveOperation else { throw CocoaError(.userCancelled) }
    self.isExporting = true
    defer { self.isExporting = false }
    FeatureDiagnostics.record(.data, .started)
    do {
      guard let group = AppGroup.containerURL else { throw CocoaError(.fileReadNoSuchFile) }
      let wantsNotes = categories.contains(.voiceNotes)
      var historyIndexUnreadable = false
      var records = [HistoryRecord]()
      if wantsNotes {
        do { records = try HistoryStore.shared.readRecords() }
        catch {
          historyIndexUnreadable = true
          FeatureDiagnostics.record(.data, .fallback)
        }
      }
      let historyData = try JSONEncoder().encode(records)
      let rawIndexURL = historyIndexUnreadable ? HistoryStore.shared.rawHistoryIndexURL : nil
      let audioDirectory = HistoryStore.shared.audioDirectoryURL
      let recoveryExport = historyIndexUnreadable
      let vocabulary = categories.contains(.vocabulary) ? try self.vocabularyData() : nil
      let worker = Task.detached(priority: .userInitiated) { () throws -> URL in
        let fm = FileManager.default
        let temporary = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = temporary.appendingPathComponent("Altboard-Data", isDirectory: true)
        do {
          try Task.checkCancellation()
          try fm.createDirectory(at: folder, withIntermediateDirectories: true)
          if categories.contains(.voiceNotes) {
            let notes = folder.appendingPathComponent("Voice-Notes", isDirectory: true)
            try fm.createDirectory(at: notes, withIntermediateDirectories: true)
            try historyData.write(to: notes.appendingPathComponent("records.json"), options: .atomic)
            if recoveryExport {
              try Task.checkCancellation()
              let warning = "The saved history index could not be decoded. " +
                "The audio files and any unindexed recording metadata are retained in Audio. " +
                "If available, the original index is preserved as Original-History-Index.json."
              try warning.write(to: notes.appendingPathComponent("History-Recovery.txt"),
                atomically: true, encoding: .utf8)
              if let rawIndexURL, fm.fileExists(atPath: rawIndexURL.path) {
                do {
                  try fm.copyItem(at: rawIndexURL,
                    to: notes.appendingPathComponent("Original-History-Index.json"))
                } catch {
                  FeatureDiagnostics.record(.data, .failed)
                }
              }
            }
            if let audio = audioDirectory, fm.fileExists(atPath: audio.path) {
              try Task.checkCancellation()
              try fm.copyItem(at: audio, to: notes.appendingPathComponent("Audio", isDirectory: true))
            }
          }
          if categories.contains(.voiceNotes) {
            let pending = group.appendingPathComponent("transcription-outbox-v1", isDirectory: true)
            if fm.fileExists(atPath: pending.path) {
              try fm.copyItem(at: pending, to: folder.appendingPathComponent("Pending-Dictation", isDirectory: true))
            }
          }
          if categories.contains(.meetings) {
            let meetings = group.appendingPathComponent("meetings", isDirectory: true)
            if fm.fileExists(atPath: meetings.path) {
              try Task.checkCancellation()
              try fm.copyItem(at: meetings, to: folder.appendingPathComponent("Meetings", isDirectory: true))
            }
          }
          if categories.contains(.conversationDraft) {
            let draft = group.appendingPathComponent("conversation-draft", isDirectory: true)
            if fm.fileExists(atPath: draft.path) {
              try Task.checkCancellation()
              try fm.copyItem(at: draft, to: folder.appendingPathComponent("Conversation-Draft", isDirectory: true))
            }
          }
          if let vocabulary {
            try Task.checkCancellation()
            try vocabulary.write(to: folder.appendingPathComponent("Vocabulary.json"), options: .atomic)
          }
          try Task.checkCancellation()
          let archive = temporary.appendingPathComponent("Altboard-Data.zip")
          try fm.zipItem(at: folder, to: archive)
          try Task.checkCancellation()
          try fm.removeItem(at: folder)
          try fm.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: archive.path)
          try Task.checkCancellation()
          return archive
        } catch {
          try? fm.removeItem(at: temporary)
          throw error
        }
      }
      let exportURL = try await withTaskCancellationHandler {
        try await worker.value
      } onCancel: {
        worker.cancel()
      }
      if Task.isCancelled {
        try? FileManager.default.removeItem(at: exportURL.deletingLastPathComponent())
        throw CancellationError()
      }
      FeatureDiagnostics.record(.data, .completed)
      return exportURL
    } catch is CancellationError {
      FeatureDiagnostics.record(.data, .cancelled)
      throw CancellationError()
    } catch {
      FeatureDiagnostics.record(.data, .failed)
      throw error
    }
  }
}

