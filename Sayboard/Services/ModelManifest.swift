
import Foundation

enum ManifestError: LocalizedError {
  case invalidURL
  case networkError(Error)
  case decodingError(Error)
  case httpStatus(Int)

  var errorDescription: String? {
    switch self {
    case .invalidURL:
      "Invalid manifest URL"
    case .networkError(let error):
      "Network error fetching manifest: \(error.localizedDescription)"
    case .decodingError(let error):
      "Failed to decode manifest: \(error.localizedDescription)"
    case .httpStatus(let code):
      "Model manifest server returned HTTP \(code)"
    }
  }
}

struct ModelEntry: Decodable, Sendable {
  let url: URL
  let sha256: String
  let sizeBytes: Int64
  let expandedBytes: Int64?
  let engine: STTEngine

  var peakDiskBytes: Int64 {
    guard let expandedBytes else {
      return Int64(Double(self.sizeBytes) * ModelDiskReserve.unmeasuredSpeechMultiplier)
    }
    return self.sizeBytes + expandedBytes
  }
}

struct LLMModelEntry: Decodable, Sendable {
  let url: URL
  let sha256: String
  let sizeBytes: Int64
  let minLlamaBuild: Int?
  let expandedBytes: Int64?

  var isValidatedDownloadMetadata: Bool {
    self.url.scheme == "https" && self.url.host != nil &&
      self.sha256.count == 64 && self.sha256.allSatisfy(\.isHexDigit) &&
      self.sizeBytes > 0 && self.sizeBytes <= Int64.max / 4 &&
      (self.expandedBytes ?? 0) >= 0 &&
      (self.expandedBytes ?? 0) <= Int64.max / 4
  }

  var isLoadableByThisBuild: Bool {
    guard let minLlamaBuild else { return true }
    return LlamaRuntime.buildNumber >= minLlamaBuild
  }

  var peakDiskBytes: Int64 {
    guard let expandedBytes else {
      return self.sizeBytes * 2
    }
    return self.sizeBytes + expandedBytes
  }
}

struct ModelManifest: Decodable, Sendable {

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.version = try container.decode(Int.self, forKey: .version)
    self.models = try container.decode([String: ModelEntry].self, forKey: .models)
    self.llmModels = try container.decodeIfPresent([String: LLMModelEntry].self, forKey: .llmModels) ?? [:]
  }

  let version: Int
  let models: [String: ModelEntry]
  let llmModels: [String: LLMModelEntry]

  func entry(for variant: ModelVariant) -> ModelEntry? {
    self.models[variant.rawValue]
  }

  func llmEntry(for variant: LLMModelVariant) -> LLMModelEntry? {
    self.llmModels[variant.rawValue]
  }

  private enum CodingKeys: String, CodingKey {
    case version
    case models
    case llmModels
  }
}

enum ManifestFetcher {

  static func fetch() async throws -> ModelManifest {
    guard let url = URL(string: ModelServer.manifestURL) else {
      throw ManifestError.invalidURL
    }

    let data: Data
    do {
      var request = URLRequest(url: url)
      request.cachePolicy = .reloadIgnoringLocalCacheData
      let (responseData, response) = try await URLSession.shared.data(for: request)
      guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
        throw ManifestError.httpStatus((response as? HTTPURLResponse)?.statusCode ?? -1)
      }
      data = responseData
    } catch let error as ManifestError {
      throw error
    } catch {
      throw ManifestError.networkError(error)
    }

    do {
      return try JSONDecoder().decode(ModelManifest.self, from: data)
    } catch {
      throw ManifestError.decodingError(error)
    }
  }
}
