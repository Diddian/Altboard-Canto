import FluidAudio

import SwiftUI
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate, @unchecked Sendable {

  @MainActor static var lastSourceApplication: String?

  @MainActor static var pendingPreShowHint = false

  static let deepLinkNotification = Notification.Name("app.sayboard.sceneDeepLink")

  static let preShowHintNotification = Notification.Name("app.sayboard.preShowHostReturnHint")

  func application(
    _: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void,
  ) {
    if BackgroundDownloadManager.ownsSession(identifier: identifier) {
      BackgroundDownloadManager.shared.storeSystemCompletionHandler(
        completionHandler,
        forSession: identifier,
      )
    }
  }

  func application(
    _: UIApplication,
    configurationForConnecting connectingSceneSession: UISceneSession,
    options: UIScene.ConnectionOptions,
  ) -> UISceneConfiguration {
    DiagnosticLog.write(
      "app: launched on \(ProcessInfo.processInfo.operatingSystemVersionString), "
        + "backgroundANEBlocked=\(OperatingSystem.isBackgroundNeuralEngineBlocked), "
        + "physicalMemory=\(ProcessInfo.processInfo.physicalMemory / 1_000_000)MB"
    )
    for ctx in options.urlContexts {
      let source = ctx.options.sourceApplication
      if let source, !source.isEmpty {
        Self.lastSourceApplication = source
      }
    }
    let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
    config.delegateClass = SceneDelegate.self
    return config
  }
}

@MainActor
final class SceneDelegate: NSObject, UIWindowSceneDelegate {

  func scene(_: UIScene, willConnectTo _: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
    for ctx in connectionOptions.urlContexts {
      let source = ctx.options.sourceApplication
      if let source, !source.isEmpty {
        AppDelegate.lastSourceApplication = source
      }
      let url = ctx.url
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        NotificationCenter.default.post(name: AppDelegate.deepLinkNotification, object: url)
      }
    }
  }

  func scene(_: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    for ctx in URLContexts {
      let source = ctx.options.sourceApplication
      let url = ctx.url
      if let source, !source.isEmpty {
        AppDelegate.lastSourceApplication = source
      }
      NotificationCenter.default.post(name: AppDelegate.deepLinkNotification, object: url)
    }
  }

  func sceneWillEnterForeground(_: UIScene) {
    let settings = SharedSettings()
    guard settings.isKeyboardRequestRecent() else { return }
    AppDelegate.pendingPreShowHint = true
    NotificationCenter.default.post(name: AppDelegate.preShowHintNotification, object: nil)
  }
}

private enum DeepLinkValidator {
  @MainActor
  static func isFromKeyboard() -> Bool {
    let settings = SharedSettings()
    if let source = AppDelegate.lastSourceApplication, source == "app.sayboard.keyboard" {
      _ = settings.consumeKeyboardRequestIfRecent()
      return true
    }
    return settings.consumeKeyboardRequestIfRecent()
  }
}

@MainActor
private final class UnobservedOwner<Object: AnyObject>: ObservableObject {

  init(_ object: Object) {
    self.object = object
  }

  let object: Object

}

private struct ModelSelectionObserver: ViewModifier {
  @ObservedObject var downloadService: ModelDownloadService

  let onSelectedVariantChange: (_ oldVariant: ModelVariant, _ newVariant: ModelVariant) -> Void
  let onDownloadedVariantsChange: () -> Void

  func body(content: Content) -> some View {
    content
      .onChange(of: self.downloadService.selectedVariant) { oldVariant, newVariant in
        self.onSelectedVariantChange(oldVariant, newVariant)
      }
      .onChange(of: self.downloadService.downloadedVariants) {
        self.onDownloadedVariantsChange()
      }
  }
}

@MainActor
private final class AppServices {
  let speechService = SpeechRecognitionService()
  let playerService = AudioPlayerService()
  let downloadService = ModelDownloadService()
  let permissionService = PermissionService()
  let llmDownloadService = LLMDownloadService()
  let llmCoordinator = LLMProcessingCoordinator()
  let pipTutorialService = PiPTutorialService()
}

