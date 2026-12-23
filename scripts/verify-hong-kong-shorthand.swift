import Foundation

@main
struct VerifyHongKongShorthand {
  static func main() {
    typealias H = HongKongShorthand
    var checks = 0
    func expect(_ value: @autoclosure () -> Bool, _ label: String) {
      precondition(value(), label)
      checks += 1
    }
    let epoch = UUID()
    func lookup(_ before: String?) -> H.Match? { H.match(before: before) }
    func expansion(_ before: String) -> String? { lookup(before)?.expansion }

    expect(expansion("Dllm") == "屌你老母", "History QWERTZ sentence case")
    expect(expansion("DLM") == "屌你老母", "requested personal alias")
    expect(expansion("Dlm") == "屌你老母", "requested alias sentence case")
    expect(expansion("Jm9") == "做乜鳩", "History QWERTZ and number page")
    expect(expansion("DLLM") == "屌你老母", "exact user alias uppercase")
    expect(expansion("dNlM") == "屌你老母", "exact user alias mixed case")
    expect(expansion("cls") == "黐撚線", "Cantonese roman shorthand")
    expect(expansion("jm9") == "做乜鳩", "digit suffix")
    expect(expansion("9UP") == "鳩噏", "digit prefix")
    expect(expansion("on9") == "戇鳩", "mixed alias")
    expect(expansion("JhGg") == "即係咁講", "non-vulgar attested alias")
    expect(expansion("LM") == "留名", "two-letter attested alias")
    expect(expansion("SLDPK") == "笑撚到仆街", "long attested alias")
    expect(expansion("頭先 DLLM") == "屌你老母", "space after Han")
    expect(expansion("頭先DLLM") == "屌你老母", "naturally unspaced Han")
    expect(expansion("（DLLM") == "屌你老母", "opening fullwidth punctuation")
    for value in ["xDLLM", "dllmx", "dll", "dllm9", "2dllm", "dllm ",
                  "#DLLM", "@DLLM", "acme/DLLM", "example.com/DLLM", "plug.DLLM",
                  "file_DLLM", "one-DLLM", "ＡDLLM", "éDLLM", "HK", "PK", "5G",
                  "FF", "PM", "1999", "", "d1lm", "ＤＬＬＭ", "chat+dllm"] {
      expect(lookup(value) == nil, "no embedded, fuzzy, unlisted, numeric-only or URL match")
    }
    expect(lookup(nil) == nil, "redacted host context")
    let core = [
      "9 UP": "鳩噏", "CHING": "師兄", "C-HING": "師兄", "0傾": "冇傾",
      "ng g": "唔知", "g ng g": "知唔知", "mo la la": "無啦啦",
      "siu sum": "小心", "ho dor": "好多", "narm sun": "男神", "sheung tong": "上堂",
      "sik farn": "食飯", "gong for": "功課", "dik hon": "滴汗", "nei joe mud": "你做乜",
      "ng hai ah ma": "唔係呀嘛", "ho farn": "好煩", "sau pei": "收皮",
    ]
    for (spelling, value) in core { expect(expansion(spelling) == value, "verified exact chat spelling") }
    expect(expansion("我哋 g ng g") == "知唔知", "longest exact phrase wins without deleting surrounding text")
    expect(expansion("song ng g") == "唔知", "not a suffix of a longer Roman word")
    expect(expansion("ag ng g") == "唔知", "not a suffix of an adjacent glued letter")
    expect(expansion("ng  g") == nil, "no invented normalization")
    expect(expansion("https://a/C-HING") == nil, "no URL shortcode")
    expect(expansion("xC-HING") == nil, "hyphen alias remains exact")
    let extras = ["1999": "一舊舊", "67": "碌柒", "7": "柒", "5G": "唔知",
                  "PK": "仆街", "MK": "旺角", "A0": "未拍過拖", "C9": "師奶",
                  "d": "啲", "ng": "唔", "jor": "咗", "la": "啦", "lah": "啦",
                  "lor": "囉", "lo": "囉", "meh": "咩", "mo": "冇"]
    for (spelling, value) in extras {
      expect(expansion(spelling) == nil, "ambiguous aliases off by default")
      expect(H.match(before: spelling, includeAmbiguous: true)?.expansion == value,
             "explicit extended opt-in")
      expect(H.match(before: "2026" + spelling, includeAmbiguous: true) == nil, "no substring in code or number")
      expect(H.match(before: "年" + spelling, includeAmbiguous: true) == nil, "ambiguous aliases need isolation")
      expect(H.match(before: "(" + spelling, includeAmbiguous: true)?.expansion == value,
             "clear punctuation boundary")
    }
    for english in ["FF", "GG", "PM", "HK", "CD-ROM", "MNYY"] {
      expect(H.match(before: english, includeAmbiguous: true) == nil, "leave English-origin strings unchanged")
    }
    let numeric = H.Request(match: H.match(before: "67", includeAmbiguous: true)!,
                            before: "67", epoch: epoch, placement: .replaceSuffix)
    expect(numeric.validates(before: "67", after: "", selection: nil, includeAmbiguous: true),
           "isolated, enabled numeric candidate")
    expect(!numeric.validates(before: "67", after: "", selection: nil), "toggle off invalidates visible candidate")
    expect(!numeric.validates(before: "67", after: "0", selection: nil, includeAmbiguous: true),
           "no mid-number substitution")
    expect(!numeric.validates(before: "67", after: "年", selection: nil, includeAmbiguous: true),
           "ambiguous token needs isolation on both sides")
    let phrase = H.Request(match: H.match(before: "chat NG G")!,
                           before: "chat NG G", epoch: epoch, placement: .replaceSuffix)
    expect(phrase.deleteCount == 4, "replace only the four graphemes including the internal space")

    expect(expansion("LLM") == nil, "ordinary AI abbreviation stays English")
    let digit = H.TypedTrigger(key: "9", before: "Jm", epoch: epoch)!
    expect(digit.request(before: "Jm", epoch: epoch) == nil, "untouched host never shows a premature hint")
    expect(digit.request(before: "Jm9", epoch: epoch)?.match.expansion == "做乜鳩",
           "key replay arms exact JM9 before UIKit updates the host")
    expect(digit.request(before: "Jm9", epoch: epoch)?.deleteCount == 3, "replace only the complete token")
    expect(digit.request(before: "Jm9", epoch: UUID()) == nil, "request stays in the original document")
    expect(digit.request(before: "xJm9", epoch: epoch) == nil, "reject different surrounding text")
    expect(digit.request(before: "Jm99", epoch: epoch) == nil, "reject a longer token")
    expect(H.TypedTrigger(key: "9", before: "name/Jm", epoch: epoch) == nil, "URLs cannot arm suggestions")
    expect(H.TypedTrigger(key: "9", before: "Jm", epoch: epoch)?.request(before: "Other Jm9", epoch: epoch) == nil,
           "a different offset cannot arm the same token")
    let full = String(repeating: "長", count: 40) + " JM"
    let truncated = H.TypedTrigger(key: "9", before: full, epoch: epoch)!
    expect(truncated.request(before: String((full + "9").suffix(24)), epoch: epoch)?.match.source == "JM9",
           "bounded context also works when host truncates the previous text")
    let letter = H.TypedTrigger(key: "m", before: "Dll", epoch: epoch)!
    let letterRequest = letter.request(before: "Dllm", epoch: epoch)!
    expect(letterRequest.match.expansion == "屌你老母", "DLLM sentence casing, without relying on candidate timing")
    expect(!letterRequest.validates(before: "Dllm", after: "x", selection: nil), "never replace part of the word")
    expect(!letterRequest.validates(before: "Dllm", after: "", selection: "selection"), "refuse selected text")
    let ambiguousDigit = H.TypedTrigger(key: "7", before: "6", epoch: epoch, includeAmbiguous: true)!
    expect(ambiguousDigit.request(before: "67", epoch: epoch) == nil, "turning off ambiguity invalidates an armed hint")

    let match = lookup("廣東話 DLLM")!
    let request = H.Request(match: match, before: "廣東話 DLLM", epoch: epoch, placement: .replaceSuffix)
    expect(request.validates(before: "廣東話 DLLM", after: "", selection: nil), "same ordinary host context")
    expect(request.validates(before: "廣東話 DLLM", after: "啫", selection: ""), "right Han boundary")
    for after in ["x", "42", ".com", "/z", "_suffix", "@host", "é", "Ａ"] {
      expect(!request.validates(before: "廣東話 DLLM", after: after, selection: nil), "reject mid-token and URL")
    }
    expect(!request.validates(before: "廣東話 DLLM", after: "", selection: "selection"), "refuse selection")
    expect(!request.validates(before: "移咗 DLLM", after: "", selection: nil), "stale snapshot")
    expect(!request.validates(before: nil, after: "", selection: nil), "redacted at commit")
    expect(request.deleteCount == 4, "replace only ASCII source letters")
    let shape = H.Request(match: H.literal("dnlm")!, before: "你好", epoch: epoch, placement: .pendingShape)
    expect(shape.validates(before: "你好", after: "", selection: nil), "pending Cangjie/Quick text")
    expect(shape.deleteCount == 0, "don't delete preceding host text on a pending shape token")
    expect(!shape.validates(before: "你好", after: "x", selection: nil), "pending shape cannot split token")
    expect(!shape.validates(before: "再見", after: "", selection: nil), "pending shape stale host anchor")
    let embeddedShape = H.Request(match: H.literal("dnlm")!, before: "mail@", epoch: epoch, placement: .pendingShape)
    expect(!embeddedShape.validates(before: "mail@", after: "", selection: nil), "no pending shape in tag")
    print("HK shorthand: \(checks) assertions passed.")
  }
}
