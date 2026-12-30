import Foundation

@main
struct CheckCantoneseExpressiveTyping {
  static func main() {
    typealias P = CantoneseExpressiveTyping
    typealias E = P.Expansion
    let known = Set(["ha", "diu", "yiu", "faan", "fan", "saa", "aa", "ye", "yeaa", "testyeaa",
                     "testfaanaaaaa", "faanzaa", "wor", "duk", "dak", "duck", "ma", "maa", "so", "soo", "no", "go", "good", "wow", "plee", "hei", "ho", "hor", "waa", "gum"])
    func check(_ input: String, _ expected: [E], latin: (String) -> Bool = { _ in false }) {
      let result = P.expansions(for: input, isAttested: known.contains, recognizesLatin: latin)
      precondition(result == expected, "\(input): \(result) != \(expected)")
      print("PASS \(input)")
    }
    check("diuuuuu", [E(code: "diu", repetitions: 5, leftover: "uuuu")])
    check("yiuuuuu", [E(code: "yiu", repetitions: 5, leftover: "uuuu")])
    check("hahahahahahaahhaha", [E(code: "ha", repetitions: 8, laughter: true)])
    check("HAHAHA", [E(code: "ha", repetitions: 3, leftover: "haha", laughter: true, wholeUnit: true)])
    check("worrrrrrrrr", [E(code: "wor", repetitions: 9, leftover: "rrrrrrrr")])
    check("dukkk", [E(code: "dak", repetitions: 3, leftover: "kk")])
    check("dakkk", [E(code: "dak", repetitions: 3, leftover: "kk")])
    check("duckkk", [E(code: "duck", repetitions: 3, leftover: "kk")])
    check("maaaaaaa", [E(code: "maa", repetitions: 6, leftover: "aaaaa"), E(code: "ma", repetitions: 7, leftover: "aaaaaa")])
    check("hehehehe", [E(code: "hei", repetitions: 4, leftover: "hehehe", laughter: true, wholeUnit: true)])
    check("Hohohoho", [E(code: "ho", repetitions: 4, leftover: "hohoho", wholeUnit: true)])
    check("horhorhorhoror", [E(code: "hor", repetitions: 5, leftover: "horhorhoror", wholeUnit: true)])
    check("Waaaa", [E(code: "waa", repetitions: 3, leftover: "aa")])
    check("gummmmmm", [E(code: "gum", repetitions: 6, leftover: "mmmmm")])
    check("maa", [])
    check("wor", [])
    check("duk", [])
    check("dukkk???", [])
    check("haaa", [E(code: "ha", repetitions: 3, leftover: "aa")])
    check("faaaaaan", [E(code: "faan", repetitions: 5, leftover: "aaaa"), E(code: "fan", repetitions: 6, leftover: "aaaaa")])
    check("faaaaaaanzaaaa", [E(code: "faanzaa", repetitions: 8, leftover: "aaaaaaa")])
    check("saa", [])
    check("aa", [])
    check("faan", [])
    check("aaaaaaaaaa", [E(code: "aa", repetitions: 9, leftover: "aaaaaaaa")])
    check("testyeaaaaaaaa", [E(code: "testyeaa", repetitions: 7, leftover: "aaaaaa")])
    check("faaaaanaaaaaaaaaaa", [], latin: { _ in false })
    check("faaaaan", [E(code: "faan", repetitions: 4, leftover: "aaa"), E(code: "fan", repetitions: 5, leftover: "aaaa")])
    check("aaaaaaaaaaa", [E(code: "aa", repetitions: 10, leftover: "aaaaaaaaa")])
    check("soooo", [])
    check("GOOO", [])
    check("NOOO", [])
    check("goood", [])
    check("pleeeee", [], latin: { $0 == "plee" })
    check("ff", [])
    check("gg", [])
    check("uen", [])
    check("diu" + String(repeating: "u", count: 40), [])
    check(String(repeating: "ha", count: 17), [])
    check("a aa", [])
    check("a1aaa", [])
    check("未知", [])
    precondition(P.literalTitle("DIUUUU") == "“DIUUUU”")
    precondition(P.expansions(for: "diuuuu", isAttested: { _ in false }).isEmpty)
    print("PASS literal display and no unattested expansion")
  }
}
