import Foundation

/// Optional cold-prior ranking for the single existing multi-scheme decoder.
/// Exact tones and explicitly confirmed choices remain authoritative. The
/// source names are the imported, validated alias table's public provenance.
enum NewYalePreferencePolicy {
  static let directSources: Set<String> = ["newyale-jyutping", "newyale-yale", "newyale-sidney",
    "newyale-eduhk", "newyale-guangdong", "newyale-hk", "newyale-shared"]
  static let collidingJ = Set(["ji", "jau", "jan", "jat", "jiu", "je", "jyu", "jyun", "jyut",
    "joeng", "joek", "jing", "jin", "jung", "juk"])

  /// Smaller means a stronger cold prior. Nonformal aliases remain present
  /// but are not given a formal preference boost merely because they are imported.
  static func sourceTier(source: String, typed: String, canonical: String, penalty: Int) -> Int? {
    guard directSources.contains(source) else { return nil }
    let reading = canonical.lowercased()
    let boundedPenalty = min(99, max(0, penalty))
    if collidingJ.contains(typed.lowercased()), reading.hasPrefix("j") { return 100 + boundedPenalty }
    return boundedPenalty
  }

  /// Explicitly choosing a source before gives it precedence over the default
  /// raw lexical prior; a preferred formal source never overwrites learning.
  /// Returns stable original order for equal evidence or if inactive/toned.
  static func preferredIndices(active: Bool, typed: String, evidence: [(tier: Int?, confirmed: Int)]) -> [Int] {
    guard active, !typed.contains(where: \.isNumber) else { return Array(evidence.indices) }
    return evidence.indices.sorted { lhs, rhs in
      let a = evidence[lhs], b = evidence[rhs]
      let aLearned = max(0, a.confirmed), bLearned = max(0, b.confirmed)
      if aLearned != bLearned { return aLearned > bLearned }
      let aTier = a.tier ?? 200, bTier = b.tier ?? 200
      if aTier != bTier { return aTier < bTier }
      return lhs < rhs
    }
  }
}
