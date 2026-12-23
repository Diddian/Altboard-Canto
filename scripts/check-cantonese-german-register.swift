import Foundation

@main
struct CantoneseGermanRegisterRegression {
  static func main() {
    let hints: [(String, String)] = [
      ("你痴線㗎？", "Spinnst du?"), ("佢黐線。", "Das ist doch irre!"),
      ("你痴撚線㗎？", "verdammt"), ("真係黐撚線！", "abgefuckt"),
      ("佢黐撚咗邊條線呀？", "rhetorical way"), ("你痴去邊條綫呀？", "Spinnst du eigentlich?"),
      ("你做乜鳩呀？", "Was zum Fick"), ("仆街，遲到喇。", "Scheiße!"),
      ("咪玩啦", "Nicht dein Ernst")
    ]
    for (source, expected) in hints {
      precondition(CantoneseGermanMeaning.promptHint(source: source, enabled: true, retry: false).contains(expected), source)
    }
    let plain = CantoneseGermanMeaning.promptHint(source: "痴線！", enabled: true, retry: false)
    precondition(!plain.contains("abgefuckt"))
    precondition(CantoneseGermanMeaning.promptHint(source: "幾點呀？", enabled: true, retry: false).count < 350)
    precondition(CantoneseGermanMeaning.promptHint(source: "痴撚線", enabled: false, retry: true).isEmpty)
    let cases: [(String, String, Bool, Bool)] = [
      ("你痴線㗎？", "Bist du eine verrückte Linie?", true, false),
      ("真係黐撚線！", "Das ist eine bekloppte Leitung.", true, false),
      ("你痴線㗎？", "Spinnst du?", true, true),
      ("真係痴撚線！", "Das ist doch völlig abgefuckt!", true, true),
      ("你痴線㗎？", "Du bist ja nicht ganz dicht!", true, true),
      ("真係黐線，電話線燒咗！", "Irre, die Leitung ist durchgebrannt!", true, true),
      ("佢話條線好古怪。", "Er sagte, das sei eine verrückte Linie.", true, true),
      ("你黐線㗎？", "Eine verrückte Linie.", false, true),
      ("佢癡撚咗邊條線先？", "Wo hat er denn die Leitung verlegt?", true, false),
      ("你痴去邊條線呀，仆街！", "Wo ist denn der Weg?", true, false),
      ("佢癡撚咗邊條線先？", "Ist er völlig durchgeknallt, verdammt?", true, true),
      ("條電話線黐咗邊條線呀？", "An welcher Leitung klebt das Telefonkabel?", true, true)
    ]
    for (source, output, enabled, expected) in cases {
      precondition(CantoneseGermanMeaning.avoidsLiteralCalque(source: source, output: output, enabled: enabled) == expected, source)
    }
    print("PASS 24 offline register and calque cases; not a model-quality benchmark.")
  }
}
