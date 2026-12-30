import Testing
import UIKit

@Suite("Host input field keyboard traits")
struct KeyboardHostInputTraitsTests {
  @Test func recognizesFieldsThatOfferSystemAutoFill() {
    for type in [UITextContentType.oneTimeCode, .username, .password, .newPassword] {
      #expect(KeyboardHostInputTraits(contentType: type.rawValue).supportsSystemAutoFill)
    }
    #expect(!KeyboardHostInputTraits(keyboardType: .numberPad).supportsSystemAutoFill)
  }

  @Test func contentHintsAloneDoNotDisplaceChatControls() {
    for hint in [UITextContentType.username, .oneTimeCode] {
      for action in [UIReturnKeyType.send, .default, .search] {
        let field = KeyboardHostInputTraits(returnKeyType: action, contentType: hint.rawValue)
        #expect(!field.showsAutoFillBar)
        #expect(field.disallowsAutoCorrection)
      }
    }
    #expect(KeyboardHostInputTraits(keyboardType: .emailAddress,
      contentType: UITextContentType.username.rawValue).showsAutoFillBar)
    #expect(KeyboardHostInputTraits(keyboardType: .numberPad,
      contentType: UITextContentType.oneTimeCode.rawValue).showsAutoFillBar)
    #expect(KeyboardHostInputTraits(returnKeyType: .send, isSecureTextEntry: true).showsAutoFillBar)
    for hint in [UITextContentType.password, .newPassword] {
      #expect(KeyboardHostInputTraits(returnKeyType: .send, contentType: hint.rawValue).showsAutoFillBar)
    }
  }

  @Test func emailAndURLAddNativeShortcuts() {
    #expect(KeyboardHostInputTraits(keyboardType: .emailAddress).bottomShortcuts == ["@", "."])
    #expect(KeyboardHostInputTraits(keyboardType: .URL).bottomShortcuts == [".", "/", ".com"])
    #expect(SymbolKeyAlternates.choices(for: ".com").contains(".de"))
    #expect(KeyboardHostInputTraits(
      contentType: UITextContentType.emailAddress.rawValue
    ).bottomShortcuts == ["@", "."])
    #expect(KeyboardHostInputTraits(
      contentType: UITextContentType.URL.rawValue
    ).bottomShortcuts == [".", "/", ".com"])
  }

  @Test func searchAndSocialShortcuts() {
    #expect(KeyboardHostInputTraits(keyboardType: .webSearch).bottomShortcuts == ["."])
    #expect(KeyboardHostInputTraits(keyboardType: .twitter).bottomShortcuts == ["@", "#"])
    #expect(KeyboardHostInputTraits().bottomShortcuts.isEmpty)
    #expect(KeyboardHostInputTraits(keyboardType: .decimalPad).bottomShortcuts == ["."])
  }

  @Test func numericFieldsPreferNumbers() {
    #expect(KeyboardHostInputTraits(keyboardType: .numberPad).prefersNumberPage)
    #expect(KeyboardHostInputTraits(keyboardType: .decimalPad).prefersNumberPage)
    #expect(KeyboardHostInputTraits(keyboardType: .asciiCapableNumberPad).prefersNumberPage)
    #expect(!KeyboardHostInputTraits(keyboardType: .emailAddress).prefersNumberPage)
  }

  @Test func returnKeyFollowsHostIntent() {
    let search = KeyboardHostInputTraits(returnKeyType: .search)
    #expect(search.returnAppearance.title == "Search")
    #expect(search.returnAppearance.prominent)
    let next = KeyboardHostInputTraits(returnKeyType: .next)
    #expect(next.returnAppearance.icon == "arrow.right")
    #expect(next.returnAppearance.prominent)
    let plain = KeyboardHostInputTraits()
    #expect(plain.returnAppearance.title == "Return")
    #expect(!plain.returnAppearance.prominent)
  }

  @Test func returnEnablesOnTextOnlyWhenRequested() {
    #expect(!KeyboardHostInputTraits(
      enablesReturnKeyAutomatically: true
    ).returnEnabled)
    #expect(KeyboardHostInputTraits(
      enablesReturnKeyAutomatically: true, hasText: true
    ).returnEnabled)
    #expect(KeyboardHostInputTraits().returnEnabled)
  }

  @Test func hostAutocorrectionRestrictions() {
    #expect(KeyboardHostInputTraits(autocorrectionType: .no).disallowsAutoCorrection)
    #expect(KeyboardHostInputTraits(keyboardType: .emailAddress).disallowsAutoCorrection)
    #expect(KeyboardHostInputTraits(keyboardType: .URL).disallowsAutoCorrection)
    #expect(KeyboardHostInputTraits(keyboardType: .numberPad).disallowsAutoCorrection)
    #expect(KeyboardHostInputTraits(keyboardType: .namePhonePad).disallowsAutoCorrection)
    #expect(KeyboardHostInputTraits(keyboardType: .asciiCapableNumberPad).disallowsAutoCorrection)
    for type in [UITextContentType.oneTimeCode, .username, .password, .newPassword] {
      #expect(KeyboardHostInputTraits(contentType: type.rawValue).disallowsAutoCorrection)
    }
    #expect(!KeyboardHostInputTraits().disallowsAutoCorrection)
  }

  @Test func manualSuggestionsStayInOrdinaryTextEvenWithoutAutoCorrection() {
    let chat = KeyboardHostInputTraits(autocorrectionType: .no)
    #expect(chat.allowsManualTextSuggestions && chat.disallowsAutoCorrection)
    for keyboardType in [UIKeyboardType.emailAddress, .URL, .asciiCapable, .webSearch,
                         .numberPad, .phonePad, .namePhonePad, .asciiCapableNumberPad, .decimalPad] {
      #expect(!KeyboardHostInputTraits(keyboardType: keyboardType).allowsManualTextSuggestions)
    }
    for type in [UITextContentType.oneTimeCode, .username, .password, .newPassword] {
      #expect(!KeyboardHostInputTraits(contentType: type.rawValue).allowsManualTextSuggestions)
    }
    #expect(!KeyboardHostInputTraits(isSecureTextEntry: true).allowsManualTextSuggestions)
  }

  @Test func hostCapitalizationWinsInAddressFields() {
    #expect(KeyboardHostInputTraits(keyboardType: .URL).prefersLowercase)
    #expect(KeyboardHostInputTraits(
      autocapitalizationType: .none
    ).prefersLowercase)
    #expect(!KeyboardHostInputTraits().prefersLowercase)
  }

  #if !APPSTORE
  @Test func fieldDiagnosticsAreRedactedAndCategorical() {
    let ordinary = KeyboardHostInputTraits(keyboardType: .asciiCapable, returnKeyType: .send,
      autocorrectionType: .no)
    #expect(ordinary.fieldDiagnosticTraits == "ascii · send · none · no")
    let unknown = KeyboardHostInputTraits(contentType: "private-sensitive-content-name")
    #expect(unknown.fieldDiagnosticTraits == "default · default · other · def")
    let hint = KeyboardHostInputTraits(returnKeyType: .send, contentType: UITextContentType.username.rawValue)
    #expect(hint.fieldDiagnosticTraits == "default · send · hint · def")
    #expect(hint.fieldDiagnosticsNonSensitiveHint)
    #expect(!ordinary.fieldDiagnosticsNonSensitiveHint)
    #expect(!unknown.fieldDiagnosticsNonSensitiveHint)
    #expect(!KeyboardHostInputTraits(contentType: UITextContentType.username.rawValue,
      isSecureTextEntry: true).fieldDiagnosticsNonSensitiveHint)
    #expect(KeyboardHostInputTraits(returnKeyType: .default, contentType: UITextContentType.username.rawValue).fieldDiagnosticTraits == nil)
    for type in [UITextContentType.password, .newPassword, .oneTimeCode] {
      let protected = KeyboardHostInputTraits(returnKeyType: .send, contentType: type.rawValue)
      #expect(!protected.fieldDiagnosticsAllowed)
      #expect(!protected.fieldDiagnosticsNonSensitiveHint)
      #expect(protected.fieldDiagnosticTraits == nil)
    }
    #expect(KeyboardHostInputTraits(isSecureTextEntry: true).fieldDiagnosticTraits == nil)
    #expect(KeyboardHostInputTraits(returnKeyType: .next,
      contentType: UITextContentType.username.rawValue).fieldDiagnosticTraits == nil)
    #expect(KeyboardHostInputTraits(keyboardType: .emailAddress,
      contentType: UITextContentType.username.rawValue).fieldDiagnosticTraits == nil)
  }
  #endif
}
