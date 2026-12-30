
import SwiftUI

struct LLMModelsSection: View {

  var body: some View {
    let recommendation = self.recommendedVariant
    let variants = self.filteredAndSortedVariants(recommendation: recommendation)
    return Group {
      if let replaced = self.llmDownloadService.replacedByUpgrade {
        self.upgradeNotice(replaced: replaced)
      }
      if let notice = self.llmDownloadService.selectionNotice {
        ModelNoticeRow(text: Text(notice))
      }
      self.languageFilterButton
      LLMModelDiscoverySection()
      VStack(spacing: 12) {
        ForEach(variants) { variant in
          self.modelCard(for: variant, recommendation: recommendation)
        }
      }
    }
    .sensoryFeedback(.selection, trigger: self.selectionHapticTrigger)
    .sheet(isPresented: self.$showLanguagePicker) {
      LanguagePickerView(
        mode: .single(self.$selectedLanguageFilter),
        availableLanguages: SpeechLanguages.selectableCodes(for: LLMModelVariant.allSupportedLanguages),
      )
    }
  }

  @EnvironmentObject private var llmDownloadService: LLMDownloadService
  @Environment(\.locale) private var locale
  @State private var selectedLanguageFilter: String?
  @State private var showLanguagePicker = false
  @State private var selectionHapticTrigger = false

  private var recommendedVariant: LLMModelVariant {
    return self.llmDownloadService.recommendedVariant(
      for: self.selectedLanguageFilter.map { [$0] } ?? SharedSettings().textProcessingLanguages
    )
  }

  private var effectiveSelectedVariant: LLMModelVariant {
    self.llmDownloadService.selectedVariant
  }

  private var catalogVariants: [LLMModelVariant] {
    LLMModelVariant.allCases.filter { !$0.isSuperseded || self.llmDownloadService.isDownloaded($0) }
  }

  private func filteredAndSortedVariants(recommendation: LLMModelVariant) -> [LLMModelVariant] {
    let variants =
      if let language = self.selectedLanguageFilter {
        self.catalogVariants.filter { $0.supportedLanguages.contains(SpeechLanguages.recognitionCode(for: language)) }
      } else {
        self.catalogVariants
      }
    return variants.sorted {
      self.sortKey(for: $0, recommendation: recommendation)
        .precedes(self.sortKey(for: $1, recommendation: recommendation))
    }
  }

  private var upgradeNoticeHeader: some View {
    HStack(alignment: .top) {
      Text("Model updated")
        .font(.subheadline.weight(.semibold))
      Spacer()
      Button {
        self.llmDownloadService.dismissUpgradeNotice()
      } label: {
        Image(systemName: "xmark")
          .font(.caption.weight(.bold))
          .foregroundStyle(.secondary)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Dismiss")
    }
  }

  private var languageFilterButton: some View {
    HStack(spacing: 8) {
      self.filterChip
      self.filterResetButton
    }
  }

  private var filterChip: some View {
    Button {
      self.showLanguagePicker = true
    } label: {
      HStack(spacing: 6) {
        Image(systemName: "globe")
          .font(.subheadline)
        self.filterLabel
        Image(systemName: "chevron.up.chevron.down")
          .font(.caption2)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .background(
        self.selectedLanguageFilter != nil
          ? Color.accentColor.opacity(0.12)
          : Color(.secondarySystemGroupedBackground)
      )
      .foregroundStyle(
        self.selectedLanguageFilter != nil
          ? Color.accentColor
          : Color.secondary
      )
      .clipShape(Capsule())
    }
    .buttonStyle(.plain)
  }

  @ViewBuilder
  private var filterResetButton: some View {
    if self.selectedLanguageFilter != nil {
      Button {
        self.selectedLanguageFilter = nil
      } label: {
        Image(systemName: "xmark.circle.fill")
          .font(.body)
          .foregroundStyle(.secondary)
      }
      .buttonStyle(.plain)
    }
  }

  @ViewBuilder
  private var filterLabel: some View {
    if let code = self.selectedLanguageFilter {
      Text(self.locale.capitalizedLanguageName(forLanguageCode: code))
        .font(.subheadline)
    } else {
      Text("All languages")
        .font(.subheadline)
    }
  }

  private func upgradeNotice(replaced: LLMModelVariant) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      self.upgradeNoticeHeader
      Text("Now using \(self.effectiveSelectedVariant.displayName). \(replaced.displayName) is still on your device.")
        .font(.footnote)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      self.upgradeNoticeActions(replaced: replaced)
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(Color(.secondarySystemGroupedBackground))
    .clipShape(RoundedRectangle(cornerRadius: 12))
  }

  private func upgradeNoticeActions(replaced: LLMModelVariant) -> some View {
    HStack(spacing: 12) {
      Button("Switch back") {
        self.llmDownloadService.revertUpgrade()
      }
      Button("Remove", role: .destructive) {
        self.llmDownloadService.deleteReplacedModel()
      }
      Spacer()
      Text(verbatim: replaced.formattedDownloadSize(locale: self.locale))
        .font(.caption)
        .foregroundStyle(.secondary)
    }
    .font(.footnote.weight(.medium))
    .buttonStyle(.plain)
  }

  private func sortKey(for variant: LLMModelVariant,
                       recommendation: LLMModelVariant) -> ModelListSortKey {
    let isDownloaded = self.llmDownloadService.isDownloaded(variant)
    return ModelListSortKey(
      isActive: isDownloaded && variant == self.effectiveSelectedVariant,
      isDownloaded: isDownloaded,
      isSupported: variant.isSupportedOnCurrentDevice,
      isRecommended: variant == recommendation,
      catalogRank: variant.catalogRank,
      languageCoverage: ModelLanguageCoverage(requested: self.selectedLanguageFilter.map { [$0] }
        ?? SharedSettings().textProcessingLanguages).score(supported: variant.supportedLanguages)
    )
  }

  private func canOfferUpdate(for installed: LLMModelVariant) -> Bool {
    guard self.llmDownloadService.isDownloaded(installed), let successor = installed.successor,
          successor.isSupportedOnCurrentDevice else { return false }
    if case .notDownloaded = self.llmDownloadService.state(for: successor) { return true }
    return false
  }

  private func modelCard(for variant: LLMModelVariant,
                         recommendation: LLMModelVariant) -> some View {
    let downloadState = self.llmDownloadService.state(for: variant)
    let isActive = self.effectiveSelectedVariant == variant && self.llmDownloadService.isDownloaded(variant)

    return LLMModelCardView(
      variant: variant,
      recommended: variant == recommendation,
      isActive: isActive,
      downloadState: downloadState,
      onSelect: {
        if self.llmDownloadService.selectVariant(variant) { self.selectionHapticTrigger.toggle() }
      },
      onDownload: {
        self.llmDownloadService.startDownload(variant: variant)
      },
      onCancel: {
        self.llmDownloadService.cancelDownload(variant: variant)
      },
      onRetry: {
        self.llmDownloadService.dismissError(variant: variant)
        self.llmDownloadService.startDownload(variant: variant)
      },
      onRemove: {
        self.llmDownloadService.deleteModel(variant: variant)
      },
      updateAvailable: self.canOfferUpdate(for: variant),
      onUpdate: { self.llmDownloadService.requestValidatedUpdate(from: variant) }
    )
    .equatable()
  }
}


