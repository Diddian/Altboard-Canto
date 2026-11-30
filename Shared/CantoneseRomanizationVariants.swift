import Foundation

enum CantoneseRomanizationVariants {
  static func repeatedNegationBase(for input: String) -> String? {
    let source = input.lowercased()
    guard source.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
    for marker in ["ng", "m"] {
      let remainder = source.count - marker.count
      guard remainder >= 4, remainder.isMultiple(of: 2) else { continue }
      let half = remainder / 2
      let first = String(source.prefix(half))
      if String(source.dropFirst(half).prefix(marker.count)) == marker
        && String(source.suffix(half)) == first {
        return first
      }
    }
    return nil
  }

  static func variants(for input: String, limit: Int = 4) -> [String] {
    let source = input.lowercased()
    guard !source.isEmpty, source.count <= 96,
          source.allSatisfy({ $0.isASCII && $0.isLetter }) else { return [] }
    var results = [source]
    var seen: Set<String> = [source]
    func append(_ value: String) {
      guard value.count <= 96, seen.insert(value).inserted else { return }
      results.append(value)
    }
    if source == "mm" || source == "mmm" { append("m") }
    if source == "ng" { append("m") }
    if source == "nghai" || source == "nghaai" {
      append("m" + source.dropFirst(2))
    }
    if source.hasSuffix("h"), let beforeH = source.dropLast().last,
       "aeiou".contains(beforeH) {
      append(String(source.dropLast()))
    }
    if source == "na" { append("naa") }
    if ["nghaiahma", "nghaiama", "nghaiaama", "nghaiamaa",
        "nghaiaamaa", "mhaiama", "mhaiahma"].contains(source) {
      append("mhaiaamaa")
    }
    if source.hasPrefix("ngoh") { append("ngo" + source.dropFirst(4)) }
    if source.contains("yyu") {
      append(source.replacingOccurrences(of: "yyu", with: "yu"))
    }
    return Array(results.prefix(max(1, limit)))
  }
}
