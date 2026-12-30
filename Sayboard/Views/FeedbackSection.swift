
import SwiftUI
import UIKit

struct FeedbackSection: View {

  var body: some View {
    self.feedbackSection
    #if APPSTORE
    .alert("No Mail App Set Up", isPresented: self.$showsMailFallback) {
      Button("Open a GitHub Issue") {
        self.open(SupportLinks.newIssueURL)
      }
      Button("OK", role: .cancel) { }
    } message: {
      Text(
        """
        This device has no mail app to open, so the address is on your clipboard instead. \
        Paste \(SupportLinks.supportAddress) wherever you read your email.
        """
      )
    }
    #endif
  }

  private var feedbackSection: some View {
    Section {
      Button("Open a GitHub Issue") {
        self.open(SupportLinks.newIssueURL)
      }
      #if APPSTORE
      Button("Write an Email") {
        self.openSupportEmail()
      }
      #else
      ShareLink(item: SupportLinks.reportText)
      #endif
    } header: {
      Text("Report a Problem")
    } footer: {
      Text(Self.footerMessage)
    }

  }

  private static let footerMessage: LocalizedStringKey = """
    Please report any bug you find. AltCanto Board has no analytics and no telemetry, \
    so the only bugs we know about are the ones people report.
    """

  @Environment(\.openURL) private var openURL
  #if APPSTORE
  @State private var showsMailFallback = false
  #endif

  private func open(_ url: URL?) {
    guard let url else { return }
    self.openURL(url)
  }

  #if APPSTORE
  private func openSupportEmail() {
    guard let url = SupportLinks.supportEmailURL else { return }
    self.openURL(url) { accepted in
      guard !accepted else { return }
      UIPasteboard.general.string = SupportLinks.supportAddress
      self.showsMailFallback = true
    }
  }
  #endif
}
