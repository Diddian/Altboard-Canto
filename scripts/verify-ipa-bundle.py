#!/usr/bin/env python3
"""Read-only verification of the actual unsigned iPhone IPA.

Supports legacy Altboard IPAs with an emoji_catalog.tsv and the new unified
build that intentionally uses the iOS system Emoji keyboard instead.
"""
import argparse
import importlib.util
import json
import pathlib
import plistlib
import re
import sqlite3
import tempfile
import zipfile


class BundleValidationError(ValueError):
    pass


APP = "Payload/Sayboard.app/"
KEYBOARD = APP + "PlugIns/SayboardKeyboard.appex/"
EMOJI = KEYBOARD + "emoji_catalog.tsv"
UNICODE_LICENSE = KEYBOARD + "UnicodeLicense.txt"
KEY_SOUNDS = tuple(
    bundle + f"altboard-key-{kind}.wav"
    for bundle in (APP, KEYBOARD) for kind in ("typing", "modifier", "delete")
)
KEY_SOUND_GAINS = tuple(
    bundle + f"altboard-key-{kind}-calibrated.wav"
    for bundle in (APP, KEYBOARD) for kind in ("typing", "modifier", "delete")
)
SHAPES = KEYBOARD + "chinese-shapes.sqlite3"
MERGED_NOTICES = (
    KEYBOARD + "RimeStrokeLicense.txt",
    KEYBOARD + "RimeStrokeGPLv3.txt",
    KEYBOARD + "RimeStrokeNotice.txt",
)
REQUIRED = (
    APP + "Info.plist",
    KEYBOARD + "Info.plist",
    KEYBOARD + "jyutping.sqlite3",
)
INDEXES = {"idx_entries_plain", "idx_entries_compact", "idx_entries_yale", "idx_entries_sidney"}


