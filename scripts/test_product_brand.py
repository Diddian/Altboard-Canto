"""Contract checks for the outward brand and stable Sayboard install identity."""
import json
from pathlib import Path
import plistlib
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
NAME = "AltCanto Board"
REPO = "https://github.com/Diddian/Altboard-Canto"


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


class ProductBrandTests(unittest.TestCase):
    def test_both_info_plists_expose_the_brand(self):
        for target in ("Sayboard", "SayboardKeyboard"):
            with self.subTest(target=target):
                plist = plistlib.loads((ROOT / target / "Info.plist").read_bytes())
                self.assertEqual(plist["CFBundleDisplayName"], NAME)
                self.assertEqual(plist["CFBundleName"], NAME)

    def test_every_localized_bundle_and_permission_uses_the_brand(self):
        for target in ("Sayboard", "SayboardKeyboard"):
            strings = json.loads(read(f"{target}/InfoPlist.xcstrings"))["strings"]
            for key, entry in strings.items():
                with self.subTest(target=target, key=key):
                    for loc in entry["localizations"].values():
                        value = loc["stringUnit"]["value"]
                        self.assertIn(NAME, value)
                        self.assertNotRegex(value, r"\bAltboard\b")

    def test_project_rename_does_not_change_build_targets_or_schemes(self):
        project = read("project.yml")
        ci = read(".github/workflows/build-unsigned-ipa.yml")
        self.assertIn(f"name: {NAME}\n", project)
        self.assertIn(f'-project "{NAME}.xcodeproj"', ci)
        self.assertIn(f"`{NAME}.xcodeproj`", read("README.md"))
        self.assertIn("-scheme Sayboard", ci)
        self.assertIn("/Release-iphoneos/Sayboard.app", ci)

    def test_upgrade_contract_survives_the_rebrand(self):
        project = read("project.yml")
        self.assertEqual(
            re.findall(r"^\s*PRODUCT_BUNDLE_IDENTIFIER: (.+)$", project, re.M),
            ["app.sayboard", "app.sayboard.tests", "app.sayboard.keyboard"],
        )
        for target in ("Sayboard", "SayboardKeyboard"):
            values = plistlib.loads((ROOT / target / f"{target}.entitlements").read_bytes())
            self.assertEqual(values["com.apple.security.application-groups"],
                             ["group.app.sayboard.shared"])
        app = plistlib.loads((ROOT / "Sayboard/Info.plist").read_bytes())
        self.assertEqual(app["CFBundleURLTypes"][0]["CFBundleURLSchemes"], ["sayboard"])
        kb = plistlib.loads((ROOT / "SayboardKeyboard/Info.plist").read_bytes())
        self.assertEqual(kb["NSExtension"]["NSExtensionPrincipalClass"],
                         "$(PRODUCT_MODULE_NAME).KeyboardViewController")

    def test_onboarding_and_settings_agree_with_the_bundle_label(self):
        onboarding = read("Sayboard/Views/Onboarding/OnboardingKeyboardView.swift")
        settings = read("Sayboard/Views/SettingsView.swift")
        self.assertIn(f'Choose {NAME}."', onboarding)
        self.assertIn(f'Link("{NAME} · Source on GitHub"', settings)
        self.assertIn(REPO, settings)
        self.assertIn(f"# {NAME}\n", read("README.md"))

    def test_development_feedback_routes_to_own_repo_not_upstream(self):
        support = read("Sayboard/Helpers/SupportLinks.swift")
        feedback = read("Sayboard/Views/FeedbackSection.swift")
        self.assertIn('#else\n    var components = URLComponents(string: "https://github.com/Diddian/Altboard-Canto/issues/new")', support)
        self.assertIn('#if APPSTORE\n  static let supportAddress = "support@altboard.app"', support)
        self.assertIn('#else\n      ShareLink(item: SupportLinks.reportText)', feedback)
        readme = read("README.md")
        self.assertIn("Cantonese-first", readme)
        self.assertIn("upstream only", readme)
        self.assertNotIn("support@altboard.app", readme)
        self.assertNotIn("assets/app-store-badge.svg", readme)

    def test_new_build_has_new_label_and_keeps_stable_release_tags(self):
        ci = read(".github/workflows/build-unsigned-ipa.yml")
        self.assertIn(f"--expected-display-name '{NAME}'", ci)
        self.assertIn('IPA_NAME="AltCanto-Board-Development-', ci)
        self.assertIn('TAG="altboard-canto-dev-', ci)
        self.assertIn(f'--title "{NAME} $TRACK #', ci)


if __name__ == "__main__":
    unittest.main()
