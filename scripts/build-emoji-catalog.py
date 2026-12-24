#!/usr/bin/env python3
"""Create the keyboard's offline, searchable RGI emoji catalogue (Unicode Emoji 17.0).
Source: https://www.unicode.org/Public/17.0.0/emoji/emoji-test.txt
CLDR annotations: https://github.com/unicode-org/cldr/tree/release-48-2/common/annotations
Unicode data and annotations license: https://www.unicode.org/license.txt
The extension never downloads emoji data or sends emoji searches to a server.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import http.client
import pathlib
import re
import time
import urllib.error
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

CLDR_DERIVED_SOURCE = "https://raw.githubusercontent.com/unicode-org/cldr/release-48-2/common/annotationsDerived"
CLDR_TERRITORY_SOURCE = "https://raw.githubusercontent.com/unicode-org/cldr/release-48-2/common/main"
CLDR_DERIVED_CHECKSUMS = {
    "en": "d76bd041c8c9e7b00b716aff8b7d9dbf509877010e191d5efd068be2553e066e",
    "de": "c7511229fdfa1471cecba195ff4a094d70507a320e5364e0edc8ca5c72eeae09",
    "yue": "69e92a63bcedec01441bfbf2b580958e81b91740c3144673a4a3d5931b453430",
    "zh": "777acebb7c4ed103c34f5605881a2537656e0a17d9d1127518da7cd54f612bcc",
    "zh_Hant": "501e3ac6e138122f4a27d22bf85fdac3f6da590ee12a5c738f6651babaf502c6",
    "zh_Hant_HK": "7513381efa897aa5ae46305cc6043390e39efc76714128ea1bcd312a6f06b9e5",
}
CLDR_TERRITORY_CHECKSUMS = {
    "en": "67607f4c9cf57157e70564987d8ae92a9ddcd73c00a2f1cd6abf79524a969cbd",
    "de": "15dbc0a59d188b243b9bd781ae245267f700ec8cd1b1d93ed760e5dd1b3cc1c6",
    "yue": "62d7c05b042f2a3f9b885ec40f7a59ceac3ef1aa1c6a35088e69f9ac50522157",
    "zh": "b1ef8bcadcf19fa8914d9ba812a7bcec124c72fecbf4acea02e4c8bd2fe51866",
    "zh_Hant": "3af22c10d26b47fec92cbb1aeab62e057a45caf8760860dbbe6fdb548a24bc64",
    "zh_Hant_HK": "162728c65f342893ae338c93582815f146cb6deecdf3687260db13c0225c2005",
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


def territory_aliases(sources: list[bytes]) -> dict[str, set[str]]:
    """CLDR official and short region names, not an editorial country list."""
    index: dict[str, set[str]] = {}
    for data in sources:
        for node in ET.fromstring(data).findall("./localeDisplayNames/territories/territory"):
            code = node.attrib.get("type", "")
            if not re.fullmatch(r"[A-Z]{2}", code) or node.attrib.get("alt") not in (None, "short"):
                continue
            word = re.sub(r"\s+", " ", (node.text or "").strip())
            if word and word != "↑↑↑":
                index.setdefault(code, set()).add(word)
    return index


def regional_indicator_code(glyph: str) -> str | None:
    values = [ord(s) - 0x1F1E6 for s in glyph]
    if len(values) != 2 or not all(0 <= value < 26 for value in values):
        return None
    return "".join(chr(ord("A") + value) for value in values)


def localized_keyword_index(
    primary: list[bytes], derived: list[bytes], territories: list[bytes],
    rows: list[tuple[str, str, str]]
) -> dict[str, set[str]]:
    index = keyword_index(primary)
    generated = keyword_index(derived)
    regions = territory_aliases(territories)
    for _, _, glyph in rows:
        # Typing/search index the neutral entry; adding generated names for
        # thousands of skin-tone variants adds bytes without discoverability.
        if has_skin_tone(glyph):
            continue
        key = glyph.replace("\ufe0f", "")
        aliases = generated.get(key, set()) | regions.get(regional_indicator_code(glyph), set())
        if aliases:
            index.setdefault(key, set()).update(aliases)
    return index


def read_cldr_remote(url: str) -> bytes:
    """Bound retries to transient transport failures; hashes still fail closed."""
    for attempt in range(3):
        try:
            with urllib.request.urlopen(url, timeout=30) as response:
                return response.read()
        except (http.client.IncompleteRead, TimeoutError, urllib.error.URLError) as error:
            if isinstance(error, urllib.error.HTTPError) and error.code not in (408, 429, 500, 502, 503, 504):
                raise
            if attempt == 2:
                raise
            time.sleep(0.25 * (2 ** attempt))
    raise RuntimeError("CLDR read unexpectedly exhausted")


def load_keywords(directory: pathlib.Path | None, rows: list[tuple[str, str, str]]) -> dict[str, set[str]]:
    families = [
        ("annotations", CLDR_SOURCE, CLDR_CHECKSUMS, ""),
        ("annotationsDerived", CLDR_DERIVED_SOURCE, CLDR_DERIVED_CHECKSUMS, "derived"),
        ("territories", CLDR_TERRITORY_SOURCE, CLDR_TERRITORY_CHECKSUMS, "territories"),
    ]
    requests = [(family, source, locale, checksum, subdir)
                for family, source, checksums, subdir in families
                for locale, checksum in checksums.items()]

    def read(request):
        family, source, locale, checksum, subdir = request
        if directory is not None:
            data = (directory / subdir / f"{locale}.xml").read_bytes()
        else:
            data = read_cldr_remote(f"{source}/{locale}.xml")
        if hashlib.sha256(data).hexdigest() != checksum:
            raise ValueError(f"Unexpected CLDR {family} checksum for {locale}")
        return family, data

    payloads: dict[str, list[bytes]] = {family: [] for family, _, _, _ in families}
    # Independent pinned reads, bounded concurrency; deterministic aggregation.
    with ThreadPoolExecutor(max_workers=4) as executor:
        for family, data in executor.map(read, requests):
            payloads[family].append(data)
    return localized_keyword_index(payloads["annotations"], payloads["annotationsDerived"],
                                   payloads["territories"], rows)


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
    parser.add_argument("--cldr-dir", type=pathlib.Path, help="Local pinned primary XML plus derived/ and territories/ locale XML")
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
    keywords = load_keywords(args.cldr_dir, entries) if not args.input or args.cldr_dir else {}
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
