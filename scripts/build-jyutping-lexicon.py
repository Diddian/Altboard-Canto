#!/usr/bin/env python3
"""Pin yuetyam/jyutping's CC0 source and compile an indexed offline SQLite lexicon.

Upstream includes a lexicon based on Rime-Cantonese. Preserve applicable attribution:
https://github.com/rime/rime-cantonese (CC-BY 4.0). This script deliberately uses
only jyutping.txt and does not bundle ODbL jyut6ping3.maps data.
"""
import argparse
import base64
import hashlib
import itertools
import runpy
import json
import os
import pathlib
import re
import sqlite3
import time
import urllib.request

REVISION = "16bda076094abd63e0961cdc49e2b08ab4e381a3"
GIT_BLOB_SHA1 = "708236a9458ec933aa3d2b70aa372e613a7cc0b6"
UPSTREAM_FILE = "Modules/Preparing/Sources/Preparing/Resources/jyutping.txt"
DOWNLOAD_URL = f"https://raw.githubusercontent.com/yuetyam/jyutping/{REVISION}/{UPSTREAM_FILE}"
VALID_ROMANIZATION = re.compile(r"^[a-z]+[1-6](?: [a-z]+[1-6])*$")


_JYUTPING_FINALS = frozenset(
    "aa aai aau aam aan aang aap aat aak ai au am an ang ap at ak "
    "e ei eu em en eng ep et ek eoi eon eot "
    "i iu im in ing ip it ik "
    "o oi on ong ok ot ou oe oeng oek oet "
    "u ui un ung uk um up ut "
    "yu yun yut m ng".split()
)
_ONSETS = (
    "gw", "kw", "ng", "b", "p", "m", "f", "d", "t", "n", "l",
    "g", "k", "h", "z", "c", "s", "j", "w",
)
_TRADITIONAL_INITIALS = {"z": "j", "c": "ch", "j": "y"}
_YALE_FINALS = {
    "aa": "a", "oe": "eu", "oeng": "eung", "oek": "euk", "oet": "eut",
    "eoi": "eui", "eon": "eun", "eot": "eut",
}
_SIDNEY_FINALS = {
    **_YALE_FINALS,
    "oe": "euh", "eoi": "ui", "eon": "un", "eot": "ut",
    "o": "oh", "ou": "o", "u": "oo", "ui": "ooi",
    "un": "oon", "ut": "oot",
    "yu": "ue", "yun": "uen", "yut": "uet",
}

# Hong Kong onset and coda mergers: https://www.polyu.edu.hk/clc/pronunciation/
# Study and vowel contexts: https://hub.hku.hk/handle/10722/214685
_MERGED_FINALS = {source: alternate for first, second in (
    ("aan", "aang"), ("an", "ang"), ("on", "ong"),
    ("en", "eng"), ("oen", "oeng"),
    ("aat", "aak"), ("at", "ak"), ("ot", "ok"), ("et", "ek"),
) for source, alternate in ((first, second), (second, first))}
_HAN_WORD = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff\U00020000-\U000323af]+")


def _split_jyutping(jyutping: str) -> tuple[str, str]:
    plain = jyutping.rstrip("123456")
    if plain in ("m", "ng"):
        return "", plain
    for onset in _ONSETS:
        if plain.startswith(onset) and plain[len(onset):] in _JYUTPING_FINALS:
            return onset, plain[len(onset):]
    return "", plain


def _traditional_syllable(jyutping: str, finals: dict[str, str]) -> str:
    onset, final = _split_jyutping(jyutping)
    if final not in _JYUTPING_FINALS:
        return jyutping.rstrip("123456")
    prefix = _TRADITIONAL_INITIALS.get(onset, onset)
    value = finals.get(final, final)
    if onset == "j" and final.startswith("yu"):
        return (value if finals is _YALE_FINALS else "y" + value)
    return prefix + value


def yale_syllable(jyutping: str) -> str:
    """Unmarked Yale reading; open -aa maps to -a, but -aan stays -aan."""
    return _traditional_syllable(jyutping, _YALE_FINALS)


def yale_spelling(jyutping: str) -> str:
    return "".join(yale_syllable(syl) for syl in jyutping.split())


def sidney_lau_syllable(jyutping: str) -> str:
    """Tone-free Sidney Lau spelling with distinct oh, oo, ooi and euh."""
    return _traditional_syllable(jyutping, _SIDNEY_FINALS)


def sidney_lau_spelling(jyutping: str) -> str:
    return "".join(sidney_lau_syllable(syl) for syl in jyutping.split())


