"""Exercise the IPA naming and publication commands without network access."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parent.parent
WORKFLOW = (ROOT / ".github/workflows/build-unsigned-ipa.yml").read_text()
SHA = "a" * 40


def step(name):
    match = re.search(
        r"^      - name: " + re.escape(name) + r"\n(.*?)(?=^      - name: |\Z)",
        WORKFLOW, re.M | re.S,
    )
    if not match:
        raise AssertionError(f"Missing workflow step: {name}")
    return match.group(1)


def command(name):
    body = step(name).split("        run: |\n", 1)[1]
    lines = []
    for line in body.splitlines():
        if line.startswith("          "):
            lines.append(line[10:])
        elif line.strip():
            break
    return "\n".join(lines) + "\n"


class DevelopmentDeliveryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / "dist").mkdir()
        (self.root / "bin").mkdir()
        self.payload = b"synthetic IPA payload"
        (self.root / "dist/Altboard-Canto-SideStore.ipa").write_bytes(self.payload)
        gh = self.root / "bin/gh"
        gh.write_text(
            "#!/usr/bin/env python3\n"
            "import json, os, pathlib, sys\n"
            "with pathlib.Path(os.environ['MOCK_GH_LOG']).open('a') as output:\n"
            "    output.write(json.dumps(sys.argv[1:]) + '\\n')\n"
            "sys.exit(int(os.environ.get('MOCK_GH_EXIT', '0')))\n"
        )
        gh.chmod(0o755)
        self.env = {
            **os.environ,
            "PATH": str(self.root / "bin") + os.pathsep + os.environ["PATH"],
            "GITHUB_REF": "refs/heads/main",
            "ALT_CANTO_BUILD_NUMBER": "260",
            "GITHUB_RUN_NUMBER": "260",
            "GITHUB_RUN_ATTEMPT": "1",
            "GITHUB_RUN_ID": "12345",
            "GITHUB_SHA": SHA,
            "GITHUB_REPOSITORY": "Diddian/AltCanto-Board",
            "GITHUB_OUTPUT": str(self.root / "output"),
            "GITHUB_STEP_SUMMARY": str(self.root / "summary"),
            "RUNNER_TEMP": str(self.root),
            "MOCK_GH_LOG": str(self.root / "gh.jsonl"),
            "ARTIFACT_URL": "https://github.com/Diddian/AltCanto-Board/actions/runs/12345/artifacts/9",
        }

    def run_step(self, name, *, succeeds=True):
        result = subprocess.run(
            ["bash", "-c", command(name)], cwd=self.root, env=self.env,
            text=True, capture_output=True,
        )
        if succeeds:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0)
        return result

    def package(self):
        self.run_step("Name the development IPA")
        outputs = dict(line.split("=", 1) for line in
                       (self.root / "output").read_text().splitlines())
        self.env["IPA_NAME"] = outputs["ipa_name"]
        return outputs

    def test_naming_keeps_previous_attempt_and_source(self):
        first = self.package()
        self.env["GITHUB_RUN_ATTEMPT"] = "2"
        second = self.package()
        self.assertNotEqual(first["ipa_path"], second["ipa_path"])
        self.assertEqual(first["ipa_name"], "AltCanto-Board-Development-260-1.ipa")
        for path in (first["ipa_path"], second["ipa_path"],
                     "dist/Altboard-Canto-SideStore.ipa"):
            self.assertEqual((self.root / path).read_bytes(), self.payload)

    def test_missing_ipa_does_not_create_download_output(self):
        (self.root / "dist/Altboard-Canto-SideStore.ipa").unlink()
        self.run_step("Name the development IPA", succeeds=False)
        self.assertFalse((self.root / "output").exists())

    def test_single_upload_is_available_for_every_successful_build(self):
        self.assertEqual(WORKFLOW.count("uses: actions/upload-artifact@"), 1)
        upload = step("Upload IPA to this Actions run")
        self.assertNotIn("        if:", upload)
        self.assertIn("archive: false", upload)
        self.assertIn("path: ${{ steps.package.outputs.ipa_path }}", upload)
        self.assertLess(WORKFLOW.index("Verify the single physical-iPhone IPA artifact"),
                        WORKFLOW.index("Upload IPA to this Actions run"))

    def test_artifact_download_survives_release_failure(self):
        self.package()
        self.run_step("Link the Actions download")
        before = (self.root / "summary").read_text()
        self.assertIn(self.env["ARTIFACT_URL"], before)
        self.env["MOCK_GH_EXIT"] = "1"
        self.run_step("Publish direct development IPA download", succeeds=False)
        self.assertEqual((self.root / "summary").read_text(), before)

    def test_release_has_exact_source_and_preserves_previous_builds(self):
        outputs = self.package()
        self.run_step("Publish direct development IPA download")
        calls = [json.loads(line) for line in
                 (self.root / "gh.jsonl").read_text().splitlines()]
        self.assertEqual(len(calls), 1)
        args = calls[0]
        self.assertEqual(args[:4], ["release", "create", "altboard-canto-dev-260-1",
                                   outputs["ipa_path"]])
        self.assertEqual(args[args.index("--target") + 1], SHA)
        self.assertIn("--prerelease", args)
        self.assertIn("--latest=false", args)
        self.assertNotIn("--clobber", WORKFLOW)
        self.assertNotIn('"force=true"', WORKFLOW)
        self.assertNotIn("altboard-canto-main-dev", WORKFLOW)
        notes = (self.root / "development-release.md").read_text()
        self.assertIn(SHA, notes)
        self.assertIn(hashlib.sha256(self.payload).hexdigest(), notes)
        summary = (self.root / "summary").read_text()
        expected = ("https://github.com/Diddian/AltCanto-Board/releases/download/"
                    "altboard-canto-dev-260-1/" + outputs["ipa_name"])
        self.assertIn(expected, summary)

    def test_editor_geometry_preview_is_artifact_only(self):
        ref = "refs/heads/preview/altcanto-341-editor-geometry"
        self.env["GITHUB_REF"] = ref
        self.env["ALT_CANTO_BUILD_NUMBER"] = "341"
        outputs = self.package()
        self.assertEqual(outputs["ipa_name"], "AltCanto-Board-341-aaaaaaa.ipa")
        self.run_step("Link the Actions download")
        self.run_step("Publish direct development IPA download")
        self.assertFalse((self.root / "gh.jsonl").exists())
        self.assertIn(f"if: github.ref != '{ref}'", step("Publish direct development IPA download"))
        self.assertIn(f"github.event_name == 'push' && github.ref == '{ref}'", WORKFLOW)
        self.assertIn("startsWith(github.event.head_commit.message, 'build: altcanto 341 ')", WORKFLOW)
        self.assertIn(f"github.ref == '{ref}' && '341'", WORKFLOW)

    def test_host_field_349_preview_is_exact_and_artifact_only(self):
        ref = "refs/heads/preview/altcanto-349-host-clipboard"
        self.env["GITHUB_REF"] = ref
        self.env["ALT_CANTO_BUILD_NUMBER"] = "349"
        outputs = self.package()
        self.assertEqual(outputs["ipa_name"], "AltCanto-Board-349-aaaaaaa.ipa")
        self.run_step("Link the Actions download")
        self.run_step("Publish direct development IPA download")
        self.assertFalse((self.root / "gh.jsonl").exists())
        self.assertIn("      - preview/altcanto-349-host-clipboard\n", WORKFLOW)
        self.assertIn(f"github.event_name == 'push' && github.ref == '{ref}'", WORKFLOW)
        self.assertIn("startsWith(github.event.head_commit.message, 'build: altcanto 349 ')", WORKFLOW)
        self.assertIn(f"github.ref == '{ref}' && '349'", WORKFLOW)
        self.assertIn(f"github.ref != '{ref}'", step("Publish direct development IPA download"))
        gate = step("Verify opt-in field diagnostics and protected keyboard gates")
        self.assertIn("env.ALT_CANTO_BUILD_NUMBER == '349'", gate)
        for test in ("test_host_trait_lifecycle.py", "test_keyboard_clipboard_prompt.py", "test_keyboard_field_diagnostics.py"):
            self.assertIn(test, gate)
        native = step("Verify and stage keyboard interaction assets")
        self.assertIn("Shared/KeyboardInteractionPolicy.swift scripts/verify-keyboard-interactions.swift", native)
        self.assertIn('"$RUNNER_TEMP/keyboard-interactions"', native)
        self.assertLess(WORKFLOW.index("Verify and stage keyboard interaction assets"),
                        WORKFLOW.index("Compile for physical iPhone without code signing"))
        self.assertLess(WORKFLOW.index("Verify the single physical-iPhone IPA artifact"),
                        WORKFLOW.index("Upload IPA to this Actions run"))

    def test_host_field_350_preview_is_exact_and_artifact_only(self):
        ref = "refs/heads/preview/altcanto-350-field-reasons"
        self.env["GITHUB_REF"] = ref
        self.env["ALT_CANTO_BUILD_NUMBER"] = "350"
        outputs = self.package()
        self.assertEqual(outputs["ipa_name"], "AltCanto-Board-350-aaaaaaa.ipa")
        self.run_step("Link the Actions download")
        self.run_step("Publish direct development IPA download")
        self.assertFalse((self.root / "gh.jsonl").exists())
        self.assertIn("      - preview/altcanto-350-field-reasons\n", WORKFLOW)
        self.assertIn(f"github.event_name == 'push' && github.ref == '{ref}'", WORKFLOW)
        self.assertIn("startsWith(github.event.head_commit.message, 'build: altcanto 350 ')", WORKFLOW)
        self.assertIn(f"github.ref == '{ref}' && '350'", WORKFLOW)
        self.assertIn(f"github.ref != '{ref}'", step("Publish direct development IPA download"))
        gate = step("Verify opt-in field diagnostics and protected keyboard gates")
        self.assertIn("env.ALT_CANTO_BUILD_NUMBER == '350'", gate)
        for test in ("test_host_trait_lifecycle.py", "test_keyboard_clipboard_prompt.py", "test_keyboard_field_diagnostics.py"):
            self.assertIn(test, gate)
        native = step("Verify and stage keyboard interaction assets")
        self.assertIn("Shared/KeyboardInteractionPolicy.swift scripts/verify-keyboard-interactions.swift", native)
        self.assertIn('"$RUNNER_TEMP/keyboard-interactions"', native)
        self.assertLess(WORKFLOW.index("Verify and stage keyboard interaction assets"),
                        WORKFLOW.index("Compile for physical iPhone without code signing"))
        self.assertLess(WORKFLOW.index("Verify the single physical-iPhone IPA artifact"),
                        WORKFLOW.index("Upload IPA to this Actions run"))

    def test_host_capitalization_351_preview_is_exact_and_artifact_only(self):
        ref = "refs/heads/preview/altcanto-351-host-capitalization"
        self.env["GITHUB_REF"] = ref
        self.env["ALT_CANTO_BUILD_NUMBER"] = "351"
        outputs = self.package()
        self.assertEqual(outputs["ipa_name"], "AltCanto-Board-351-aaaaaaa.ipa")
        self.run_step("Link the Actions download")
        self.run_step("Publish direct development IPA download")
        self.assertFalse((self.root / "gh.jsonl").exists())
        self.assertIn("      - preview/altcanto-351-host-capitalization\n", WORKFLOW)
        self.assertIn(f"github.event_name == 'push' && github.ref == '{ref}'", WORKFLOW)
        self.assertIn("startsWith(github.event.head_commit.message, 'build: altcanto 351 ')", WORKFLOW)
        self.assertIn(f"github.ref == '{ref}' && '351'", WORKFLOW)
        self.assertIn(f"github.ref != '{ref}'", step("Publish direct development IPA download"))
        gate = step("Verify opt-in field diagnostics and protected keyboard gates")
        self.assertIn("env.ALT_CANTO_BUILD_NUMBER == '351'", gate)
        for test in ("test_host_trait_lifecycle.py", "test_keyboard_clipboard_prompt.py", "test_keyboard_field_diagnostics.py", "test_host_capitalization.py"):
            self.assertIn(test, gate)
        self.assertIn("scripts/verify-keyboard-core.swift", WORKFLOW)
        self.assertIn("Shared/SentenceCapitalization.swift", WORKFLOW)
        native = step("Verify and stage keyboard interaction assets")
        self.assertIn("Shared/KeyboardInteractionPolicy.swift scripts/verify-keyboard-interactions.swift", native)
        self.assertIn('"$RUNNER_TEMP/keyboard-interactions"', native)
        self.assertLess(WORKFLOW.index("Verify and stage keyboard interaction assets"),
                        WORKFLOW.index("Compile for physical iPhone without code signing"))
        self.assertLess(WORKFLOW.index("Verify the single physical-iPhone IPA artifact"),
                        WORKFLOW.index("Upload IPA to this Actions run"))

    def test_ordinary_capitalization_352_preview_is_exact_and_artifact_only(self):
        ref = "refs/heads/preview/altcanto-352-ordinary-capitalization"
        self.env["GITHUB_REF"] = ref
        self.env["ALT_CANTO_BUILD_NUMBER"] = "352"
        outputs = self.package()
        self.assertEqual(outputs["ipa_name"], "AltCanto-Board-352-aaaaaaa.ipa")
        self.run_step("Link the Actions download")
        self.run_step("Publish direct development IPA download")
        self.assertFalse((self.root / "gh.jsonl").exists())
        self.assertIn("      - preview/altcanto-352-ordinary-capitalization\n", WORKFLOW)
        self.assertIn(f"github.event_name == 'push' && github.ref == '{ref}'", WORKFLOW)
        self.assertIn("startsWith(github.event.head_commit.message, 'build: altcanto 352 ')", WORKFLOW)
        self.assertIn(f"github.ref == '{ref}' && '352'", WORKFLOW)
        self.assertIn(f"github.ref != '{ref}'", step("Publish direct development IPA download"))
        gate = step("Verify opt-in field diagnostics and protected keyboard gates")
        self.assertIn("env.ALT_CANTO_BUILD_NUMBER == '352'", gate)
        for test in ("test_host_trait_lifecycle.py", "test_keyboard_clipboard_prompt.py", "test_keyboard_field_diagnostics.py", "test_host_capitalization.py"):
            self.assertIn(test, gate)
        self.assertIn("scripts/verify-keyboard-core.swift", WORKFLOW)
        self.assertIn("Shared/SentenceCapitalization.swift", WORKFLOW)
        native = step("Verify and stage keyboard interaction assets")
        self.assertIn("Shared/KeyboardInteractionPolicy.swift scripts/verify-keyboard-interactions.swift", native)
        self.assertIn('"$RUNNER_TEMP/keyboard-interactions"', native)
        self.assertLess(WORKFLOW.index("Verify and stage keyboard interaction assets"),
                        WORKFLOW.index("Compile for physical iPhone without code signing"))
        self.assertLess(WORKFLOW.index("Verify the single physical-iPhone IPA artifact"),
                        WORKFLOW.index("Upload IPA to this Actions run"))

    def test_dictionary_host_smoke_links_personal_spelling_dependencies(self):
        # Every standalone compiler invocation linking the real dictionary must
        # link the personal spelling model and its syllable policy as well.
        commands = re.sub(r"\\\n\s*", " ", WORKFLOW).splitlines()
        callers = [line for line in commands if "swiftc " in line and
                   "SayboardKeyboard/JyutpingDictionary.swift" in line]
        self.assertTrue(callers, "The real dictionary smoke must not be removed")
        self.assertTrue(any("scripts/verify-emoji-picker-search.swift" in line
                            for line in callers))
        for line in callers:
            with self.subTest(command=line):
                words = line.split()
                for dependency in ("Shared/CantonesePersonalSpelling.swift",
                                   "Shared/CantoneseSyllableEditing.swift"):
                    self.assertEqual(words.count(dependency), 1, dependency)

    def test_diagnostic_main_build_has_exact_347_identity(self):
        self.env["ALT_CANTO_BUILD_NUMBER"] = "347"
        outputs = self.package()
        self.assertEqual(outputs["ipa_name"], "AltCanto-Board-347-aaaaaaa.ipa")
        self.run_step("Link the Actions download")
        self.run_step("Publish direct development IPA download")
        calls = [json.loads(line) for line in (self.root / "gh.jsonl").read_text().splitlines()]
        self.assertEqual(calls[0][:4], ["release", "create", "altcanto-board-test-347-12345-1",
                                       outputs["ipa_path"]])
        self.assertIn("Field Diagnostics Test #347", calls[0][calls[0].index("--title") + 1])
        self.assertIn("startsWith(github.event.head_commit.message, 'build: altcanto 347 ')", WORKFLOW)
        self.assertIn("--latest=false", calls[0])

    def test_retry_uses_a_new_release_tag(self):
        self.env["GITHUB_RUN_ATTEMPT"] = "2"
        self.package()
        self.run_step("Publish direct development IPA download")
        args = json.loads((self.root / "gh.jsonl").read_text())
        self.assertEqual(args[2], "altboard-canto-dev-260-2")

    def test_preview_is_explicit_and_never_promoted_to_latest(self):
        self.env["GITHUB_REF"] = "refs/heads/work/altcanto-board-suggestions"
        self.package()
        self.run_step("Publish direct development IPA download")
        args = json.loads((self.root / "gh.jsonl").read_text())
        self.assertIn("PR 15 Preview", args[args.index("--title") + 1])
        self.assertIn("--latest=false", args)
        self.assertIn("github.event_name != 'pull_request'", WORKFLOW)

    def test_polish_preview_is_exactly_scoped_and_distinct(self):
        ref = "refs/heads/polish/companion-appearance-20261222"
        self.env["GITHUB_REF"] = ref
        outputs = self.package()
        self.assertEqual(outputs["ipa_name"], "AltCanto-Board-UI-Preview-260-1.ipa")
        self.run_step("Publish direct development IPA download")
        args = json.loads((self.root / "gh.jsonl").read_text())
        self.assertEqual(args[:4], ["release", "create", "altboard-canto-ui-preview-260-1",
                                   outputs["ipa_path"]])
        self.assertEqual(args[args.index("--target") + 1], SHA)
        self.assertIn("UI Preview", args[args.index("--title") + 1])
        self.assertIn("--prerelease", args)
        self.assertIn("--latest=false", args)
        self.assertIn(f"github.event_name == 'push' && github.ref == '{ref}' &&", WORKFLOW)
        self.assertIn("startsWith(github.event.head_commit.message, 'build: altcanto ui preview ')",
                      WORKFLOW)

    def test_translation_preview_is_exact_sha_and_never_promoted_to_latest(self):
        ref = "refs/heads/preview/altcanto-308-coherent-translation"
        self.env["GITHUB_REF"] = ref
        self.env["ALT_CANTO_BUILD_NUMBER"] = "308"
        outputs = self.package()
        self.assertEqual(outputs["ipa_name"], "AltCanto-Board-308-aaaaaaa.ipa")
        self.run_step("Publish direct development IPA download")
        args = json.loads((self.root / "gh.jsonl").read_text())
        self.assertEqual(args[:4], ["release", "create", "altcanto-board-test-308-12345-1",
                                   outputs["ipa_path"]])
        self.assertEqual(args[args.index("--target") + 1], SHA)
        self.assertIn("Translation Preview #308", args[args.index("--title") + 1])
        self.assertIn("--latest=false", args)
        self.assertIn(f"github.event_name == 'push' && github.ref == '{ref}' &&", WORKFLOW)
        self.assertIn("startsWith(github.event.head_commit.message, 'build: altcanto 308 ')", WORKFLOW)

    def test_candidate_clarity_preview_never_changes_default_release(self):
        ref = "refs/heads/preview/altcanto-312-candidate-clarity"
        self.env["GITHUB_REF"] = ref
        self.env["ALT_CANTO_BUILD_NUMBER"] = "312"
        outputs = self.package()
        self.assertEqual(outputs["ipa_name"], "AltCanto-Board-312-aaaaaaa.ipa")
        self.run_step("Publish direct development IPA download")
        args = json.loads((self.root / "gh.jsonl").read_text())
        self.assertEqual(args[:4], ["release", "create", "altcanto-board-test-312-12345-1",
                                   outputs["ipa_path"]])
        self.assertEqual(args[args.index("--target") + 1], SHA)
        self.assertIn("Candidate Clarity Preview #312", args[args.index("--title") + 1])
        self.assertIn("--prerelease", args)
        self.assertIn("--latest=false", args)
        self.assertIn(f"github.event_name == 'push' && github.ref == '{ref}' &&", WORKFLOW)
        self.assertIn("startsWith(github.event.head_commit.message, 'build: altcanto 312 ')", WORKFLOW)

    def test_language_meaning_preview_never_changes_default_release(self):
        ref = "refs/heads/preview/altcanto-313-language-meaning"
        self.env["GITHUB_REF"] = ref
        self.env["ALT_CANTO_BUILD_NUMBER"] = "313"
        outputs = self.package()
        self.assertEqual(outputs["ipa_name"], "AltCanto-Board-313-aaaaaaa.ipa")
        self.run_step("Publish direct development IPA download")
        args = json.loads((self.root / "gh.jsonl").read_text())
        self.assertEqual(args[:4], ["release", "create", "altcanto-board-test-313-12345-1",
                                   outputs["ipa_path"]])
        self.assertEqual(args[args.index("--target") + 1], SHA)
        self.assertIn("Language Meaning Preview #313", args[args.index("--title") + 1])
        self.assertIn("--prerelease", args)
        self.assertIn("--latest=false", args)
        self.assertIn(f"github.event_name == 'push' && github.ref == '{ref}' &&", WORKFLOW)
        self.assertIn("startsWith(github.event.head_commit.message, 'build: altcanto 313 ')", WORKFLOW)

    def test_typed_translation_spelling_preview_requires_exact_native_gate(self):
        ref = "refs/heads/preview/altcanto-336-typed-translation-spelling"
        self.env["GITHUB_REF"] = ref
        self.env["ALT_CANTO_BUILD_NUMBER"] = "336"
        outputs = self.package()
        self.assertEqual(outputs["ipa_name"], "AltCanto-Board-336-aaaaaaa.ipa")
        self.run_step("Publish direct development IPA download")
        args = json.loads((self.root / "gh.jsonl").read_text())
        self.assertEqual(args[:4], ["release", "create", "altcanto-board-test-336-12345-1",
                                   outputs["ipa_path"]])
        self.assertEqual(args[args.index("--target") + 1], SHA)
        self.assertIn("Typed Translation and Personal Spelling Preview #336", args[args.index("--title") + 1])
        self.assertIn("--prerelease", args)
        self.assertIn("--latest=false", args)
        self.assertIn(f"github.event_name == 'push' && github.ref == '{ref}' &&", WORKFLOW)
        self.assertIn("startsWith(github.event.head_commit.message, 'build: altcanto 336 ')", WORKFLOW)
        gate = step("Verify typed translation and personal spelling native contracts")
        self.assertIn(f"if: github.ref == '{ref}'", gate)
        for marker in ["typed-translation-smoke", "personal-spelling-smoke", "typed-localization-smoke"]:
            self.assertIn('"' + "$RUNNER_TEMP/" + marker + '"', gate)
        self.assertNotIn("continue-on-error", gate)
        self.assertLess(WORKFLOW.index("Verify typed translation and personal spelling native contracts"),
                        WORKFLOW.index("Upload IPA to this Actions run"))

    def test_missing_artifact_url_is_not_advertised(self):
        self.env["ARTIFACT_URL"] = ""
        self.run_step("Link the Actions download", succeeds=False)
        self.assertFalse((self.root / "summary").exists())


if __name__ == "__main__":
    unittest.main()
