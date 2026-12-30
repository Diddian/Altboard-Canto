import Foundation

enum SupportLinks {

  #if APPSTORE
  static let supportAddress = "support@altboard.app"
  #endif

  static var newIssueURL: URL? {
    #if APPSTORE
    var components = URLComponents(string: "https://github.com/Altboard/Altboard/issues/new")
    #else
    var components = URLComponents(string: "https://github.com/Diddian/Altboard-Canto/issues/new")
    #endif
    components?.queryItems = [
      URLQueryItem(name: "title", value: Self.subject),
      URLQueryItem(name: "body", value: Self.body),
    ]
    return components?.url
  }

  #if APPSTORE
  static var supportEmailURL: URL? {
    var components = URLComponents()
    components.scheme = "mailto"
    components.path = Self.supportAddress
    components.queryItems = [
      URLQueryItem(name: "subject", value: Self.subject),
      URLQueryItem(name: "body", value: Self.body),
    ]
    return components.url
  }

  #endif

  static var reportText: String { Self.body }

  private static let subject = "AltCanto Board bug report"

  private static var body: String {
    """
    What happened:


    What you expected:


    ---
    AltCanto Board \(self.appVersion)
    iOS \(self.systemVersion)
    \(self.deviceIdentifier)
    """
  }

  private static var systemVersion: String {
    let version = ProcessInfo.processInfo.operatingSystemVersion
    let base = "\(version.majorVersion).\(version.minorVersion)"
    return version.patchVersion > 0 ? "\(base).\(version.patchVersion)" : base
  }

  private static var appVersion: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
  }

  private static var deviceIdentifier: String {
    if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] {
      return simulated
    }
    var info = utsname()
    uname(&info)
    let bytes = withUnsafeBytes(of: &info.machine) { raw in
      Array(raw.prefix { $0 != 0 })
    }
    return String(bytes: bytes, encoding: .utf8) ?? "unknown"
  }
}