def tone_free_syllable_spellings(syllable: str) -> tuple[str, ...]:
    return tuple(dict.fromkeys((syllable[:-1], yale_syllable(syllable), sidney_lau_syllable(syllable))))


def mixed_phrase_aliases(word: str, romanization: str) -> list[str]:
    """Indexed cross-scheme aliases for reviewed phrases, not the upstream corpus.

    Limit mixed spellings to at most two variant syllables. This keeps search
    bounded and avoids inventing arbitrary Cantonese homophones.
    """
    syllables = romanization.split()
    if len(syllables) < 2:
        return []
    choices = [tone_free_syllable_spellings(syllable) for syllable in syllables]
    canonical = "".join(s[0] for s in choices)
    uniform = {
        canonical, yale_spelling(romanization), sidney_lau_spelling(romanization)
    }
    result = []
    seen = set()
    for parts in itertools.product(*choices):
        changes = sum(a != b for a, b in zip(parts, (c[0] for c in choices)))
        if changes > 2:
            continue
        alias = "".join(parts)
        if alias not in uniform and alias not in seen:
            seen.add(alias)
            result.append(alias)
        if word.startswith("唔") and syllables[0] == "m4":
            colloquial = "ng" + "".join(parts[1:])
            if colloquial not in seen:
                seen.add(colloquial)
                result.append(colloquial)
        if len(result) >= 128:
            break
    if word == "唔係呀嘛" and romanization == "m4 hai6 aa3 maa3":
        for legacy in ("nghaiama", "nghaiamaa", "nghaiaama", "nghaiaamaa"):
            if legacy not in seen:
                seen.add(legacy)
                result.append(legacy)
    if word == "可能" and romanization == "ho2 nang4":
        for casual in ("holang", "hohlang"):
            if casual not in seen:
                seen.add(casual)
                result.append(casual)
    return result


def negative_particle_aliases(word: str, romanization: str) -> list[str]:
    """Index colloquial ng for 唔 (m4) at any syllable boundary.

    Match the actual 唔 character and its m4 reading. Do not rewrite ng
    inside unrelated syllables such as ngaan or the English word long.
    These aliases cover the entire pinned lexicon, not just manual phrases.
    """
    syllables = romanization.split()
    if len(word) != len(syllables):
        return []
    positions = [i for i, (character, syllable) in enumerate(zip(word, syllables))
                 if character == "唔" and syllable == "m4"]
    if not positions:
        return []
    from itertools import combinations
    if len(positions) <= 5:
        subsets = [
            subset
            for count in range(1, len(positions) + 1)
            for subset in combinations(positions, count)
        ]
    else:
        subsets = [(position,) for position in positions]
        subsets.append(tuple(positions))
    seen = set()
    aliases = []
    for spell in (
        lambda syl: syl.rstrip("123456"),
        yale_syllable, sidney_lau_syllable,
    ):
        parts = [spell(syl) for syl in syllables]
        for subset in subsets:
            rewritten = parts.copy()
            for position in subset:
                rewritten[position] = "ng"
            alias = "".join(rewritten)
            if alias not in seen:
                seen.add(alias)
                aliases.append(alias)
    return aliases


def pronunciation_alternatives(syllable: str) -> list[str]:
    onset, final = _split_jyutping(syllable)
    tone = syllable[-1]
    if not onset and final == "ng":
        return ["m" + tone]
    if final not in _JYUTPING_FINALS or final in ("m", "ng"):
        return []
    spellings = []
    if onset == "n":
        spellings.append("l" + final)
    nasal_onset_context = final.startswith(("a", "o", "e")) or final in ("uk", "ung")
    if onset == "ng" and nasal_onset_context:
        spellings.append(final)
    elif not onset and nasal_onset_context:
        spellings.append("ng" + final)
    if onset in ("gw", "kw") and final in ("o", "ong", "ok"):
        spellings.append(onset[0] + final)
    if final in _MERGED_FINALS:
        spellings.append(onset + _MERGED_FINALS[final])
    return [spelling + tone for spelling in spellings]


