import Foundation

@main
struct CantoneseTargetQualityChecks {
  static func main() {
    // Common public phrases only, never copy actual customer transcripts.
    let choice = "Hier essen oder zum Mitnehmen?"
    let inputs: [(String, String, Bool, Bool)] = [
      ("喺度食定係拎走呀？", choice, true, true),
      ("堂食定外賣呀？", choice, true, true),
      ("喺度食。", choice, true, false),
      ("決定堂食。", choice, true, false),
      ("Hier essen 定係 zum Mitnehmen？", choice, true, false),
      ("喺度食唔係拎走。", choice, true, false),
      ("喺度食。唔 唔 唔 唔 唔 唔", "Hier essen.", true, false),
      ("唔係呀，唔係呀，唔係呀，唔係呀", "Nein, so nicht.", true, false),
      ("唔唔唔，我未問呀。", "Nein, ich habe noch nicht gefragt.", true, true),
      ("聽日搭 Deutsche Bahn 去柏林。", "Morgen mit der Deutschen Bahn nach Berlin.", true, true),
      ("咁我哋三點喺 Central Station 等啦。", "Drei Uhr an Central Station.", true, true),
      ("19.50", "19.50", true, true),
      ("Morgen früh", "Morgen früh", true, false),
      ("唔唔唔唔唔唔", "Ich", false, true),
    ]
    for (i, row) in inputs.enumerated() {
      precondition(CantoneseTranslationQuality.usable(row.0, source: row.1, enabled: row.2) == row.3,
                   "Output case \(i) failed")
    }
    precondition(CantoneseTranslationQuality.hint(source: choice, retry: false).contains("定係"))
    precondition(CantoneseTranslationQuality.hint(source: "Guten Morgen", retry: true).contains("complete sentence"))
    precondition(!CantoneseTranslationQuality.hint(source: "Guten Morgen", retry: false).contains("拎走"))
    print("PASS 17 synthetic Cantonese output cases (no model inference)")
  }
}