def inspect_ipa(
    path: pathlib.Path,
    *,
    expected_sha: str | None = None,
    expected_build_number: str | None = None,
    expected_display_name: str | None = None,
    expected_primary_language: str | None = None,
    expect_native_emoji: bool = False,
    expect_emoji_catalog: bool = False,
    expect_emoji_bases: bool = False,
    expect_key_sounds: bool = False,
    expect_key_sound_gains: bool = False,
    min_entries: int = 10_000,
    min_emoji: int = 3_000,
    expect_merged_shapes: bool = False,
    min_stroke_source_entries: int = 3_000,
) -> dict:
    try:
        with zipfile.ZipFile(path) as ipa:
            names = set(ipa.namelist())
            absent = set(REQUIRED) - names
            if absent:
                raise BundleValidationError("Missing IPA payload files: " + ", ".join(sorted(absent)))
            if any(ipa.getinfo(n).file_size == 0 for n in REQUIRED):
                raise BundleValidationError("Empty required app/keyboard resource")
            if expect_merged_shapes:
                merged = (SHAPES,) + MERGED_NOTICES
                missing_merged = set(merged) - names
                if missing_merged:
                    raise BundleValidationError(
                        "Missing merged stroke resources: " + ", ".join(sorted(missing_merged))
                    )
                if any(ipa.getinfo(n).file_size == 0 for n in merged):
                    raise BundleValidationError("Empty merged stroke resource")
            if ipa.getinfo(KEYBOARD + "jyutping.sqlite3").file_size > 90_000_000:
                raise BundleValidationError("Offline SQLite resource unexpectedly large")
            if expect_native_emoji and EMOJI in names:
                raise BundleValidationError("Obsolete custom Emoji catalog present in native-Emoji IPA")
            if expect_emoji_catalog or expect_emoji_bases:
                absent_emoji = {EMOJI, UNICODE_LICENSE} - names
                if absent_emoji:
                    raise BundleValidationError("Emoji resources missing: " + ", ".join(sorted(absent_emoji)))
                if ipa.getinfo(UNICODE_LICENSE).file_size == 0:
                    raise BundleValidationError("Unicode Emoji license is empty")
            if expect_key_sounds:
                for sound in KEY_SOUNDS:
                    if sound not in names or ipa.getinfo(sound).file_size <= 44:
                        raise BundleValidationError("Keyboard sound missing or empty: " + sound)
            if expect_key_sound_gains:
                for sound in KEY_SOUND_GAINS:
                    if sound not in names or ipa.getinfo(sound).file_size <= 44:
                        raise BundleValidationError("Keyboard sound gain missing or empty: " + sound)
            app = plistlib.loads(ipa.read(APP + "Info.plist"))
            extension = plistlib.loads(ipa.read(KEYBOARD + "Info.plist"))
            if expected_display_name is not None:
                for name, bundle in (("App", app), ("Keyboard", extension)):
                    if bundle.get("CFBundleDisplayName") != expected_display_name:
                        raise BundleValidationError(f"{name} display name differs from expected")
            sha = app.get("AltboardBuildSHA")
            if not isinstance(sha, str) or not re.fullmatch("[0-9a-f]{40}", sha):
                raise BundleValidationError("App build SHA missing or malformed")
            if sha != extension.get("AltboardBuildSHA"):
                raise BundleValidationError("App/keyboard build SHA mismatch")
            if expected_sha is not None and sha != expected_sha:
                raise BundleValidationError("Built SHA differs from requested Actions commit")
            app_id = app.get("CFBundleIdentifier")
            keyboard_id = extension.get("CFBundleIdentifier")
            if not isinstance(app_id, str) or keyboard_id != app_id + ".keyboard":
                raise BundleValidationError("Keyboard extension bundle identifier is invalid")
            app_version = app.get("CFBundleVersion")
            keyboard_version = extension.get("CFBundleVersion")
            if not isinstance(app_version, str) or not re.fullmatch(
                r"[0-9]+(?:\.[0-9]+){0,2}", app_version
            ):
                raise BundleValidationError("App CFBundleVersion missing or invalid")
            if keyboard_version != app_version:
                raise BundleValidationError("App/keyboard CFBundleVersion mismatch")
            if expected_build_number is not None and app_version != expected_build_number:
                raise BundleValidationError("IPA CFBundleVersion differs from Actions run number")
            registration = extension.get("NSExtension")
            if not isinstance(registration, dict) or registration.get(
                "NSExtensionPointIdentifier"
            ) != "com.apple.keyboard-service":
                raise BundleValidationError("Keyboard NSExtension registration is invalid")
            principal = registration.get("NSExtensionPrincipalClass")
            if not isinstance(principal, str) or not principal.strip():
                raise BundleValidationError("Keyboard principal class missing")
            attributes = registration.get("NSExtensionAttributes")
            if not isinstance(attributes, dict):
                raise BundleValidationError("Keyboard NSExtensionAttributes missing")
            primary_language = attributes.get("PrimaryLanguage")
            if not isinstance(primary_language, str) or not primary_language:
                raise BundleValidationError("Keyboard PrimaryLanguage missing")
            if (expected_primary_language is not None
                    and primary_language != expected_primary_language):
                raise BundleValidationError("Keyboard PrimaryLanguage differs from expected")
            if attributes.get("IsASCIICapable") is not True:
                raise BundleValidationError("Keyboard ASCII capability is not enabled")
            with tempfile.TemporaryDirectory(prefix="altboard-ipa-qa-") as tmp:
                db_path = pathlib.Path(tmp) / "jyutping.sqlite3"
                db_path.write_bytes(ipa.read(KEYBOARD + "jyutping.sqlite3"))
                db = sqlite3.connect("file:" + str(db_path) + "?mode=ro", uri=True)
                try:
                    if db.execute("PRAGMA quick_check").fetchone() != ("ok",):
                        raise BundleValidationError("SQLite quick_check failed")
                    count = db.execute("SELECT COUNT(*) FROM entries").fetchone()[0]
                    indexes = {row[0] for row in db.execute(
                        "SELECT name FROM sqlite_master WHERE type='index'"
                    )}
                    if count < min_entries or not INDEXES.issubset(indexes):
                        raise BundleValidationError("Offline dictionary too small or required index missing")
                finally:
                    db.close()

            stroke_sources = {}
            if expect_merged_shapes:
                with tempfile.TemporaryDirectory(prefix="altboard-shape-qa-") as tmp:
                    db_path = pathlib.Path(tmp) / "chinese-shapes.sqlite3"
                    db_path.write_bytes(ipa.read(SHAPES))
                    db = sqlite3.connect("file:" + str(db_path) + "?mode=ro", uri=True)
                    try:
                        if db.execute("PRAGMA quick_check").fetchone() != ("ok",):
                            raise BundleValidationError("Merged stroke SQLite is corrupt")
                        for source in ("stroke5", "rime-stroke"):
                            count = db.execute(
                                "SELECT COUNT(*) FROM entries "
                                "WHERE method='stroke' AND source=?", (source,)
                            ).fetchone()[0]
                            if count < min_stroke_source_entries:
                                raise BundleValidationError(
                                    "Merged stroke source missing or too small: " + source
                                )
                            stroke_sources[source] = count
                        for method in ("quick", "cangjie"):
                            for variant in (3, 5):
                                count = db.execute(
                                    "SELECT COUNT(*) FROM entries "
                                    "WHERE method=? AND variant=?",
                                    (method, variant)
                                ).fetchone()[0]
                                if count < min_stroke_source_entries:
                                    raise BundleValidationError(
                                        f"Offline {method}{variant} source missing"
                                    )
                        if not db.execute(
                            "SELECT 1 FROM stroke_prefix WHERE prefix='m' LIMIT 1"
                        ).fetchone():
                            raise BundleValidationError("Precomputed stroke prefix missing")
                    finally:
                        db.close()

            emoji_count = 0
            emoji_base_groups = 0
            if EMOJI in names:
                rows = ipa.read(EMOJI).decode("utf-8").splitlines()
                base_header = "group\tname\temoji\tkeywords\tbase"
                if not rows or rows[0] not in (
                    "group\tname\temoji", "group\tname\temoji\tversion",
                    "group\tname\temoji\tkeywords", base_header
                ):
                    raise BundleValidationError("Malformed legacy Emoji catalogue")
                if expect_emoji_bases and rows[0] != base_header:
                    raise BundleValidationError("Missing canonical Emoji base metadata")
                width = len(rows[0].split("\t"))
                symbols = set()
                canonical: dict[str, tuple[str, str]] = {}
                catalog_rows = []
                for line in rows[1:]:
                    cols = line.split("\t")
                    if rows[0] == base_header:
                        required = cols[:3] + cols[4:]
                    elif rows[0].endswith("\tkeywords"):
                        required = cols[:3]
                    else:
                        required = cols
                    if len(cols) != width or not all(required) or cols[2] in symbols:
                        raise BundleValidationError("Invalid or duplicate Emoji row")
                    symbols.add(cols[2])
                    if rows[0] == base_header:
                        canonical[cols[2]] = (cols[0], cols[4])
                        catalog_rows.append((cols[0], cols[1], cols[2]))
                if rows[0] == base_header:
                    # Recompute the same canonical rule used by the resource
                    # builder (no network) instead of merely accepting any
                    # existing neutral glyph in the same category.
                    spec = importlib.util.spec_from_file_location(
                        "emoji_catalog_builder", pathlib.Path(__file__).with_name("build-emoji-catalog.py")
                    )
                    if spec is None or spec.loader is None:
                        raise BundleValidationError("Emoji base verifier unavailable")
                    builder = importlib.util.module_from_spec(spec)
                    spec.loader.exec_module(builder)
                    try:
                        expected = builder.canonical_tone_bases(catalog_rows)
                    except ValueError as error:
                        raise BundleValidationError("Invalid canonical Emoji base: " + str(error)) from error
                    if {glyph: base for glyph, (_, base) in canonical.items()} != expected:
                        raise BundleValidationError("Invalid canonical Emoji base")
                    emoji_base_groups = len(set(expected.values()))
                emoji_count = len(symbols)
                if emoji_count < min_emoji:
                    raise BundleValidationError("Legacy Emoji catalogue unexpectedly small")
            corrupt = ipa.testzip()
            if corrupt:
                raise BundleValidationError("Corrupted IPA member: " + corrupt)
            return {
                "sha": sha,
                "app_bundle": app_id,
                "keyboard_bundle": keyboard_id,
                "bundle_version": app_version,
                "primary_language": primary_language,
                "sqlite_entries": count,
                "sqlite_indexes": len(indexes),
                "emoji_mode": ("custom_extension" if expect_emoji_catalog or expect_emoji_bases else
                               ("system" if EMOJI not in names else "legacy_extension")),
                "emoji_entries": emoji_count,
                "emoji_base_groups": emoji_base_groups,
                "stroke_sources": stroke_sources,
                "ipa_bytes": path.stat().st_size,
            }
    except (OSError, zipfile.BadZipFile, sqlite3.DatabaseError, plistlib.InvalidFileException) as error:
        raise BundleValidationError(str(error)) from error


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("ipa", type=pathlib.Path)
    parser.add_argument("--expected-sha", help="Exact 40-character GitHub commit SHA")
    parser.add_argument("--expected-build-number", help="Exact GitHub Actions run number")
    parser.add_argument("--expected-display-name", help="Expected app and keyboard display name")
    parser.add_argument("--expected-primary-language", help="Keyboard registration language")
    parser.add_argument("--expect-native-emoji", action="store_true")
    parser.add_argument("--expect-emoji-catalog", action="store_true")
    parser.add_argument("--expect-emoji-bases", action="store_true",
                        help="Require validated canonical neutral RGI base metadata")
    parser.add_argument("--expect-key-sounds", action="store_true")
    parser.add_argument("--expect-key-sound-gains", action="store_true")
    parser.add_argument("--expect-merged-shapes", action="store_true")
    args = parser.parse_args()
    try:
        result = inspect_ipa(
            args.ipa, expected_sha=args.expected_sha,
            expected_build_number=args.expected_build_number,
            expected_display_name=args.expected_display_name,
            expected_primary_language=args.expected_primary_language,
            expect_native_emoji=args.expect_native_emoji,
            expect_emoji_catalog=args.expect_emoji_catalog,
            expect_emoji_bases=args.expect_emoji_bases,
            expect_key_sounds=args.expect_key_sounds,
            expect_key_sound_gains=args.expect_key_sound_gains,
            expect_merged_shapes=args.expect_merged_shapes
        )
    except BundleValidationError as error:
        parser.exit(1, "IPA INVALID: " + str(error) + "\n")
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