def pronunciation_aliases(word: str, syllables: list[str], curated: bool) -> dict[str, int]:
    if len(syllables) != len(word) or not 1 <= len(word) <= 4 or not _HAN_WORD.fullmatch(word):
        return {}
    changes = [
        (index, reading)
        for index, syllable in enumerate(syllables)
        for reading in pronunciation_alternatives(syllable)
    ]
    aliases = {}
    max_edits = 2 if curated or len(word) == 2 else 1
    for edit_count in range(1, max_edits + 1):
        for edits in itertools.combinations(changes, edit_count):
            if edit_count == 2 and edits[0][0] == edits[1][0]:
                continue
            altered = syllables.copy()
            mask = 0
            for index, reading in edits:
                altered[index] = reading
                mask |= 1 << index
            aliases.setdefault("".join(altered), mask)
            # Each syllable can use a different scheme. The four-character limit bounds the product.
            choices = [tone_free_syllable_spellings(syllable) for syllable in altered]
            for parts in itertools.product(*choices):
                aliases.setdefault("".join(parts), mask)
    return aliases


def read_source(input_file: str | None) -> bytes:
    if input_file:
        return pathlib.Path(input_file).read_bytes()
    urls = [
        DOWNLOAD_URL,
        f"https://api.github.com/repos/yuetyam/jyutping/contents/{UPSTREAM_FILE}?ref={REVISION}",
    ]
    last_error: OSError | None = None
    for attempt in range(5):
        url = urls[attempt % 2]
        try:
            request = urllib.request.Request(
                url, headers={"User-Agent": "Altboard-Canto-builder"}
            )
            with urllib.request.urlopen(request, timeout=60) as response:
                data = response.read()
            if "api.github.com" in url:
                data = base64.b64decode(json.loads(data)["content"])
            return data
        except (OSError, ValueError, KeyError) as error:
            last_error = error
            if attempt < 4:
                time.sleep(min(2 ** attempt, 8))
    raise RuntimeError("Could not obtain verified pinned Cantonese lexicon") from last_error

def load_hk_japanese_index(path: pathlib.Path) -> list[tuple[str, str, str, str, str]]:
    """Reviewed HK usage, Cantonese readings only; never infer Japanese on-yomi."""
    items = []
    seen = set()
    categories = {"orthography", "media", "life", "marketing", "subculture", "food"}
    usage_levels = {"common", "community", "context"}
    for line_number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip() or line.startswith("#"):
            continue
        fields = tuple(line.split("\t"))
        if len(fields) != 5:
            raise ValueError(f"Invalid Japanese index row at line {line_number}")
        surface, romanization, domain, usage, alternative = fields
        if (not surface or surface in seen or len(surface) > 30
                or not VALID_ROMANIZATION.fullmatch(romanization)
                or len(surface) != len(romanization.split())
                or domain not in categories or usage not in usage_levels
                or not alternative):
            raise ValueError(f"Invalid Japanese loanword at line {line_number}: {surface}")
        seen.add(surface)
        items.append((surface, romanization, domain, usage, alternative))
    if len(items) < 100:
        raise ValueError("Hong Kong Japanese-influenced vocabulary index is incomplete")
    return items


# Only broad ranges benefit from avoiding the temporary priority sort. A
# high-cardinality range (at least 1024 matches) stores the same first 72 rows the
# runtime's legacy SQL returns. Small ranges keep the smaller/faster range index.
SHORT_PREFIX_COLUMNS = ("plain", "compact", "yale", "sidney")
SHORT_PREFIX_MIN_CARDINALITY = 1024
SHORT_PREFIX_LIMIT = 72
SHORT_PREFIX_MAX_LENGTH = 2


def install_short_prefix_index(db: sqlite3.Connection) -> int:
    counts: dict[tuple[int, str], int] = {}
    top: dict[tuple[int, str], list[int]] = {}
    columns = ",".join(SHORT_PREFIX_COLUMNS)
    for priority, *codes in db.execute(
        f"SELECT priority,{columns} FROM entries ORDER BY priority"
    ):
        for column_id, code in enumerate(codes):
            for length in range(1, SHORT_PREFIX_MAX_LENGTH + 1):
                prefix = code[:length]
                if len(prefix) != length or not prefix.isascii() or not prefix.isalnum():
                    continue
                key = (column_id, prefix)
                count = counts.get(key, 0) + 1
                counts[key] = count
                if count <= SHORT_PREFIX_LIMIT:
                    top.setdefault(key, []).append(priority)

    db.execute("""CREATE TABLE short_prefix_entries (
        column_id INTEGER NOT NULL,
        prefix TEXT NOT NULL,
        priority INTEGER NOT NULL,
        PRIMARY KEY (column_id, prefix, priority)
    ) WITHOUT ROWID""")
    # Startup reads only verified coverage keys, not every candidate row.
    db.execute("""CREATE TABLE short_prefix_coverage (
        column_id INTEGER NOT NULL,
        prefix TEXT NOT NULL,
        PRIMARY KEY (column_id, prefix)
    ) WITHOUT ROWID""")
    rows = 0
    for (column_id, prefix), priorities in sorted(top.items()):
        if counts[column_id, prefix] < SHORT_PREFIX_MIN_CARDINALITY:
            continue
        # Gate every generated prefix against the legacy SQL even on the full
        # upstream dictionary, not just the checked-in test fixture.
        column = SHORT_PREFIX_COLUMNS[column_id]
        legacy = [row[0] for row in db.execute(
            f"SELECT priority FROM entries WHERE {column}>=? AND {column}<? ORDER BY priority LIMIT ?",
            (prefix, prefix + "{", SHORT_PREFIX_LIMIT)
        )]
        if priorities != legacy:
            raise ValueError(f"Short-prefix ordering mismatch in {column} for {prefix}")
        db.executemany("INSERT INTO short_prefix_entries VALUES (?,?,?)",
                       ((column_id, prefix, priority) for priority in priorities))
        db.execute("INSERT INTO short_prefix_coverage VALUES (?,?)", (column_id, prefix))
        rows += len(priorities)
    return rows