@main
struct SayboardApp: App {

  init() {
    FeatureDiagnostics.record(.appStartup, .started)
    ModelHub.offlineMode = true
    HostApplicationMonitor.start()
    ParakeetV3JointMigration.runIfNeeded()
    Self.configureDefaultLanguageIfNeeded()
    let settings = SharedSettings()
    settings.synchronize()
    let preserveColdRequest = DictationRequestPolicy.shouldPreserveColdStartRequest(
      token: settings.dictationSessionToken,
      isRecentKeyboardRequest: settings.isKeyboardRequestRecent(),
      cancelled: settings.dictationCancellationRequested
    )
    let preservedToken = preserveColdRequest ? settings.dictationSessionToken : nil
    settings.isSessionActive = false
    settings.isRecording = false
    settings.isModelLoading = false
    settings.isLLMProcessing = false
    if !preserveColdRequest {
      settings.dictationSessionToken = nil
      settings.dictationDestinationEpoch = nil
      settings.dictationDestinationFingerprint = nil
      settings.dictationOriginProcessMarker = nil
    } else {
      FeatureDiagnostics.record(.bridge, .queued,
        operationID: preservedToken, phase: .accepted)
    }
    settings.onboardingPracticeProcessID = nil
    settings.mainAppHeartbeat = CFAbsoluteTimeGetCurrent()
    HistoryStore.shared.applyRetentionPolicy()
    ModelStorageManager.ensurePersistentCoreMLCache()
    #if APPSTORE
    PurchaseService.shared.start()
    #endif
    Self.markOnboardingCompleteForEstablishedInstall()
    NewNameNotice().settleAtLaunch()
    FeatureDiagnostics.record(.appStartup, .completed)
  }

  @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

  var body: some Scene {
    WindowGroup {
      SayboardRootView(services: self.services.object)
    }
  }

  @StateObject private var services = UnobservedOwner(AppServices())

  private static func markOnboardingCompleteForEstablishedInstall() {
    guard !UserDefaults.standard.bool(forKey: SharedKey.hasCompletedOnboarding) else { return }
    let hasRecord = UserDefaults.standard.data(forKey: SharedKey.onboardingRecord) != nil
    let hasModel = ModelVariant.allCases.contains(where: ModelStorageManager.isDownloaded)
    let hasHistory = !((try? HistoryStore.shared.readRecords()) ?? []).isEmpty
    guard
      OnboardingGate.marksCompleteForEstablishedInstall(
        hasRecord: hasRecord,
        hasModel: hasModel,
        hasHistory: hasHistory,
      )
    else {
      return
    }
    UserDefaults.standard.set(true, forKey: SharedKey.hasCompletedOnboarding)
  }

  private static func configureDefaultLanguageIfNeeded() {
    let defaults = UserDefaults.standard
    if let current = defaults.string(forKey: SharedKey.appLanguage) {
      let migrated = AppLanguageConfig.migratedStoredLanguage(current)
      if migrated != current { defaults.set(migrated, forKey: SharedKey.appLanguage) }
      return
    }
    defaults.set(
      AppLanguageConfig.resolveLanguage(from: Locale.preferredLanguages),
      forKey: SharedKey.appLanguage,
    )
  }
}

private struct SayboardRootView: View {

  init(services: AppServices) {
    self.services = services
    self._speechService = ObservedObject(wrappedValue: services.speechService)
    self._playerService = ObservedObject(wrappedValue: services.playerService)
    self._permissionService = ObservedObject(wrappedValue: services.permissionService)
    self._llmCoordinator = ObservedObject(wrappedValue: services.llmCoordinator)
    self._pipTutorialService = ObservedObject(wrappedValue: services.pipTutorialService)
    let settings = SharedSettings()
    let preShowHint = settings.isKeyboardRequestRecent()
    self._showsHostReturnHint = State(initialValue: preShowHint)
    self._isOnboardingPresented = State(initialValue: Self.shouldPresentOnboarding)
  }

  var body: some View {
    self.rootView
      .onReceive(NotificationCenter.default.publisher(for: .appLanguageChangeRequested)) { notification in
        self.handleLanguageChange(notification)
      }
  }

