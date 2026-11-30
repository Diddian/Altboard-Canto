import Foundation

enum KeyboardKind: String, CaseIterable, Sendable {
  case standard
  case extended
  case alphabetic

  var displayNameKey: String {
    switch self {
    case .standard: "Microphone Only"
    case .extended: "Symbols"
    case .alphabetic: "Alphabet"
    }
  }
}

enum MicrophoneKeyboardLayout: String, CaseIterable, Sendable {
  case defaultLayout = "default"
  case compact

  var displayName: String {
    switch self {
    case .defaultLayout: "Default"
    case .compact: "Compact"
    }
  }
}

enum LetterKeyArrangement: String, CaseIterable, Sendable {
  case qwertz
  case qwerty
  case german

  var rows: [[String]] {
    switch self {
    case .german:
      [["Q","W","E","R","T","Z","U","I","O","P","Ü"],
       ["A","S","D","F","G","H","J","K","L","Ö","Ä"],
       ["Y","X","C","V","B","N","M","ß"]]
    case .qwertz:
      [["Q","W","E","R","T","Z","U","I","O","P"],
       ["A","S","D","F","G","H","J","K","L"],
       ["Y","X","C","V","B","N","M"]]
    case .qwerty:
      [["Q","W","E","R","T","Y","U","I","O","P"],
       ["A","S","D","F","G","H","J","K","L"],
       ["Z","X","C","V","B","N","M"]]
    }
  }
}

enum CantoneseRomanizationScheme: String, CaseIterable, Sendable {
  case jyutping
  case yale
  case yuetyam

  var displayName: String {
    switch self {
    case .jyutping: "Jyutping"
    case .yale: "Yale"
    case .yuetyam: "Yuetyam"
    }
  }
}