def compile_database(source: bytes, output: pathlib.Path, verify_upstream: bool) -> int:
    if verify_upstream:
        digest = hashlib.sha1(b"blob " + str(len(source)).encode() + b"\0" + source).hexdigest()
        if digest != GIT_BLOB_SHA1:
            raise ValueError(f"Upstream source hash mismatch: {digest} != {GIT_BLOB_SHA1}")
    output.parent.mkdir(parents=True, exist_ok=True)
    if output.exists():
        output.unlink()
    db = sqlite3.connect(str(output))
    try:
        db.execute("PRAGMA page_size = 4096")
        db.execute("PRAGMA journal_mode = DELETE")
        db.execute("PRAGMA synchronous = OFF")
        db.execute("""CREATE TABLE entries (
            word TEXT NOT NULL,
            romanization TEXT NOT NULL,
            plain TEXT NOT NULL,
            compact TEXT NOT NULL,
            yale TEXT NOT NULL,
            sidney TEXT NOT NULL,
            initials TEXT NOT NULL,
            priority INTEGER PRIMARY KEY
        )""")
        batch = []
        mixed_batch = []
        pronunciation_batch = []
        seen = set()
        seen_aliases = set()
        count = 0
        supplemental = pathlib.Path(__file__).with_name("cantonese-phrases.tsv")
        reviewed = supplemental.read_text(encoding="utf-8").splitlines()
        rare_file = supplemental.with_name("hk-rare-cantonese.tsv")
        rare = [line for line in rare_file.read_text(encoding="utf-8").splitlines()
                if line.strip() and not line.startswith("#")]
        contemporary = supplemental.with_name("contemporary-cantonese.tsv")
        japanese = load_hk_japanese_index(supplemental.with_name("hk-japanese-loanwords.tsv"))
        lines = (
            reviewed + rare + contemporary.read_text(encoding="utf-8").splitlines()
            + [f"{word}\t{reading}" for word, reading, _, _, _ in japanese]
            + source.decode("utf-8").splitlines()
        )
        db.execute("""CREATE TABLE hk_japanese_lexicon (
            word TEXT PRIMARY KEY NOT NULL,
            romanization TEXT NOT NULL,
            domain TEXT NOT NULL,
            usage TEXT NOT NULL,
            alternative TEXT NOT NULL
        ) WITHOUT ROWID""")
        db.executemany("INSERT INTO hk_japanese_lexicon VALUES (?,?,?,?,?)", japanese)
        db.execute("""CREATE TABLE mixed_aliases (
            alias TEXT NOT NULL,
            word TEXT NOT NULL,
            romanization TEXT NOT NULL,
            priority INTEGER NOT NULL
        )""")
        db.execute("""CREATE TABLE pronunciation_aliases (
            alias TEXT NOT NULL,
            priority INTEGER NOT NULL,
            hint_mask INTEGER NOT NULL,
            PRIMARY KEY (alias, priority)
        ) WITHOUT ROWID""")
        for line_number, raw in enumerate(lines):
            fields = raw.strip().split("\t")
            if len(fields) != 2:
                continue
            word, romanization = fields
            romanization = " ".join(romanization.lower().split())
            if not word or len(word) > 30 or not VALID_ROMANIZATION.fullmatch(romanization):
                continue
            key = (word, romanization)
            if key in seen:
                continue
            seen.add(key)
            syllables = romanization.split(" ")
            plain = "".join(c for c in romanization if "a" <= c <= "z")
            compact = romanization.replace(" ", "")
            initials = "".join(s[0] for s in syllables)
            yale = yale_spelling(romanization)
            sidney = sidney_lau_spelling(romanization)
            batch.append((word, romanization, plain, compact, yale, sidney, initials, count))
            aliases = negative_particle_aliases(word, romanization)
            curated = line_number < len(reviewed) + len(rare)
            if curated:
                aliases.extend(mixed_phrase_aliases(word, romanization))
            for alias in aliases:
                key_alias = (alias, word)
                if key_alias not in seen_aliases:
                    seen_aliases.add(key_alias)
                    mixed_batch.append((alias, word, romanization, count))
            direct = {compact, plain, yale, sidney}
            pronunciation_batch.extend(
                (alias, count, mask)
                for alias, mask in pronunciation_aliases(word, syllables, curated).items()
                if alias not in direct
            )
            count += 1
            if len(batch) >= 15000:
                db.executemany("INSERT INTO entries VALUES (?,?,?,?,?,?,?,?)", batch)
                batch.clear()
                db.executemany("INSERT INTO pronunciation_aliases VALUES (?,?,?)", pronunciation_batch)
                pronunciation_batch.clear()
        if batch:
            db.executemany("INSERT INTO entries VALUES (?,?,?,?,?,?,?,?)", batch)
        if mixed_batch:
            db.executemany("INSERT INTO mixed_aliases VALUES (?,?,?,?)", mixed_batch)
        if pronunciation_batch:
            db.executemany("INSERT INTO pronunciation_aliases VALUES (?,?,?)", pronunciation_batch)
        if count < 10000 and verify_upstream:
            raise ValueError(f"Lexicon unexpectedly small: {count} entries")
        db.executescript("""
            CREATE INDEX idx_entries_word ON entries(word, priority);
            CREATE INDEX idx_entries_plain ON entries(plain, priority);
            CREATE INDEX idx_entries_compact ON entries(compact, priority);
            CREATE INDEX idx_entries_yale ON entries(yale, priority);
            CREATE INDEX idx_entries_sidney ON entries(sidney, priority);
            CREATE INDEX idx_entries_initials ON entries(initials, priority);
            CREATE INDEX idx_mixed_alias ON mixed_aliases(alias, priority);
        """)
        install_short_prefix_index(db)
        db.commit()
        db.execute("VACUUM")
        db.execute("PRAGMA optimize")
        db.commit()
        for word, romanization in [("你好", "nei5 hou2"), ("我", "ngo5"), ("食", "sik6"), ("今日", "gam1 jat6")]:
            found = db.execute("SELECT 1 FROM entries WHERE word=? AND romanization=? LIMIT 1", (word, romanization)).fetchone()
            if not found and verify_upstream:
                raise ValueError(f"Missing essential entry {word} ({romanization})")
        if verify_upstream:
            assert db.execute(
                "SELECT 1 FROM entries WHERE yale=? AND word='今日' LIMIT 1", ("gamyat",)
            ).fetchone(), "Yale gamyat must suggest 今日"
            assert db.execute(
                "SELECT 1 FROM entries WHERE sidney=? AND word='今日' LIMIT 1", ("gamyat",)
            ).fetchone(), "Sidney Lau gamyat must suggest 今日"
        print(f"Compiled {count} unique entries to {output} ({output.stat().st_size} bytes)")
        return count
    finally:
        db.close()

def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", help="Optional local fixture; upstream hash check is skipped")
    parser.add_argument("--output", default="JyutpingResources/jyutping.sqlite3")
    args = parser.parse_args()
    count = compile_database(read_source(args.input), pathlib.Path(args.output), verify_upstream=not bool(args.input))
    if not args.input and count < 10000:
        raise SystemExit("Incomplete lexicon")
    # Install the additive mixed-phonetic index at the canonical resource owner.
    # Existing fixture helper and old dictionary tables are intentionally unchanged.
    compiler = runpy.run_path(str(pathlib.Path(__file__).with_name("build-phonetic-aliases.py")))
    with sqlite3.connect(args.output) as db:
        compiler["compile_aliases"](db, require_production=not bool(args.input))
        if db.execute("PRAGMA quick_check").fetchone() != ("ok",):
            raise RuntimeError("Mixed phonetic index integrity check failed")

if __name__ == "__main__":
    main()
