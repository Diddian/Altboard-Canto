#!/bin/bash

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"

CATALOGS=$(find "$REPO_ROOT" -mindepth 1 \
  \( -name '.*' -o -name 'DerivedData' \) -prune -o \
  -name '*.xcstrings' -print)

if [ -z "$CATALOGS" ]; then
  echo "No .xcstrings files found."
  exit 0
fi

python3 - "$CATALOGS" <<'PYTHON_SCRIPT'
import json
import sys
import os


COLOR_RED = "\033[31m"
COLOR_YELLOW = "\033[33m"
COLOR_GREEN = "\033[32m"
COLOR_BOLD = "\033[1m"
COLOR_RESET = "\033[0m"


def string_units(localization):
    """Yield every stringUnit of one localization, including those nested under plural or device
    variations. A case holding neither yields an empty unit, so the caller reports it as empty."""
    variations = localization.get("variations", {})
    if "stringUnit" in localization:
        yield localization["stringUnit"]
    elif not variations:
        yield {}
    for cases in variations.values():
        if not cases:
            yield {}
        for case in cases.values():
            yield from string_units(case)


def lint_catalog(path):
    """Lint a single .xcstrings file. Returns (errors, warnings) counts."""
    rel_path = os.path.relpath(path)
    with open(path, "r", encoding="utf-8") as f:
        catalog = json.load(f)

    source_lang = catalog.get("sourceLanguage", "en")
    strings = catalog.get("strings", {})

    if not strings:
        return 0, 0

    all_languages = set()
    for key, entry in strings.items():
        localizations = entry.get("localizations", {})
        for lang in localizations:
            if lang != source_lang:
                all_languages.add(lang)

    if not all_languages:
        return 0, 0

    sorted_languages = sorted(all_languages)
    errors = 0
    warnings = 0

    for key, entry in sorted(strings.items()):
        localizations = entry.get("localizations", {})

        for lang in sorted_languages:
            if lang not in localizations:
                print(
                    f"{COLOR_RED}ERROR{COLOR_RESET}  "
                    f"{COLOR_BOLD}{rel_path}{COLOR_RESET}: "
                    f"key {COLOR_BOLD}\"{key}\"{COLOR_RESET} "
                    f"missing [{lang}] translation"
                )
                errors += 1
                continue

            units = list(string_units(localizations[lang]))

            if not units or any(unit.get("value", "") == "" for unit in units):
                print(
                    f"{COLOR_RED}ERROR{COLOR_RESET}  "
                    f"{COLOR_BOLD}{rel_path}{COLOR_RESET}: "
                    f"key {COLOR_BOLD}\"{key}\"{COLOR_RESET} "
                    f"has empty [{lang}] translation"
                )
                errors += 1

            plural = localizations[lang].get("variations", {}).get("plural")
            if plural is not None and "other" not in plural:
                print(
                    f"{COLOR_RED}ERROR{COLOR_RESET}  "
                    f"{COLOR_BOLD}{rel_path}{COLOR_RESET}: "
                    f"key {COLOR_BOLD}\"{key}\"{COLOR_RESET} "
                    f"[{lang}] plural has no \"other\" form"
                )
                errors += 1

            if any(unit.get("state", "") == "needs_review" for unit in units):
                print(
                    f"{COLOR_YELLOW}WARN {COLOR_RESET}  "
                    f"{COLOR_BOLD}{rel_path}{COLOR_RESET}: "
                    f"key {COLOR_BOLD}\"{key}\"{COLOR_RESET} "
                    f"[{lang}] state is needs_review"
                )
                warnings += 1

    return errors, warnings



def main():
    paths = sys.argv[1].splitlines()
    total_errors = 0
    total_warnings = 0

    for path in paths:
        path = path.strip()
        if not path:
            continue
        errors, warnings = lint_catalog(path)
        total_errors += errors
        total_warnings += warnings

    print()
    if total_errors == 0 and total_warnings == 0:
        print(f"{COLOR_GREEN}String catalogs OK — no issues found.{COLOR_RESET}")
    else:
        parts = []
        if total_errors > 0:
            parts.append(f"{COLOR_RED}{total_errors} error(s){COLOR_RESET}")
        if total_warnings > 0:
            parts.append(f"{COLOR_YELLOW}{total_warnings} warning(s){COLOR_RESET}")
        print(f"String catalog lint: {', '.join(parts)}")

    if total_errors > 0:
        sys.exit(1)


if __name__ == "__main__":
    main()
PYTHON_SCRIPT