  private static let defaultLanguage = AppLanguageConfig.fallback
  private static let overlayFadeDuration = 0.15
  private static let languageApplyDelay = 0.2
  private static let overlayDismissDelay = 0.15
  private static let dismissToBackgroundDelay = 0.05
  private static let onboardingFadeDuration = 0.35

  private static let hostResolveTimeout = 2.5
  private static let hostResolvePollInterval = 50

  private static var shouldPresentOnboarding: Bool {
    !UserDefaults.standard.bool(forKey: SharedKey.hasCompletedOnboarding)
  }

  @ObservedObject private var speechService: SpeechRecognitionService
  @ObservedObject private var playerService: AudioPlayerService
  @ObservedObject private var permissionService: PermissionService
  @ObservedObject private var llmCoordinator: LLMProcessingCoordinator
  @ObservedObject private var pipTutorialService: PiPTutorialService
  @AppStorage(SharedKey.appLanguage) private var appLanguage = defaultLanguage
  @Environment(\.scenePhase) private var scenePhase
  @State private var isChangingLanguage = false
  @State private var pendingPiPTutorial: TutorialVideo?
  @State private var showsHostReturnHint = false
  @State private var hostActivationFailed = false
  @State private var lastHostReturnToken: String?
  @State private var isOnboardingPresented = false

  private let services: AppServices

  private var downloadService: ModelDownloadService {
    self.services.downloadService
  }

  private var llmDownloadService: LLMDownloadService {
    self.services.llmDownloadService
  }

  private var rootView: some View {
    ZStack {
      self.mainTabContent
      self.onboardingLayer
      self.hostReturnHintOverlay
      self.languageChangeOverlay
    }
    .environmentObject(self.speechService)
    .environmentObject(self.playerService)
    .environmentObject(self.downloadService)
    .environmentObject(self.permissionService)
    .environmentObject(self.llmDownloadService)
    .environmentObject(self.llmCoordinator)
    .environmentObject(self.pipTutorialService)
    .environment(\.locale, Locale(identifier: self.appLanguage == "no" ? "nb" : self.appLanguage))
  }

  @ViewBuilder
  private var onboardingLayer: some View {
    if self.isOnboardingPresented {
      OnboardingView { self.finishOnboarding() }
        .accessibilityAddTraits(.isModal)
        .transition(.opacity)
    }
  }

  private var mainTabContent: some View {
    MainTabView(isBehindOnboarding: self.isOnboardingPresented)
      .id(self.appLanguage)
      .accessibilityHidden(self.isOnboardingPresented)
      .onReceive(NotificationCenter.default.publisher(for: AppDelegate.deepLinkNotification)) { notification in
        if let url = notification.object as? URL { self.handleDeepLink(url) }
      }
      .onOpenURL { self.handleDeepLink($0) }
      .onAppear { self.handleAppear() }
      .onChange(of: self.scenePhase) { _, newPhase in self.handleScenePhaseChange(newPhase) }
      .modifier(ModelSelectionObserver(
        downloadService: self.downloadService,
        onSelectedVariantChange: { oldVariant, newVariant in
          guard oldVariant != newVariant else { return }
          Task { await self.handleSelectedVariantChange(oldVariant: oldVariant, newVariant: newVariant) }
        },
        onDownloadedVariantsChange: { self.handleVariantStatesChange() },
      ))
      .onChange(of: self.speechService.isRecording) { _, isRecording in
        if !isRecording { self.showsHostReturnHint = false }
      }
      .onReceive(NotificationCenter.default.publisher(for: AppDelegate.preShowHintNotification)) { _ in
        MainActor.assumeIsolated {
          let pending = AppDelegate.pendingPreShowHint
          AppDelegate.pendingPreShowHint = false
          if pending || SharedSettings().isKeyboardRequestRecent() {
            self.showsHostReturnHint = true
          }
        }
      }
  }

