import SwiftUI
import UIKit

struct MainTabView: View {

  let isBehindOnboarding: Bool

  var body: some View {
    ZStack {
      self.tabsWithHandlers

      if let banner = self.activeBanner {
        self.bannerView(for: banner)
          .zIndex(1)
      }
    }
    .task {
      if self.selectedTab == "models" { self.selectedTab = TabID.meetings.rawValue }
      self.activeBanner = Self.initialBanner()
    }
    .onChange(of: self.isBehindOnboarding) { _, isBehind in
      if !isBehind { self.activeBanner = self.recheckBanner() }
    }
    .onReceive(NotificationCenter.default.publisher(for: .purchaseScreenRequested)) { _ in
      guard !self.isBehindOnboarding else { return }
      self.isPurchaseScreenPresented = true
    }
    .onChange(of: self.isDictationLocked) { _, isLocked in
      if isLocked {
        if self.activeBanner == nil { self.activeBanner = .freeDictationUsedUp }
      } else {
        self.recheckActiveBanner()
      }
    }
    .onChange(of: self.entitlementStatus) { _, status in
      if status == .unlocked { self.isPurchaseScreenPresented = false }
    }
    .purchaseScreen(isPresented: self.$isPurchaseScreenPresented)
  }

  private enum TabID: String, CaseIterable {
    case history
    case conversation
    case translation
    case meetings
    case settings
  }

  private enum SettingsRoute: Hashable {
    case speechModels
    #if !APPSTORE
    case fieldDiagnostics
    #endif
  }

  private enum SetupBanner {
    case micDenied
    case keyboardMissing
    case fullAccessMissing
    case noModel
    case modelRemovedByUpdate
    case freeDictationUsedUp
    case newName

    var title: LocalizedStringKey {
      switch self {
      case .micDenied: "No Microphone Access"
      case .keyboardMissing: "Keyboard Not Added"
      case .fullAccessMissing: "Full Access Required"
      case .noModel: "No Model Installed"
      case .modelRemovedByUpdate: "Model Update Required"
      case .freeDictationUsedUp: "Free Dictation Used Up"
      case .newName: "We’re Now AltCanto Board"
      }
    }

    var subtitle: LocalizedStringKey {
      switch self {
      case .micDenied: "Enable microphone access so AltCanto Board can hear you. Your audio never leaves your device."
      case .keyboardMissing: "AltCanto Board needs to be added as a keyboard to use voice dictation in any app."
      case .fullAccessMissing: "AltCanto Board needs Full Access to hear your voice from the keyboard."
      case .noModel: "Download a speech recognition model to start using voice input."
      case .modelRemovedByUpdate: "Parakeet v3 has been updated and needs to be downloaded again."
      case .freeDictationUsedUp: "Support AltCanto Board with a one-time purchase to keep dictating."
      case .newName: "Nothing else changes. In your keyboard list, look for AltCanto Board."
      }
    }
  }

  private static let defaultLanguage = AppLanguageConfig.fallback

  private static var isSpeechModelDownloading: Bool {
    ModelVariant.allCases.contains {
      BackgroundDownloadManager.shared.hasActiveDownload(variantRawValue: $0.rawValue, downloadType: .stt)
    }
  }

  @EnvironmentObject private var permissionService: PermissionService
  @EnvironmentObject private var pipTutorialService: PiPTutorialService
  @AppStorage(SharedKey.appLanguage) private var appLanguage = defaultLanguage
  @AppStorage(SharedKey.entitlementStatus, store: UserDefaults(suiteName: AppGroup.identifier))
  private var entitlementStatus = EntitlementStatus.unknown
  @AppStorage(SharedKey.freeWordsUsed, store: UserDefaults(suiteName: AppGroup.identifier))
  private var freeWordsUsed = 0
  @Environment(\.scenePhase) private var scenePhase
  @Environment(\.locale) private var locale
  @SceneStorage("selectedTab") private var selectedTab = TabID.history.rawValue
  @State private var historyPath = NavigationPath()
  @State private var conversationPath = NavigationPath()
  @State private var translationPath = NavigationPath()
  @State private var meetingsPath = NavigationPath()
  @State private var settingsPath = NavigationPath()
  @State private var activeBanner: SetupBanner?
  @State private var settingsStackID = UUID()
  @State private var isPurchaseScreenPresented = false

  private var isDictationLocked: Bool {
    StoreBuild.isEnabled
      && DictationAllowance(status: self.entitlementStatus, wordsUsed: self.freeWordsUsed).isExhausted
  }

