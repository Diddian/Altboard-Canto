import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Discovery is advisory. Only a built-in, hash-pinned model ID can cross into
/// the download service; a publisher's new revision cannot change that ID.
enum LLMModelDiscovery {
  enum Publisher: String, CaseIterable, Identifiable, Sendable {
    case qwen = "Qwen"
    case liquid = "LiquidAI"
    var id: String { rawValue }
  }

  struct Candidate: Decodable, Identifiable, Equatable, Sendable {
    let id: String
    let sha: String?
    let pipeline_tag: String?
    let `private`: Bool?
    let gated: Gate?
    struct Sibling: Decodable, Equatable, Sendable { let rfilename: String }
    let siblings: [Sibling]?

    enum Gate: Decodable, Equatable, Sendable {
      case open, restricted
      init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        self = (try? c.decode(Bool.self)) == false ? .open : .restricted
      }
    }

    var hasGGUF: Bool { siblings?.contains { $0.rfilename.hasSuffix(".gguf") } == true }

    func belongs(to publisher: Publisher) -> Bool {
      let parts = id.split(separator: "/")
      return parts.count == 2 && parts.first.map(String.init) == publisher.rawValue &&
        pipeline_tag == "text-generation" && self.private == false && gated == .open &&
        id.utf8.count <= 160
    }

    /// The resolved publisher revision and expected GGUF path must match an
    /// immutable entry compiled into this app. Never construct a download URL
    /// from a discovery response or offer an unvalidated architecture.
    var verifiedVariant: LLMModelVariant? {
      guard let sha, sha.count == 40, sha.allSatisfy(\.isHexDigit), hasGGUF else { return nil }
      return LLMModelVariant.allCases.first { variant in
        guard let entry = HereticModelCatalog.entry(for: variant),
              entry.isValidatedDownloadMetadata, entry.isLoadableByThisBuild,
              entry.url.host == "huggingface.co",
              siblings?.contains(where: { $0.rfilename == variant.ggufFileName }) == true
        else { return false }
        let expected = "/\(id)/resolve/\(sha)/\(variant.ggufFileName)"
        return entry.url.path == expected
      }
    }

    var hasChangedPinnedRevision: Bool {
      LLMModelVariant.allCases.contains { variant in
        guard let entry = HereticModelCatalog.entry(for: variant) else { return false }
        return entry.url.path.hasPrefix("/" + id + "/resolve/") && verifiedVariant == nil
      }
    }
  }

  struct PublisherSnapshot: Equatable, Sendable {
    let publisher: Publisher
    let checkedAt: Date
    let candidates: [Candidate]
  }

  static func candidates(from data: Data, publisher: Publisher) throws -> [Candidate] {
    guard data.count <= 2_000_000 else { throw URLError(.dataLengthExceedsMaximum) }
    var seen = Set<String>()
    return Array(try JSONDecoder().decode([Candidate].self, from: data)
      .filter { $0.belongs(to: publisher) && seen.insert($0.id).inserted }.prefix(20))
  }

  static func fetch(_ publisher: Publisher, session: URLSession? = nil) async throws -> PublisherSnapshot {
    var components = URLComponents(string: "https://huggingface.co/api/models")!
    components.queryItems = [
      .init(name: "author", value: publisher.rawValue),
      .init(name: "pipeline_tag", value: "text-generation"),
      .init(name: "sort", value: "lastModified"),
      .init(name: "direction", value: "-1"),
      .init(name: "limit", value: "20"),
      .init(name: "full", value: "true"),
    ]
    guard let url = components.url else { throw URLError(.badURL) }
    var request = URLRequest(url: url, timeoutInterval: 15)
    request.cachePolicy = .reloadIgnoringLocalCacheData
    // No typed content, locale, user account, install information or cookies.
    let config = URLSessionConfiguration.ephemeral
    config.httpShouldSetCookies = false
    config.urlCredentialStorage = nil
    config.timeoutIntervalForRequest = 15
    config.timeoutIntervalForResource = 25
    let client = session ?? URLSession(configuration: config)
    defer { if session == nil { client.finishTasksAndInvalidate() } }
    let (data, response) = try await client.data(for: request)
    guard let http = response as? HTTPURLResponse, http.statusCode == 200,
          http.url?.host == "huggingface.co" else { throw URLError(.badServerResponse) }
    try Task.checkCancellation()
    return PublisherSnapshot(publisher: publisher, checkedAt: Date(),
        candidates: try candidates(from: data, publisher: publisher))
  }
}