  @ViewBuilder
  private var hostReturnHintOverlay: some View {
    if self.showsHostReturnHint {
      HostReturnHintOverlay(
        isRecording: self.speechService.isRecording,
        activationFailed: self.hostActivationFailed
      ) { self.showsHostReturnHint = false }
        .transition(.asymmetric(insertion: .identity, removal: .opacity))
    }
  }

  private var languageChangeOverlay: some View {
    Group {
      Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
      ProgressView().controlSize(.large)
    }
    .opacity(self.isChangingLanguage ? 1 : 0)
    .animation(self.isChangingLanguage ? nil : .easeOut(duration: Self.overlayFadeDuration), value: self.isChangingLanguage)
    .allowsHitTesting(self.isChangingLanguage)
  }

  private func handleAppear() {
    BackgroundDownloadManager.shared.restoreSession()
    self.applyGlobalAnimationSpeed()
    self.downloadService.verifyExistingModels()
    self.downloadService.checkForInterruptedDownloadOnLaunch()
    self.permissionService.refreshAll()
    OnboardingRecordStore().forgetFinishedPostponements(
      SetupChecklist(permissions: self.permissionService, hasUsableModel: SharedSettings().hasUsableModel)
    )
    self.speechService.downloadService = self.downloadService
    self.downloadService.modelLoader = self.speechService

    self.llmDownloadService.verifyExistingModels()
    self.llmDownloadService.checkForInterruptedDownloadOnLaunch()
    self.llmCoordinator.speechService = self.speechService
    self.speechService.llmCoordinator = self.llmCoordinator
    self.llmCoordinator.downloadService = self.llmDownloadService
    self.llmCoordinator.setupObservers()

    let settings = SharedSettings()
    if settings.isLLMProcessing && !self.llmCoordinator.isProcessing {
      settings.isLLMProcessing = false
    }
  }

  private func handleScenePhaseChange(_ phase: ScenePhase) {
    self.speechService.session.setHostForeground(phase != .background)
    if phase == .background {
      self.showsHostReturnHint = false
    }
    if phase == .active {
      if let tutorial = self.pendingPiPTutorial {
        self.pendingPiPTutorial = nil
        self.pipTutorialService.playTutorial(tutorial, language: self.appLanguage, thenOpenSettings: true)
      } else {
        self.pipTutorialService.stopTutorial()
      }
      self.permissionService.refreshAll()
      OnboardingRecordStore().forgetFinishedPostponements(
        SetupChecklist(permissions: self.permissionService, hasUsableModel: SharedSettings().hasUsableModel)
      )
      BackgroundDownloadManager.shared.restoreSession()
      self.downloadService.resumeInterruptedDownloadIfNeeded()
      self.llmDownloadService.resumeInterruptedDownloadIfNeeded()

      if self.permissionService.microphoneState == .denied, self.speechService.isRecording {
        Task { await self.speechService.stopRecording() }
      }
    }
  }

  private func handleSelectedVariantChange(oldVariant: ModelVariant, newVariant: ModelVariant) async {
    guard self.downloadService.selectedVariant == newVariant else { return }
    if self.speechService.isRecording {
      await self.speechService.stopRecording()
    }

    guard self.downloadService.selectedVariant == newVariant else { return }
    guard self.downloadService.isDownloaded(newVariant) else {
      await self.speechService.deactivateCompletely()
      return
    }

    let folderURL = self.downloadService.modelFolderURL(for: newVariant)
    let ready = await self.speechService.reloadModel(variant: newVariant, folderURL: folderURL)
    guard self.downloadService.selectedVariant == newVariant else { return }
    if !ready {
      self.downloadService.restoreSelectionAfterFailedLoad(attempted: newVariant, previous: oldVariant)
    }
  }

  private func handleVariantStatesChange() {
    let selected = self.downloadService.selectedVariant
    if !self.downloadService.isDownloaded(selected), self.speechService.activeLoadState == .loaded {
      Task { await self.speechService.deactivateCompletely() }
    }
  }

