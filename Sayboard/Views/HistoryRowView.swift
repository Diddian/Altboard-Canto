import SwiftUI

struct HistoryCorrectionAnchor: Hashable {
  let recordID: UUID
}

struct HistoryRowView: View {

  let record: HistoryRecord
  let onDelete: () -> Void
  let onCorrection: (String) -> Bool
  var onEditingChanged: (Bool) -> Void = { _ in }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      self.headerRow
      if self.record.isTranslation, let target = self.record.outputLanguageCode {
        VStack(alignment: .leading, spacing: 4) {
          if let source = self.originalLanguageText, !source.isEmpty, source != self.displayedText {
            Text("Original Language").font(.caption.weight(.semibold))
              .foregroundStyle(.secondary)
            Text(verbatim: source).font(.body).foregroundStyle(.primary)
              .textSelection(.enabled)
          }
          Text("Translation · \(PreferredVoiceLanguages.outputShortLabel(for: target))")
            .font(.caption.weight(.semibold)).foregroundStyle(.blue)
          if self.isEditing {
            self.correctionEditor
          } else {
            self.transcriptionText.foregroundStyle(.blue)
          }
        }
      } else if self.isEditing {
        self.correctionEditor
      } else {
        self.transcriptionText
      }
      self.audioPlayerControls
    }
    .padding(.vertical, 4)
  }

  @EnvironmentObject private var playerService: AudioPlayerService
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var isExpanded = false
  @State private var copied = false
  @State private var isEditing = false
  @State private var correctedDraft = ""
  @State private var correctionError: String?
  @FocusState private var correctionFocused: Bool
  @ScaledMetric(relativeTo: .body) private var editorHeight: CGFloat = 110

  private var displayedText: String { self.record.displayedTranscription }

  private var originalLanguageText: String? {
    guard self.record.isTranslation, let source = self.record.originalASR else { return nil }
    // This is the same display-only source rule used while translating.
    return CantoneseOutput.sourceForDictationTranslation(
      source, preferredLanguages: self.record.recognitionLanguages
    ).previewText
  }

  private let truncationThreshold = 150
  private let truncationSuffixReserve = 20

  private var needsTruncation: Bool {
    self.displayedText.count > self.truncationThreshold
  }

  private var truncatedTranscription: String {
    let targetLength = self.truncationThreshold - self.truncationSuffixReserve
    let prefix = self.displayedText.prefix(targetLength)
    if let lastSpace = prefix.lastIndex(of: " ") {
      return String(prefix[prefix.startIndex..<lastSpace])
    }
    return String(prefix)
  }

  private var headerRow: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .center, spacing: 8) {
        self.dateLabel.fixedSize(horizontal: true, vertical: false)
        Spacer(minLength: 0)
        self.recordActions
      }
      VStack(alignment: .leading, spacing: 4) {
        self.dateLabel
        self.recordActions
          .frame(maxWidth: .infinity, alignment: .trailing)
      }
    }
  }

  private var dateLabel: some View {
    Text(self.record.date, format: Date.FormatStyle(date: .abbreviated, time: .shortened))
      .font(.subheadline)
      .foregroundStyle(.secondary)
  }

  private var recordActions: some View {
    HStack(spacing: 4) {
      self.editButton
      self.copyButton
      self.deleteButton
    }
    .fixedSize(horizontal: true, vertical: false)
  }

  @ViewBuilder
  private var transcriptionText: some View {
    if self.displayedText.isEmpty {
      Text("No transcription")
        .font(.body)
        .foregroundStyle(.tertiary)
        .italic()
    } else if !self.needsTruncation {
      Text(self.displayedText)
        .font(.body)
        .onTapGesture { self.startCorrection() }
    } else if self.isExpanded {
      (Text(self.displayedText) + Text(" ") + Text("less").foregroundColor(.secondary))
        .font(.body)
        .onTapGesture {
          self.isExpanded = false
        }
    } else {
      (Text(self.truncatedTranscription) + Text("\u{2026} ") + Text("more").foregroundColor(.secondary))
        .font(.body)
        .onTapGesture {
          self.isExpanded = true
        }
    }
  }

  @ViewBuilder
  private var audioPlayerControls: some View {
    if let url = HistoryStore.shared.audioFileURL(for: record.audioFileName) {
      WaveformPlayerView(
        audioURL: url,
        totalDuration: self.record.duration,
        waveformSamples: self.record.waveformSamples,
        playerService: self.playerService,
      )
    }
  }

  private var editButton: some View {
    Button {
      self.startCorrection()
    } label: {
      Image(systemName: "pencil")
        .font(.system(size: 16))
        .foregroundStyle(.secondary)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(self.record.isTranslation
      ? Text("Edit Translation", tableName: "Storage") : Text("Correct recognized speech"))
  }

  private var correctionEditor: some View {
    VStack(alignment: .leading, spacing: 10) {
      (self.record.isTranslation
        ? Text("Edit Translation", tableName: "Storage") : Text("Correct Transcript"))
        .font(.subheadline.weight(.semibold))
      TextEditor(text: self.$correctedDraft)
        .font(.body)
        .scrollContentBackground(.hidden)
        .frame(height: min(self.editorHeight, 170))
        .padding(4)
        .background(Color(uiColor: .secondarySystemGroupedBackground),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .focused(self.$correctionFocused)
        .accessibilityLabel(self.record.isTranslation
          ? Text("Edit Translation", tableName: "Storage") : Text("Corrected spoken words"))
      if let correctionError = self.correctionError {
        Label(correctionError, systemImage: "exclamationmark.triangle")
          .font(.footnote)
          .foregroundStyle(.red)
      }
      ViewThatFits(in: .horizontal) {
        HStack {
          self.cancelCorrectionButton
          Spacer(minLength: 8)
          self.saveCorrectionButton
        }
        VStack(alignment: .leading, spacing: 6) {
          self.saveCorrectionButton
          self.cancelCorrectionButton
        }
      }
      (self.record.isTranslation
        ? Text("Translation edits are saved without learning speech corrections.", tableName: "Storage")
        : Text("Corrections stay on this iPhone and improve local matching; they do not retrain the speech model."))
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
    .padding(12)
    .background(Color(uiColor: .tertiarySystemBackground),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    .id(HistoryCorrectionAnchor(recordID: self.record.id))
    .task {
      await Task.yield()
      if !Task.isCancelled, self.isEditing { self.correctionFocused = true }
    }
  }

  private var cancelCorrectionButton: some View {
    Button("Cancel") { self.cancelCorrection() }
      .buttonStyle(.bordered)
  }

  private var saveCorrectionButton: some View {
    Button {
      if self.onCorrection(self.correctedDraft) {
        self.finishCorrection()
      } else {
        self.correctionError = "Unable to save locally. Check shared storage."
      }
    } label: {
      if self.record.isTranslation { Text("Save") } else { Text("Save & Learn") }
    }
    .buttonStyle(.borderedProminent)
    .disabled(self.correctedDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
  }

  private func finishCorrection() {
    self.correctionFocused = false
    self.correctionError = nil
    self.isEditing = false
    self.onEditingChanged(false)
  }

  private func cancelCorrection() {
    self.finishCorrection()
  }

  private func startCorrection() {
    guard !self.isEditing else { return }
    self.correctedDraft = self.displayedText
    self.isEditing = true
    self.correctionError = nil
    self.onEditingChanged(true)
  }

  private var copyButton: some View {
    Button {
      UIPasteboard.general.string = self.displayedText
      withAnimation(self.reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.5)) {
        self.copied = true
      }
      let delay = 0.75
      DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        withAnimation(self.reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.5)) {
          self.copied = false
        }
      }
    } label: {
      Image(self.copied ? "icon-check" : "icon-copy")
        .resizable()
        .frame(width: 18, height: 18)
        .foregroundStyle(self.copied ? .blue : .secondary)
        .scaleEffect(self.copied && !self.reduceMotion ? 1.2 : 1.0)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Copy Transcript")
    .disabled(self.displayedText.isEmpty)
  }

  private var deleteButton: some View {
    Button(role: .destructive) {
      self.onDelete()
    } label: {
      Image("icon-delete")
        .resizable()
        .frame(width: 18, height: 18)
        .foregroundStyle(.secondary)
        .frame(width: 44, height: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("Delete")
  }
}