  private var tabsWithHandlers: some View {
    Group {
      if #available(iOS 26.0, *) {
        self.systemTabs.tabBarMinimizeBehavior(.never)
      } else if #available(iOS 18.0, *) {
        self.systemTabs
      } else {
        self.legacyTabs
      }
    }
    .onOpenURL { url in
      self.handleTabDeepLink(url)
    }
    .onReceive(NotificationCenter.default.publisher(for: .dictationFailedNoModel)) { _ in
      guard !self.isBehindOnboarding else { return }
      self.selectedTab = TabID.settings.rawValue
      self.activeBanner = .noModel
    }
    .onReceive(NotificationCenter.default.publisher(for: .dictationFailedNoMic)) { _ in
      guard !self.isBehindOnboarding else { return }
      self.resetSettingsStackIfIdle()
      self.selectedTab = TabID.history.rawValue
      self.activeBanner = .micDenied
    }
    .onReceive(self.permissionService.objectWillChange.receive(on: RunLoop.main)) { _ in
      self.recheckActiveBanner()
    }
  }

  @available(iOS 18.0, *)
  private var systemTabs: some View {
    TabView(selection: self.$selectedTab) {
      Tab("History", systemImage: "waveform", value: TabID.history.rawValue) {
        NavigationStack(path: self.$historyPath) {
          HistoryListView()
        }
      }

      Tab("Conversation", systemImage: "bubble.left.and.bubble.right", value: TabID.conversation.rawValue) {
        NavigationStack(path: self.$conversationPath) {
          ConversationView()
        }
      }
      .badge("Beta")

      Tab(LiveTextTranslationStrings.text("Translation", locale: self.locale), systemImage: "translate", value: TabID.translation.rawValue) {
        NavigationStack(path: self.$translationPath) {
          LiveTextTranslationView()
        }
      }

      Tab("Meetings", systemImage: "person.3", value: TabID.meetings.rawValue) {
        NavigationStack(path: self.$meetingsPath) {
          MeetingRecordsView()
        }
      }

      Tab("Settings", systemImage: "gearshape", value: TabID.settings.rawValue) {
        NavigationStack(path: self.$settingsPath) {
          SettingsView()
            .navigationDestination(for: SettingsRoute.self) { route in
              switch route {
              case .speechModels: ModelsView()
              #if !APPSTORE
              case .fieldDiagnostics: DiagnosticsView(openFieldCapture: true)
              #endif
              }
            }
        }
        .id(self.settingsStackID)
      }
    }
  }

  private var legacyTabs: some View {
    TabView(selection: self.$selectedTab) {
      NavigationStack(path: self.$historyPath) {
        HistoryListView()
      }
      .tabItem {
        Label("History", systemImage: "waveform")
      }
      .tag(TabID.history.rawValue)

      NavigationStack(path: self.$conversationPath) {
        ConversationView()
      }
      .tabItem {
        Label("Conversation", systemImage: "bubble.left.and.bubble.right")
      }
      .badge("Beta")
      .tag(TabID.conversation.rawValue)

      NavigationStack(path: self.$translationPath) {
        LiveTextTranslationView()
      }
      .tabItem {
        Label(LiveTextTranslationStrings.text("Translation", locale: self.locale), systemImage: "translate")
      }
      .tag(TabID.translation.rawValue)

      NavigationStack(path: self.$meetingsPath) {
        MeetingRecordsView()
      }
      .tabItem {
        Label("Meetings", systemImage: "person.3")
      }
      .tag(TabID.meetings.rawValue)

      NavigationStack(path: self.$settingsPath) {
        SettingsView()
          .navigationDestination(for: SettingsRoute.self) { route in
            switch route {
            case .speechModels: ModelsView()
            #if !APPSTORE
            case .fieldDiagnostics: DiagnosticsView(openFieldCapture: true)
            #endif
            }
          }
      }
      .id(self.settingsStackID)
      .tabItem {
        Label("Settings", systemImage: "gearshape")
      }
      .tag(TabID.settings.rawValue)
    }
  }

  private static func initialBanner() -> SetupBanner? {
    let settings = SharedSettings()
    let checklist = SetupChecklist(
      microphoneGranted: settings.isMicrophoneAuthorized,
      keyboardAdded: PermissionService.isKeyboardAddedSync(),
      fullAccessGranted: PermissionService.hasFullAccessSync(),
      hasUsableModel: settings.hasUsableModel,
    )
    return Self.banner(for: checklist, isDictationLocked: settings.isDictationLocked)
  }

  private static func banner(for checklist: SetupChecklist, isDictationLocked: Bool) -> SetupBanner? {
    guard UserDefaults.standard.bool(forKey: SharedKey.hasCompletedOnboarding) else { return nil }
    if NewNameNotice().isDue { return .newName }
    let postponed = OnboardingRecordStore().load().postponedSteps
    if !checklist.microphoneGranted, !postponed.contains(.microphone) { return .micDenied }
    if !checklist.keyboardAdded, !postponed.contains(.keyboard) { return .keyboardMissing }
    if !checklist.fullAccessGranted, !postponed.contains(.keyboard) { return .fullAccessMissing }
    if !checklist.hasUsableModel, !postponed.contains(.languages), !Self.isSpeechModelDownloading {
      return SharedSettings().parakeetV3NeedsRedownload ? .modelRemovedByUpdate : .noModel
    }
    return isDictationLocked ? .freeDictationUsedUp : nil
  }

  private static func tutorialVideoForBanner(_ banner: SetupBanner) -> TutorialVideo? {
    switch banner {
    case .micDenied: .microphone
    case .keyboardMissing: .addKeyboard
    case .fullAccessMissing: .fullAccess
    case .noModel, .modelRemovedByUpdate, .freeDictationUsedUp, .newName: nil
    }
  }

  private func recheckActiveBanner() {
    guard self.activeBanner != nil else { return }
    self.activeBanner = self.recheckBanner()
  }

  private func recheckBanner() -> SetupBanner? {
    let checklist = SetupChecklist(permissions: self.permissionService, hasUsableModel: SharedSettings().hasUsableModel)
    return Self.banner(for: checklist, isDictationLocked: self.isDictationLocked)
  }

  private func bannerView(for banner: SetupBanner) -> SetupBannerView {
    SetupBannerView(
      title: banner.title,
      subtitle: banner.subtitle,
      actions: self.bannerActions(for: banner),
      tutorial: self.tutorialView(for: banner),
    )
  }

  private func bannerActions(for banner: SetupBanner) -> [SetupBannerAction] {
    switch banner {
    case .noModel, .modelRemovedByUpdate:
      [
        SetupBannerAction(title: "Open Models", style: .primary) {
          self.activeBanner = nil
          self.openSpeechModels()
        }
      ]

    case .freeDictationUsedUp:
      [
        SetupBannerAction(title: "Get Full Version", style: .primary) {
          self.isPurchaseScreenPresented = true
        },
        SetupBannerAction(title: "Not Now", style: .secondary) {
          self.activeBanner = nil
        },
      ]

    case .newName:
      [
        SetupBannerAction(title: "Continue", style: .primary) {
          NewNameNotice().markDone()
          self.activeBanner = self.recheckBanner()
        }
      ]

    case .micDenied, .keyboardMissing, .fullAccessMissing:
      [
        SetupBannerAction(title: "Open Settings", style: .primary) {
          self.activeBanner = nil
          if let video = Self.tutorialVideoForBanner(banner) {
            self.pipTutorialService.playTutorial(video, language: self.appLanguage, thenOpenSettings: true)
          } else {
            self.openSystemSettings()
          }
        }
      ]
    }
  }

  private func tutorialView(for banner: SetupBanner) -> AnyView? {
    switch banner {
    case .micDenied:
      AnyView(MicrophoneTutorialView())
    case .keyboardMissing:
      AnyView(FullAccessTutorialView(includeFullAccessRow: false))
    case .fullAccessMissing:
      AnyView(FullAccessTutorialView())
    case .noModel, .modelRemovedByUpdate, .freeDictationUsedUp, .newName:
      nil
    }
  }

  private func openSpeechModels() {
    self.settingsPath = NavigationPath()
    self.selectedTab = TabID.settings.rawValue
    self.settingsPath.append(SettingsRoute.speechModels)
  }

  private func openSystemSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) {
      UIApplication.shared.open(url)
    }
  }

  private func resetSettingsStackIfIdle() {
    guard self.scenePhase != .active || self.selectedTab != TabID.settings.rawValue else { return }
    self.settingsStackID = UUID()
    self.settingsPath = NavigationPath()
  }

  private func handleTabDeepLink(_ url: URL) {
    guard url.scheme == DeepLink.scheme, !self.isBehindOnboarding else { return }
    switch url.host {
    case DeepLink.settingsHost:
      self.resetSettingsStackIfIdle()
      self.selectedTab = TabID.settings.rawValue

    #if !APPSTORE
    case DeepLink.fieldDiagnosticsHost:
      self.settingsPath = NavigationPath()
      self.selectedTab = TabID.settings.rawValue
      self.settingsPath.append(SettingsRoute.fieldDiagnostics)
    #endif

    case DeepLink.modelsHost:
      self.activeBanner = nil
      self.openSpeechModels()

    case DeepLink.setupMicHost:
      self.activeBanner = nil

    case DeepLink.unlockHost:
      if self.isDictationLocked { self.isPurchaseScreenPresented = true }

    default:
      break
    }
  }
}