  private func handleLanguageChange(_ notification: NotificationCenter.Publisher.Output) {
    guard
      let newLang = notification.object as? String,
      newLang != appLanguage
    else { return }

    self.isChangingLanguage = true

    DispatchQueue.main.asyncAfter(deadline: .now() + Self.languageApplyDelay) {
      self.appLanguage = newLang

      DispatchQueue.main.asyncAfter(deadline: .now() + Self.overlayDismissDelay) {
        self.isChangingLanguage = false
      }
    }
  }

  private func applyGlobalAnimationSpeed() {
    guard
      let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
      let window = windowScene.windows.first
    else { return }
    window.layer.speed = AnimationSpeed.globalMultiplier
  }

  private func handleDeepLink(_ url: URL) {
    guard url.scheme == DeepLink.scheme else {
      return
    }

    switch url.host {
    case DeepLink.dictateHost:
      let settings = SharedSettings()
      settings.synchronize()
      guard let token = URLComponents(url: url, resolvingAgainstBaseURL: false)?
              .queryItems?.first(where: { $0.name == "request" })?.value,
            DictationRequestPolicy.isCurrent(started: token,
              current: settings.dictationSessionToken,
              cancelled: settings.dictationCancellationRequested),
            TranscriptionBridge.cancellationToken() != token,
            settings.consumeKeyboardRequestIfRecent() else { return }
      self.handleDictateDeepLink()

    case DeepLink.stopHost:
      guard DeepLinkValidator.isFromKeyboard() else {
        return
      }
      Task { await self.speechService.stopRecording() }

    case DeepLink.settingsHost, DeepLink.unlockHost:
      break

    case DeepLink.modelsHost:
      self.activateSessionIfNeeded()

    case DeepLink.setupMicHost:
      if self.scenePhase == .active {
        self.pipTutorialService.playTutorial(.microphone, language: self.appLanguage, thenOpenSettings: true)
      } else {
        self.pendingPiPTutorial = .microphone
      }

    default:
      break
    }
  }

  private func startSessionIfNeeded() -> Bool {
    guard !self.speechService.session.isSessionActive else { return true }
    do {
      try self.speechService.session.startSession()
      return true
    } catch {
      NotificationCenter.default.post(name: .dictationFailedNoModel, object: nil)
      return false
    }
  }

  private func activateSessionIfNeeded() {
    guard !self.speechService.session.isSessionActive else { return }
    guard self.downloadService.hasUsableModel else { return }
    do {
      try self.speechService.session.startSession()
    } catch { }
  }

  private func handleDictateDeepLink() {
    let staysInApp = OnboardingTextEntry.isVisible
    if !staysInApp {
      self.showsHostReturnHint = true
      self.hostActivationFailed = false
    }

    if self.speechService.isRecording {
      DictationBreadcrumb.record("host: recording already active; returning to host")
      if !staysInApp { self.returnToHostWhenResolved() }
      return
    }
    guard !self.speechService.isStopping else { return }

    let settings = SharedSettings()
    self.speechService.downloadService = self.downloadService
    self.speechService.llmCoordinator = self.llmCoordinator
    self.llmCoordinator.speechService = self.speechService
    self.llmCoordinator.downloadService = self.llmDownloadService

    settings.synchronize()
    let requestToken = settings.dictationSessionToken
    guard self.tryStartDictation() else {
      self.hostActivationFailed = true
      settings.synchronize()
      // The service may already have published and retired this request.
      // Do not replace its receipt or clear a newer keyboard request.
      if settings.dictationSessionToken == requestToken {
        settings.setLastDictationOutcome(.activationFailed, for: requestToken)
        settings.dictationSessionToken = nil
        settings.synchronize()
      }
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.dictationStopped)
      DictationBreadcrumb.record("host: microphone activation failed")
      return
    }

