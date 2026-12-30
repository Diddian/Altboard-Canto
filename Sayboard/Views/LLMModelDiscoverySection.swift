import SwiftUI

struct LLMModelDiscoverySection: View {
  @EnvironmentObject private var downloadService: LLMDownloadService
  @State private var snapshots: [LLMModelDiscovery.Publisher: LLMModelDiscovery.PublisherSnapshot] = [:]
  @State private var failed: Set<LLMModelDiscovery.Publisher> = []
  @State private var checking = false
  @State private var showCatalogue = false
  @State private var refreshTask: Task<Void, Never>?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Button {
        guard !self.checking else { return }
        self.showCatalogue = true
        self.checking = true
        self.refreshTask = Task { await self.refresh() }
      } label: {
        HStack {
          Label("Check for model updates", systemImage: "arrow.trianglehead.clockwise.rotate.90")
          Spacer()
          if self.checking { ProgressView() }
        }
      }
      .disabled(self.checking)
      Text("Discover publisher releases. Only downloads validated for this build can be installed. Existing models and selection stay unchanged.")
        .font(.caption).foregroundStyle(.secondary)
      if self.showCatalogue {
        ForEach(LLMModelDiscovery.Publisher.allCases) { publisher in
          self.publisherSection(publisher)
        }
      }
    }
    .padding(12)
    .background(Color(.secondarySystemGroupedBackground))
    .clipShape(RoundedRectangle(cornerRadius: 12))
    .onDisappear {
      self.refreshTask?.cancel()
      self.refreshTask = nil
      self.checking = false
    }
  }

  @ViewBuilder
  private func publisherSection(_ publisher: LLMModelDiscovery.Publisher) -> some View {
    Text(publisher.rawValue).font(.subheadline.weight(.semibold))
    if self.failed.contains(publisher) {
      Text("Couldn't refresh. Cached results, if any, are shown below.")
        .font(.caption).foregroundStyle(.secondary)
    }
    if let snapshot = self.snapshots[publisher] {
      Text(snapshot.checkedAt, style: .relative)
        .font(.caption2).foregroundStyle(.secondary)
      if snapshot.candidates.isEmpty {
        Text("No matching text-model releases returned.").font(.caption)
      }
      ForEach(snapshot.candidates) { candidate in
        VStack(alignment: .leading, spacing: 4) {
          Text(verbatim: candidate.id).font(.caption.weight(.medium))
          if let variant = candidate.verifiedVariant {
            Text("Verified download available in this build").font(.caption2)
            if variant.isSupportedOnCurrentDevice,
               case .notDownloaded = self.downloadService.state(for: variant) {
              Button("Download") {
                self.downloadService.requestValidatedDiscoveryDownload(variant)
              }.font(.caption).buttonStyle(.bordered)
            }
          } else {
            Text(candidate.hasChangedPinnedRevision
              ? "Changed publisher revision · app verification required"
              : candidate.hasGGUF ? "Unvalidated GGUF · app verification required"
              : "No verified mobile GGUF · not installable")
              .font(.caption2).foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
  }

  @MainActor private func refresh() async {
    self.failed = []
    for publisher in LLMModelDiscovery.Publisher.allCases {
      do {
        let snapshot = try await LLMModelDiscovery.fetch(publisher)
        guard !Task.isCancelled else { return }
        self.snapshots[publisher] = snapshot
      } catch {
        guard !Task.isCancelled else { return }
        self.failed.insert(publisher)
      }
    }
    guard !Task.isCancelled else { return }
    self.checking = false
    self.refreshTask = nil
  }
}
