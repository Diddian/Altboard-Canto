#!/usr/bin/env python3
"""Create the keyboard's offline, searchable RGI emoji catalogue (Unicode Emoji 17.0).
Source: https://www.unicode.org/Public/17.0.0/emoji/emoji-test.txt
CLDR annotations: https://github.com/unicode-org/cldr/tree/release-48-2/common/annotations
Unicode data and annotations license: https://www.unicode.org/license.txt
The extension never downloads emoji data or sends emoji searches to a server.
"""
import argparse
import hashlib
import pathlib
import re
import urllib.request
import xml.etree.ElementTree as ET

SOURCE = "https://www.unicode.org/Public/17.0.0/emoji/emoji-test.txt"
DATA_DIR = pathlib.Path(__file__).resolve().parent / "data"
VERSION = "# Version: 17.0"
EMOJI_NAME = re.compile(r"^E[0-9]+(?:\.[0-9]+)?\s+")
CLDR_SOURCE = "https://raw.githubusercontent.com/unicode-org/cldr/release-48-2/common/annotations"
CLDR_CHECKSUMS = {
    "en": "8511aadd046fdba2f0ffe590266ced8bbf48175ad139b2675d85d7141057b235",
    "de": "12eb92612539223d4dcfaec3c45437a31a82022b1c59160873fa4d4439dd7d07",
    "yue": "61ee88df2efac3b75a16aab01d942b240471d78e27e5c8a568741f4c96f4b585",
    "zh": "92389f71659998736530c72d4dcc86e453fe0be170cde5c5ad27094cab2a2de8",
    "zh_Hant": "1aa9491be56437a69b1b9833dc84ec65a38fcce093810bf60ed64f179e5dfcd9",
    "zh_Hant_HK": "114c6ded42a386913117885b895624fa17fb469a25bbfbfa5b92916cc71bae80",
}


def keyword_index(sources: list[bytes]) -> dict[str, set[str]]:
    index: dict[str, set[str]] = {}
    for data in sources:
        for node in ET.fromstring(data).findall("./annotations/annotation"):
            if not node.text or node.text == "↑↑↑" or "cp" not in node.attrib:
                continue
            glyph = node.attrib["cp"].replace("\ufe0f", "")
            words = (re.sub(r"\s+", " ", word.strip()) for word in node.text.split("|"))
            index.setdefault(glyph, set()).update(filter(None, words))
    return index


def load_keywords(directory: pathlib.Path | None) -> dict[str, set[str]]:
    payloads = []
    for locale, checksum in CLDR_CHECKSUMS.items():
        if directory is not None:
            data = (directory / f"{locale}.xml").read_bytes()
        else:
            with urllib.request.urlopen(f"{CLDR_SOURCE}/{locale}.xml", timeout=30) as response:
                data = response.read()
        if hashlib.sha256(data).hexdigest() != checksum:
            raise ValueError(f"Unexpected CLDR annotations checksum for {locale}")
        payloads.append(data)
    return keyword_index(payloads)


def parse_catalog(source: str) -> list[tuple[str, str, str]]:
    group = ""
    rows = []
    seen = set()
    for line in source.splitlines():
        if line.startswith("# group: "):
            group = line.removeprefix("# group: ").strip()
            continue
        if ";" not in line or "#" not in line or not group:
            continue
        codepoints, rest = line.split(";", 1)
        status, description = rest.split("#", 1)
        if status.strip() != "fully-qualified":
            continue
        emoji = "".join(chr(int(item, 16)) for item in codepoints.split())
        name = EMOJI_NAME.sub("", description.strip().split(" ", 1)[1] if " " in description.strip() else "")
        if not name:
            desc = description.strip()
            pieces = desc.split(" ", 2)
            name = pieces[-1] if len(pieces) == 3 else "emoji"
        name = name.replace("\t", " ").replace("\n", " ")
        if emoji not in seen:
            rows.append((group, name, emoji))
            seen.add(emoji)
    return rows