    if !staysInApp { self.returnToHostWhenResolved() }
    if self.downloadService.selectedVariant.engine != .qwen3 {
      Task { await self.loadModelInBackgroundIfNeeded() }
    }
  }

  private func returnToHostWhenResolved() {
    let token = SharedSettings().dictationSessionToken
    guard let token, token != self.lastHostReturnToken else { return }
    self.lastHostReturnToken = token
    Task { @MainActor in
      let deadline = Date().addingTimeInterval(Self.hostResolveTimeout)
      while SharedSettings().hostBundleId == nil, Date() < deadline {
        try? await Task.sleep(for: .milliseconds(Self.hostResolvePollInterval))
      }
      guard let host = SharedSettings().hostBundleId else {
        DictationBreadcrumb.record("host: no resolved host; manual return shown")
        self.showsHostReturnHint = true
        return
      }
      try? await Task.sleep(for: .seconds(Self.dismissToBackgroundDelay))
      let settings = SharedSettings()
      settings.synchronize()
      guard self.speechService.activeDictationToken == token,
            !settings.dictationCancellationRequested,
            TranscriptionBridge.cancellationToken() != token else { return }
      let opened = HostAppOpener.open(bundleId: host)
      DictationBreadcrumb.record("host: requested return to \(host), dispatched=\(opened)")
      self.showsHostReturnHint = true
    }
  }

  private func tryStartDictation() -> Bool {
    let isRec = self.speechService.isRecording

    guard !isRec else { return false }

    guard !SharedSettings().isDictationLocked else {
      NotificationCenter.default.post(name: .purchaseScreenRequested, object: nil)
      return false
    }

    self.permissionService.refreshMicrophoneState()
    guard self.permissionService.microphoneState == .granted else {
      NotificationCenter.default.post(name: .dictationFailedNoMic, object: nil)
      return false
    }
    self.downloadService.verifyExistingModels()
    guard self.downloadService.hasUsableModel else {
      NotificationCenter.default.post(name: .dictationFailedNoModel, object: nil)
      return false
    }
    guard self.startSessionIfNeeded() else { return false }

    self.speechService.startCapture()
    guard self.speechService.isRecording else {
      return false
    }
    return true
  }

  private func loadModelInBackgroundIfNeeded() async {
    let _ = self.speechService.isRecording

    guard self.speechService.activeLoadState != .loaded else {
      return
    }

    var bgTaskID = UIBackgroundTaskIdentifier.invalid
    bgTaskID = UIApplication.shared.beginBackgroundTask(withName: "ModelLoad") {
      UIApplication.shared.endBackgroundTask(bgTaskID)
      bgTaskID = .invalid
    }
    defer {
      if bgTaskID != .invalid {
        UIApplication.shared.endBackgroundTask(bgTaskID)
      }
    }

    let settings = SharedSettings()
    settings.isModelLoading = true
    defer { settings.isModelLoading = false }

    self.downloadService.verifyExistingModels()
    await self.speechService.loadModelIfAvailable(downloadService: self.downloadService)

    guard self.speechService.activeLoadState == .loaded else {
      TranscriptionBridge.postDarwinNotification(DarwinNotificationName.modelLoadingFailed)
      await self.speechService.stopRecording()
      self.speechService.session.endSession()
      NotificationCenter.default.post(name: .dictationFailedNoModel, object: nil)
      return
    }

    settings.hasPreparedModelOnce = true
  }

  private func finishOnboarding() {
    // Established installs are marked complete before presenting onboarding.
    // Only a genuinely new setup with no saved punctuation choice gets the
    // Cantonese-only default; legacy users keep their current behavior.
    let settings = SharedSettings()
    if !UserDefaults.standard.bool(forKey: SharedKey.hasCompletedOnboarding),
       settings.defaults.object(forKey: SharedKey.voicePunctuationEnabled) == nil,
       settings.defaults.object(forKey: SharedKey.voicePunctuationOverrides) == nil {
      settings.defaults.set(VoicePunctuationPolicy.encodeOverrides(["yue"]),
                            forKey: SharedKey.voicePunctuationOverrides)
      settings.synchronize()
    }
    UserDefaults.standard.set(true, forKey: SharedKey.hasCompletedOnboarding)
    withAnimation(.easeInOut(duration: Self.onboardingFadeDuration)) { self.isOnboardingPresented = false }
  }

  private func returnToHostApp() {
    self.pipTutorialService.stopTutorial()
    let hostId = SharedSettings().hostBundleId
    guard let hostId else {
      return
    }
    let _ = HostAppOpener.open(bundleId: hostId)
  }

}

