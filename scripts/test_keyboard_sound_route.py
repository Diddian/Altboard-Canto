"""Exercise the exact production key-click route in a portable Swift harness.

No UIKit audio is emulated or claimed: the spies measure one route per real
method call, not sound playback. Physical iOS ringer and silent-mode tests
are mandatory before claiming native audio parity.
"""
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Shared/KeyboardHaptics.swift"

class KeyboardSoundRouteTests(unittest.TestCase):
    def test_exact_swift_route(self):
        src = SOURCE.read_text()
        start = src.index("  static func playKeySound(_ sound:")
        end = src.index("\n  static func key(", start)
        method = src[start:end]
        harness = r'''
import Foundation
final class UIDevice {
    static let current = UIDevice()
    var nativeClicks = 0
    func playInputClick() { nativeClicks += 1 }
}
enum KeyboardClickSound: CaseIterable {
    case typing, modifier, delete
    static var customCalls = 0
    static var available = true
    func play() -> Bool { Self.customCalls += 1; return Self.available }
}
enum KeyboardHaptics {
    static var isExtension = false
METHOD
}
var checks = 0
var failures = 0
func check(_ condition: Bool, _ label: String) {
    checks += 1
    if !condition { failures += 1 }
    print((condition ? "PASS " : "FAIL ") + label)
}
// Alternate contexts and asset availability; never use custom audio in the
// extension, even if assets load. A silent native click is not an error.
for ext in [true,false,true,false] {
  for available in [true,false] {
    for sound in KeyboardClickSound.allCases {
      KeyboardHaptics.isExtension = ext
      KeyboardClickSound.available = available
      KeyboardClickSound.customCalls = 0
      UIDevice.current.nativeClicks = 0
      KeyboardHaptics.playKeySound(sound)
      check(KeyboardClickSound.customCalls == (ext ? 0 : 1), "custom count extension=\(ext) asset=\(available) \(sound)")
      check(UIDevice.current.nativeClicks == ((ext || !available) ? 1 : 0), "native count extension=\(ext) asset=\(available) \(sound)")
    }
  }
}
KeyboardHaptics.isExtension = true
KeyboardClickSound.available = true
KeyboardClickSound.customCalls = 0
UIDevice.current.nativeClicks = 0
for _ in 0..<120 { KeyboardHaptics.playKeySound(.delete) }
check(KeyboardClickSound.customCalls == 0 && UIDevice.current.nativeClicks == 120,
      "120 rapid delete events each request a single native click")
print("RESULT \(checks-failures)/\(checks)")
exit(failures == 0 ? 0 : 1)
'''.replace("METHOD", method)
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "route.swift"
            path.write_text(harness)
            result = subprocess.run(["swift", str(path)], text=True, capture_output=True)
            print(result.stdout)
            self.assertEqual(result.returncode, 0, result.stderr + result.stdout)

if __name__ == "__main__":
    unittest.main()