SKIN_TONES = frozenset(range(0x1F3FB, 0x1F400))
TONE_SUFFIX = re.compile(
    r"(?:: |, )(?:light|medium-light|medium|medium-dark|dark) skin tone"
    r"(?:, (?:light|medium-light|medium|medium-dark|dark) skin tone)*$"
)


def has_skin_tone(glyph: str) -> bool:
    return any(ord(scalar) in SKIN_TONES for scalar in glyph)


def neutral_scalar_key(glyph: str) -> str:
    # RGI unmodified emoji often require FE0F; modifier forms do not.
    return "".join(s for s in glyph if ord(s) not in SKIN_TONES and s != "\ufe0f")


def canonical_tone_bases(rows: list[tuple[str, str, str]]) -> dict[str, str]:
    """Resolve every exact RGI glyph to a real neutral glyph in the same catalogue.

    The scalar key covers ordinary tone sequences. Expanded multi-person
    sequences (e.g. mixed-tone handshake) use an exact official Unicode name
    when the unmodified glyph is a shorter legacy sequence. Never invent a
    glyph by stripping modifiers/variation selectors for insertion.
    """
    neutral_by_key: dict[tuple[str, str], str] = {}
    neutral_by_name: dict[tuple[str, str], str] = {}
    for group, name, glyph in rows:
        if has_skin_tone(glyph):
            continue
        for index, key in ((neutral_by_key, (group, neutral_scalar_key(glyph))),
                           (neutral_by_name, (group, name))):
            if key in index and index[key] != glyph:
                raise ValueError(f"Ambiguous neutral emoji: {group}, {name}")
            index[key] = glyph

    result = {}
    for group, name, glyph in rows:
        if not has_skin_tone(glyph):
            result[glyph] = glyph
            continue
        neutral = neutral_by_key.get((group, neutral_scalar_key(glyph)))
        if neutral is None:
            # Expanded gender-neutral kiss/couple names spell out "person,
            # person"; their legacy base name omits that suffix.
            stem = TONE_SUFFIX.sub("", name)
            neutral = neutral_by_name.get((group, stem))
            if neutral is None and stem.endswith(": person, person"):
                neutral = neutral_by_name.get((group, stem.removesuffix(": person, person")))
        if neutral is None:
            raise ValueError(f"No unique neutral emoji for {group}, {name}")
        result[glyph] = neutral
    return result


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", help="Optional local emoji-test.txt fixture")
    parser.add_argument("--output", default="EmojiResources/emoji_catalog.tsv")
    parser.add_argument("--cldr-dir", type=pathlib.Path, help="Local copy of the pinned CLDR annotations")
    args = parser.parse_args()
    source_path = pathlib.Path(args.input) if args.input else DATA_DIR / "emoji-test-17.0.txt"
    source = source_path.read_text(encoding="utf-8")
    if not args.input and VERSION not in source:
        raise ValueError("Unexpected Unicode Emoji version")
    entries = parse_catalog(source)
    if not args.input and len(entries) < 3000:
        raise ValueError(f"Incomplete emoji catalogue: {len(entries)} entries")
    bases = canonical_tone_bases(entries)
    output = pathlib.Path(args.output)
    output.parent.mkdir(parents=True, exist_ok=True)
    keywords = load_keywords(args.cldr_dir) if not args.input or args.cldr_dir else {}
    with output.open("w", encoding="utf-8") as file:
        file.write("group\tname\temoji\tkeywords\tbase\n")
        for group, name, emoji in entries:
            annotations = " | ".join(sorted(keywords.get(emoji.replace("\ufe0f", ""), ())))
            file.write(f"{group}\t{name}\t{emoji}\t{annotations}\t{bases[emoji]}\n")
    if not args.input:
        license_text = (DATA_DIR / "UnicodeLicense.txt").read_text(encoding="utf-8")
        if "UNICODE LICENSE V3" not in license_text:
            raise ValueError("Unexpected Unicode permission notice")
        (output.parent / "UnicodeLicense.txt").write_text(
            license_text, encoding="utf-8"
        )
    print(f"Emoji catalogue: {len(entries)} fully-qualified RGI entries")


if __name__ == "__main__":
    main()
