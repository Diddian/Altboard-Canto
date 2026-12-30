import Foundation

@main enum VerifyReconstructedModels {
  static func main() throws {
    var count = 0
    func expect(_ outcome: @autoclosure () -> Bool, _ label: String) {
      precondition(outcome(), label)
      count += 1
      print("PASS \(label)")
    }
    let liquid = [LLMModelVariant.lfm25CompactQAD, .lfm3SmallQAD]
    expect(LlamaRuntime.buildNumber == 11960, "verified runtime dependency")
    for model in liquid {
      let entry = HereticModelCatalog.entry(for: model)!
      expect(entry.isValidatedDownloadMetadata && entry.isLoadableByThisBuild, "vetted metadata \(model.rawValue)")
      expect(entry.url.lastPathComponent == model.ggufFileName, "exact payload filename")
      expect(entry.sha256.count == 64 && entry.sizeBytes > 0, "immutable hash/size")
      expect(model.quality == 0 && model.speed == 0, "no invented measured metrics")
      expect(model.supportedLanguages.contains("de") && !model.supportedLanguages.contains("yue"), "vendor languages distinguish zh from yue")
    }
    expect(liquid[0].supportedLanguages.count == 8 && liquid[1].supportedLanguages.count == 16, "exact publisher language counts")
    expect(HereticModelCatalog.entry(for: liquid[0])!.sizeBytes == 695755488, "LFM2.5 exact publisher size")
    expect(HereticModelCatalog.entry(for: liquid[1])!.sizeBytes == 1049615680, "LFM3 exact publisher size")
    let entry = HereticModelCatalog.entry(for: .lfm3SmallQAD)!
    let rev = entry.url.pathComponents.dropLast().last!
    func metadata(id: String = "LiquidAI/LFM3-1.7B-GGUF", sha: String, gated: Any = false,
                  isPrivate: Bool = false, file: String = LLMModelVariant.lfm3SmallQAD.ggufFileName) throws -> Data {
      try JSONSerialization.data(withJSONObject: [[
        "id": id, "sha": sha, "pipeline_tag": "text-generation", "private": isPrivate,
        "gated": gated, "siblings": [["rfilename": file]]
      ]])
    }
    func rows(_ data: Data) throws -> [LLMModelDiscovery.Candidate] {
      try LLMModelDiscovery.candidates(from: data, publisher: .liquid)
    }
    let pinned = try rows(metadata(sha: rev))
    expect(pinned.first?.verifiedVariant == .lfm3SmallQAD, "exact pinned publisher revision discoverable")
    let changed = try rows(metadata(sha: String(repeating: "a", count: 40)))
    expect(changed.first?.verifiedVariant == nil && changed.first?.hasChangedPinnedRevision == true, "unvalidated changed revision blocked")
    let unknown = try rows(metadata(id: "LiquidAI/Unknown-GGUF", sha: rev))
    expect(unknown.first?.verifiedVariant == nil, "arbitrary architecture blocked")
    let spoof = try rows(metadata(id: "Unexpected/LFM3-1.7B-GGUF", sha: rev))
    expect(spoof.isEmpty, "publisher spoof omitted")
    let gated = try rows(metadata(sha: rev, gated: "manual"))
    expect(gated.isEmpty, "gated model omitted")
    let hidden = try rows(metadata(sha: rev, isPrivate: true))
    expect(hidden.isEmpty, "private model omitted")
    let wrong = try rows(metadata(sha: rev, file: "wrong.gguf"))
    expect(wrong.first?.verifiedVariant == nil, "different file blocked")
    let coverage = ModelLanguageCoverage(requested: ["yue-HK","en-GB","de-DE","zh-hant"])
    expect(coverage.codes == ["yue","en","de","zh"], "language identities normalized only for ranking")
    expect(coverage.score(supported: ["yue","en","de"]) > coverage.score(supported: ["yue","en"]), "coverage outranks prefix preference")
    expect(coverage.score(supported: ["yue","en"]) > coverage.score(supported: ["de","zh"]), "ordered preference breaks ties")
    expect(SpeechModelRecommendation.recommendedVariant(languages: ["yue-HK","en-GB","de-DE"], isSupported: { _ in true }) == .qwen3ASR17B, "mixed Cantonese/German speech recommendation")
    let partial = SpeechModelRecommendation.recommendedVariant(languages: ["yue","de"], isSupported: { $0 == .senseVoiceSmall || $0 == .parakeetV3 })
    expect(partial == .senseVoiceSmall, "equal partial coverage prefers first requested language")
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    let modelURL = temp.appendingPathComponent("model.int8.onnx")
    let tokensURL = temp.appendingPathComponent("tokens.txt")
    FileManager.default.createFile(atPath: modelURL.path, contents: nil)
    FileManager.default.createFile(atPath: tokensURL.path, contents: nil)
    let modelFile = try FileHandle(forWritingTo: modelURL)
    try modelFile.truncate(atOffset: 200_000_001)
    try modelFile.close()
    let tokens = try FileHandle(forWritingTo: tokensURL)
    try tokens.truncate(atOffset: 100_001)
    try tokens.close()
    expect(SenseVoiceModelBundle.locate(in: temp) == nil, "missing ONNX verification receipt denied")
    try SenseVoiceModelBundle.modelSHA256.write(to: temp.appendingPathComponent(SenseVoiceModelBundle.markerName), atomically: true, encoding: .utf8)
    expect(SenseVoiceModelBundle.locate(in: temp) == temp, "synthetic ONNX-only valid bundle locates")
    expect(FileManager.default.fileExists(atPath: modelURL.path), "validation retains synthetic verified artifact")
    print("\(count) portable Foundation model contract checks passed")
  }
}
