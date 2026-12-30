#!/usr/bin/env python3
"""
build_newyale_cin.py

Clean-room, reproducible builder for `NewYale.cin` (`新耶魯`), a multi-habit
Hong Kong Cantonese `.cin` input table for KeyKeyWin (`EngineRust/src/cin.rs`,
`engine.rs`, `CinHelper.cs`).

Created by Keith Li: https://www.linkedin.com/in/keithlihk/ | https://keithli.com
Sister project: KeyKeyWin (https://github.com/keithligh/KeyKeyWin)

Uses a two-layer accommodation pipeline plus exact key-equivalence unification so
Hong Kong users can find their intended character regardless of personal
romanisation habit:
  - Layer A (1-hop spoken reading expansion, no multi-hop chaining):
      * Bidirectional initial mergers (m<->ng, n<->l, ng<->∅ on a/o/e, gw<->g and
        kw<->k before o) rendered across all Layer B schemes.
      * Bidirectional coda mergers (-ng<->-n, -k<->-t) rendered across primary
        non-Jyutping (offset 0.0) Layer B keys.
  - Layer B (six orthogonal orthographic renderers):
      1. Cantonese Yale (toneless, explicit open-`aa`, low-register `-h` tones 4-6)
      2. Sidney Lau / HK broadcaster phonetic romanisation
      3. Traditional Hong Kong personal/place-name & English-style habits (original
         clean-room historical-phonological synthesis by Keith Li reconciling the
         Continental-vowel Eitel 1877 / Dyer Ball 1883-1888 branch, the English-digraph
         1888 Standard Romanization / Chalmers 1859-1870 / Cowles 1914 & Meyer-Wempe
         1935/1947 branch, and mid-20th-century HK vowel correspondences documented by
         Kataoka & Lee 2008, Kataoka 2014, and Cheng 2014)
      4. EduHK / ILE romanisation (non-academic-`j` keys)
      5. Guangdong / Pinyin-influenced Cantonese (gw/kw->gu/ku, c/s->q/x, -aau/-au->-ao)
      6. LSHK Jyutping & academic `j-` = /j/ spellings (accommodated last in a
         dedicated lowest-priority tier behind all other schemes and 1-hop `懶音`)
  - Exact key-equivalence unification for configured sibling-key groups
    (`ngo`, `or`, `ngoh`, `ngor`, `oh`).

Copyright (c) 2026 Keith Li, MIT License (see `LICENSE`; applies to generator,
original clean-room phonological rules, and compilation).
Upstream data inputs (pinned by 40-hex Git commit SHA and verified by SHA-256):
  1. `yuetyam/jyutping` (`CC0-1.0`): `jyutping.txt`
  2. `rime/rime-cantonese` (`CC-BY-4.0`, CanCLID): `jyut6ping3.chars.dict.yaml`

Zero third-party Python dependencies (Python 3.8+ stdlib only).
"""

from __future__ import annotations

import argparse
import hashlib
import itertools
import math
import os
import pathlib
import re
import shutil
import ssl
import sys
import unicodedata
import urllib.request
from collections import defaultdict
from dataclasses import dataclass

MAX_KEYSTROKE = 12
MAX_LIGATURE_KEYS = 24
SPOKEN_INITIAL_OFFSET = -0.60
SPOKEN_CODA_OFFSET = -0.85
# Explicit 4-tier candidate ranking (`0 < 1 < 2 < 3`, lower tier wins; higher raw score wins
# within each tier) so non-Jyutping BMP/HKSCS entries strictly precede Jyutping-only / academic-`j`
# BMP/HKSCS entries, and non-Jyutping rare-plane entries strictly precede Jyutping-only rare-plane
# entries, with zero float compression, zero upward promotion, and zero interleaving.
TIER_NON_JYUTPING_BMP = 0
TIER_JYUTPING_BMP = 1
TIER_NON_JYUTPING_RARE = 2
TIER_JYUTPING_RARE = 3

CODA_MERGER_MAP: dict[str, str] = {
    "aang": "aan", "aan": "aang",
    "ang": "an", "an": "ang",
    "eng": "en", "en": "eng",
    "ing": "in", "in": "ing",
    "ong": "on", "on": "ong",
    "aak": "aat", "aat": "aak",
    "ak": "at", "at": "ak",
    "ek": "et", "et": "ek",
    "ik": "it", "it": "ik",
    "ok": "ot", "ot": "ok",
}

EQUIVALENT_KEY_GROUPS: tuple[tuple[str, ...], ...] = (
    ("ngo", "or", "ngoh", "ngor", "oh"),
)
# Empirical bimodal cutoff separating YuetYam's frequency-ranked HK Cantonese head
# (SingleRank <= 9,182) from its alphabetical Rime-import tail (SingleRank >= 23,556).
YY_ZERO_PCT_ATTESTATION_MAX_RANK = 15_000
# Colloquial HK readings empirically attested in YuetYam's head (< 15,000), >= 20 phrases, and
# CanCLID Rime's active colloquial tier (>= 5%; separating active spoken variants like 撐 caang 5% /
# 聲 seng 5% / 請 ceng 5% / 驚 geng 5% / 命 meng 5% from 3% literary alternates like 迫 baak1)
# keep their true empirical rank instead of receiving the `<= 10%` minor-reading penalty.
YY_COLLOQUIAL_MINOR_EXEMPT_MIN_PHRASES = 20
RIME_COLLOQUIAL_MINOR_EXEMPT_MIN_PCT = 5.0
# Bound BMP morphemes appearing in >= 25 YuetYam multi-character phrases (e.g. 麼 mo in 什麼/甚麼)
# receive a constituent-morpheme floor (-6.58, calibrated cleanly below top-3,500 standalone words
# like 柏 -6.351 and strictly above mid-tail glyphs like 饃 -6.665 / 蘑 -6.756 / 仫 -6.934 / 耱 -6.990).
MORPHEME_PHRASE_FLOOR_MIN_COUNT = 25
MORPHEME_PHRASE_SCORE_FLOOR = -6.58
COSTANDARD_PARITY_GAP = 0.05

YUETYAM_COMMIT = "d9bcc17fa49ae3398b68cae81e2188d568f7c614"
RIME_CANTONESE_COMMIT = "259f0e48bba840c3a2e0d117539e96937f3d89bc"

PINNED_SOURCES: dict[str, dict[str, str]] = {
    "yuetyam_jyutping": {
        "repo": "yuetyam/jyutping",
        "commit": YUETYAM_COMMIT,
        "upstream_path": "Modules/Preparing/Sources/Preparing/Resources/jyutping.txt",
        "filename": "yuetyam_jyutping.txt",
        "license": "CC0-1.0",
        "url": (
            f"https://raw.githubusercontent.com/yuetyam/jyutping/{YUETYAM_COMMIT}/"
            "Modules/Preparing/Sources/Preparing/Resources/jyutping.txt"
        ),
        "sha256": "30d6722f0c4ba651e3d9cc0ac19bb9f60d7f1b6badc8cbbdfbe5b0449a32915a",
    },
    "rime_cantonese_chars": {
        "repo": "rime/rime-cantonese",
        "commit": RIME_CANTONESE_COMMIT,
        "upstream_path": "jyut6ping3.chars.dict.yaml",
        "filename": "jyut6ping3.chars.dict.yaml",
        "license": "CC-BY-4.0",
        "url": (
            f"https://raw.githubusercontent.com/rime/rime-cantonese/{RIME_CANTONESE_COMMIT}/"
            "jyut6ping3.chars.dict.yaml"
        ),
        "sha256": "9b053a594c80eae76545bcdd83239884a49b1ba48b89ca0ab9e8daac79f33013",
    },
}

JYUTPING_INITIALS: tuple[str, ...] = (
    "ng",
    "gw",
    "kw",
    "b",
    "p",
    "m",
    "f",
    "d",
    "t",
    "n",
    "l",
    "g",
    "k",
    "h",
    "w",
    "z",
    "c",
    "s",
    "j",
)

VALID_FINALS: frozenset[str] = frozenset(
    {
        "aa", "aai", "aau", "aam", "aan", "aang", "aap", "aat", "aak",
        "a", "ai", "au", "am", "an", "ang", "ap", "at", "ak",
        "e", "ei", "eu", "em", "en", "eng", "ep", "et", "ek",
        "i", "iu", "im", "in", "ing", "ip", "it", "ik",
        "o", "oi", "ou", "om", "on", "ong", "op", "ot", "ok",
        "u", "ui", "um", "un", "ung", "up", "ut", "uk",
        "oe", "oeng", "oek", "oet",
        "eoi", "eon", "eot",
        "yu", "yun", "yut",
        "m", "ng",
    }
)

TONED_SYLLABLE_RE = re.compile(r"^([a-z]+)([1-6])$")
YALE_CODAS: tuple[str, ...] = ("ng", "m", "n", "p", "t", "k")

YUETYAM_BENZI_NORMALIZATION: dict[str, str] = {
    "\U000279a0": "呃",
    "\U00020da7": "掂",
    "爲": "為",
    "僞": "偽",
    "衆": "眾",
}

ARCHAIC_TO_STANDARD: dict[str, str] = {
    "喫": "吃",
    "个": "個",
    "爲": "為",
    "僞": "偽",
    "衆": "眾",
    "牀": "床",
    "羣": "群",
    "撑": "撐",
}

# Hong Kong co-standard pairs where corpus counts concentrated on one glyph (e.g. 恆 vs 恒生銀行).
HK_COSTANDARD_PAIRS: tuple[tuple[str, str], ...] = (
    ("恆", "恒"),
)

COMMON_HK_HKSCS_CHARS: frozenset[str] = frozenset(
    "𨋢邨埗鰂鱲𠵱𡃁𥄫𠮶𠺢𡁵𠳖𡄯"
    "嘅佢唔咗啲嘢嚟俾嗰喺咁噉乜咩哋呢晒掂呃噃喎囉㗎啫啩咪揀搵睇畀"
)

# Matches KeyKeyWin `EngineRust/src/bin/cooker.rs` lines 2299-2329.
ESSENTIAL_CANTO_CHARS: tuple[tuple[str, str, float], ...] = (
    ("我", "ngo5", -2.15), ("係", "hai6", -2.20), ("你", "nei5", -2.22), ("佢", "keoi5", -2.25),
    ("唔", "m4", -2.28), ("嘅", "ge3", -2.30), ("有", "jau5", -2.32), ("冇", "mou5", -2.35),
    ("一", "jat1", -2.25), ("日", "jat6", -2.75), ("兩", "loeng5", -2.65), ("個", "go3", -2.40),
    ("人", "jan4", -2.45), ("為", "wai4", -2.38), ("為", "wai6", -2.42),
    ("嚟", "lai4", -2.36), ("嚟", "lei4", -3.25), ("俾", "bei2", -2.42),
    ("嗰", "go2", -2.42), ("啲", "di1", -2.38), ("咗", "zo2", -2.36), ("嘢", "je5", -2.42),
    ("喺", "hai2", -2.38), ("咁", "gam2", -2.45), ("咁", "gam3", -2.48), ("乜", "mat1", -2.55),
    ("咩", "me1", -2.58), ("呢", "nei1", -2.48), ("呢", "ni1", -2.50), ("呢", "ne1", -2.55),
    ("點", "dim2", -2.52), ("解", "gaai2", -2.68), ("真", "zan1", -2.50), ("細", "sai3", -2.68),
    ("路", "lou6", -2.70), ("屋", "uk1", -2.68), ("企", "kei2", -2.72), ("依", "ji1", -2.75),
    ("家", "gaa1", -2.65), ("呃", "ngaak1", -2.85), ("呃", "ak1", -2.90),
    ("搵", "wan2", -2.65), ("睇", "tai2", -2.55), ("揀", "gaan2", -2.80), ("咪", "mai5", -2.75),
    ("過", "gwo3", -2.55), ("做", "zou6", -2.50), ("會", "wui5", -2.48), ("要", "jiu3", -2.48),
    ("同", "tung4", -2.52), ("都", "dou1", -2.42), ("就", "zau6", -2.45), ("得", "dak1", -2.48),
    ("香", "hoeng1", -2.70), ("港", "gong2", -2.68), ("講", "gong2", -2.72),
    ("廣", "gwong2", -2.85), ("東", "dung1", -2.80), ("話", "waa2", -2.78), ("該", "goi1", -2.95),
    ("晒", "saai3", -2.80), ("搭", "daap3", -3.00), ("𨋢", "lip1", -3.20), ("搞", "gaau2", -2.95),
    ("掂", "dim6", -2.85), ("張", "zoeng1", -2.95), ("學", "hok6", -2.85), ("友", "jau5", -3.00),
    ("女", "neoi5", -2.88), ("哋", "dei6", -2.65), ("本", "bun2", -2.90), ("粵", "jyut6", -3.00),
    ("語", "jyu5", -2.95), ("多", "do1", -2.60), ("謝", "ze6", -2.95), ("對", "deoi3", -2.70),
    ("住", "zyu6", -2.85), ("問", "man6", -2.85), ("題", "tai4", -2.90), ("飲", "jam2", -2.95),
    ("茶", "caa4", -2.95), ("返", "faan1", -2.75), ("工", "gung1", -2.85), ("食", "sik6", -2.75),
    ("飯", "faan6", -2.95), ("五", "ng5", -2.95), ("爸", "baa1", -3.10), ("媽", "maa1", -3.10),
    ("馬", "maa5", -3.15), ("去", "heoi3", -2.55), ("出", "ceot1", -2.70), ("水", "seoi2", -2.80),
    ("月", "jyut6", -2.80), ("電", "din6", -2.85), ("腦", "nou5", -3.05), ("好", "hou2", -2.35),
    ("大", "daai6", -2.55), ("小", "siu2", -2.70), ("中", "zung1", -2.55), ("國", "gwok3", -2.65),
    ("九", "gau2", -2.75), ("龍", "lung4", -2.85), ("新", "san1", -2.68), ("界", "gaai3", -2.82),
    ("㗎", "gaa3", -2.75), ("喎", "wo3", -2.82), ("囉", "lo1", -2.80), ("啫", "ze1", -2.85),
    ("啩", "gwaa3", -2.95), ("邨", "cyun1", -2.95), ("埗", "bou2", -3.05),
)


@dataclass(frozen=True)
class BuildStats:
    key_count: int
    unique_char_count: int
    pair_count: int
    max_key_len: int
    sha256: str


@dataclass
class RimeReadingInfo:
    tones: set[int]
    has_unweighted: bool = False
    max_explicit_pct: float | None = None

    def record(self, tone: int, explicit_pct: float | None) -> None:
        self.tones.add(tone)
        if explicit_pct is None:
            self.has_unweighted = True
        elif self.max_explicit_pct is None or explicit_pct > self.max_explicit_pct:
            self.max_explicit_pct = explicit_pct

    @property
    def is_primary(self) -> bool:
        return self.has_unweighted or (
            self.max_explicit_pct is not None and self.max_explicit_pct >= 20.0
        )

    @property
    def is_minor(self) -> bool:
        return (
            not self.has_unweighted
            and self.max_explicit_pct is not None
            and self.max_explicit_pct <= 10.0
        )

    @property
    def is_zero_only(self) -> bool:
        return not self.has_unweighted and self.max_explicit_pct == 0.0


def sha256_bytes(payload: bytes) -> str:
    return hashlib.sha256(payload).hexdigest().lower()


def sha256_file(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        while True:
            chunk = handle.read(65536)
            if not chunk:
                break
            digest.update(chunk)
    return digest.hexdigest().lower()


def build_ssl_context() -> ssl.SSLContext:
    ctx = ssl.create_default_context()
    for env_key in ("SSL_CERT_FILE", "CURL_CA_BUNDLE", "GIT_SSL_CAINFO"):
        ca_path = os.environ.get(env_key)
        if ca_path and os.path.isfile(ca_path):
            ctx.load_verify_locations(cafile=ca_path)
    return ctx


def fetch_pinned_corpus(cache_dir: pathlib.Path) -> dict[str, pathlib.Path]:
    cache_dir.mkdir(parents=True, exist_ok=True)
    ssl_ctx: ssl.SSLContext | None = None
    resolved: dict[str, pathlib.Path] = {}

    for key, spec in PINNED_SOURCES.items():
        dest_path = cache_dir / spec["filename"]
        expected_sha = spec["sha256"].lower()

        if dest_path.is_file():
            if sha256_file(dest_path) == expected_sha:
                resolved[key] = dest_path
                continue
            dest_path.unlink()

        if ssl_ctx is None:
            ssl_ctx = build_ssl_context()

        tmp_path = dest_path.with_name(dest_path.name + ".download")
        req = urllib.request.Request(
            spec["url"],
            headers={"User-Agent": "NewYale-CIN-Builder/1.0"},
        )
        try:
            with urllib.request.urlopen(req, timeout=120, context=ssl_ctx) as resp:
                with tmp_path.open("wb") as out_handle:
                    shutil.copyfileobj(resp, out_handle)
            actual_sha = sha256_file(tmp_path)
            if actual_sha != expected_sha:
                tmp_path.unlink(missing_ok=True)
                raise RuntimeError(
                    f"SHA-256 mismatch for {spec['filename']}: "
                    f"expected {expected_sha}, got {actual_sha}"
                )
            os.replace(tmp_path, dest_path)
        except Exception:
            tmp_path.unlink(missing_ok=True)
            raise

        resolved[key] = dest_path

    return resolved


def is_rejected_char(ch: str) -> bool:
    if len(ch) != 1:
        return True
    code = ord(ch)
    if code <= 0x20 or ch.isspace() or ch.isascii():
        return True
    if 0xD800 <= code <= 0xDFFF:
        return True
    if 0xE000 <= code <= 0xF8FF or code >= 0xF0000:
        return True
    if unicodedata.category(ch) in ("Cc", "Cf", "Cs", "Co", "Cn"):
        return True
    return False


def is_rare_cjk_plane(ch: str) -> bool:
    code = ord(ch)
    return (0x3400 <= code <= 0x4DBF) or code > 0xFFFF


def normalize_single_char(raw: str, apply_benzi: bool = False) -> str | None:
    if len(raw) != 1 or is_rejected_char(raw):
        return None
    mapped = YUETYAM_BENZI_NORMALIZATION.get(raw, raw) if apply_benzi else raw
    normalized = unicodedata.normalize("NFC", mapped)
    if is_rejected_char(normalized):
        return None
    return normalized


def split_init_final(base: str) -> tuple[str, str] | None:
    if not base or not base.isascii() or not base.islower():
        return None
    if base in ("m", "ng"):
        return "", base
    if base in ("hm", "hng"):
        return "h", base[1:]
    for initial in JYUTPING_INITIALS:
        if base.startswith(initial) and len(base) > len(initial):
            final = base[len(initial):]
            if final in VALID_FINALS and final not in ("m", "ng"):
                return initial, final
    if base in VALID_FINALS and base not in ("m", "ng", "yu", "yun", "yut"):
        return "", base
    return None


def split_jyutping_toned(token: str) -> tuple[str, int] | None:
    match = TONED_SYLLABLE_RE.match(token.strip().lower())
    if not match:
        return None
    base, tone_str = match.group(1), match.group(2)
    if split_init_final(base) is None:
        return None
    return base, int(tone_str)


def _merge_key_offset(bucket: dict[str, float], key: str, offset: float) -> None:
    prev = bucket.get(key)
    if prev is None or offset > prev:
        bucket[key] = offset


def _insert_yale_low_h(yale_final: str) -> str:
    for coda in YALE_CODAS:
        if yale_final.endswith(coda):
            nucleus = yale_final[: -len(coda)]
            if nucleus:
                return f"{nucleus}h{coda}"
    return f"{yale_final}h"


def _both_habitual_inits(init: str) -> tuple[str, ...]:
    """Returns deduplicated union of Yale/Sidney Lau and traditional HK initials."""
    mapping: dict[str, tuple[str, ...]] = {
        "b": ("b", "p"),
        "d": ("d", "t"),
        "g": ("g", "k"),
        "gw": ("gw", "kw"),
        "z": ("j", "ch", "ts"),
        "c": ("ch", "ts"),
        "s": ("s", "sh"),
        "j": ("y",),
    }
    return mapping.get(init, (init,))


def jyutping_to_yale_keys(base: str, tone: int) -> list[tuple[str, float]]:
    """Layer B (1): Cantonese Yale (toneless, explicit open-`aa`, low-register `-h`)."""
    results: dict[str, float] = {}
    if base in ("m", "ng", "hm", "hng"):
        _merge_key_offset(results, base, 0.0)
        if tone in (4, 5, 6):
            _merge_key_offset(results, f"{base}h", -0.35)
        return sorted(results.items())

    parts = split_init_final(base)
    if parts is None:
        raise ValueError(f"Unrecognized Jyutping base: {base!r}")
    init, fin = parts

    if init == "z":
        y_init = "j"
    elif init == "c":
        y_init = "ch"
    elif init == "j":
        y_init = "" if fin in ("yu", "yun", "yut") else "y"
    else:
        y_init = init

    y_fin_map = {
        "aa": "a",
        "oe": "eu",
        "oeng": "eung",
        "oek": "euk",
        "oet": "eut",
        "eoi": "eui",
        "eon": "eun",
        "eot": "eut",
    }
    y_fin = y_fin_map.get(fin, fin)

    _merge_key_offset(results, f"{y_init}{y_fin}", 0.0)
    if fin == "aa":
        _merge_key_offset(results, f"{y_init}aa", -0.35)
    if tone in (4, 5, 6):
        _merge_key_offset(results, f"{y_init}{_insert_yale_low_h(y_fin)}", -0.35)

    return sorted(results.items())


def jyutping_to_lshk_keys(base: str) -> list[tuple[str, float]]:
    """Layer B (6, last): LSHK Jyutping (exact toneless base, routed to last-place tier)."""
    return [(base, 0.0)]


def jyutping_to_sidney_lau_keys(base: str) -> list[tuple[str, float]]:
    """Layer B (2): Sidney Lau / Hong Kong broadcaster phonetic romanisation."""
    if base in ("m", "ng", "hm", "hng"):
        return [(base, 0.0)]

    parts = split_init_final(base)
    if parts is None:
        raise ValueError(f"Unrecognized Jyutping base: {base!r}")
    init, fin = parts

    if init == "w" and fin == "u":
        return [("oo", -0.25), ("woo", 0.0), ("wu", 0.0)]
    if init == "j" and fin == "yu":
        return [("ue", -0.25), ("yu", 0.0), ("yue", 0.0)]
    if init == "j" and fin == "yun":
        return [("uen", -0.25), ("yuen", 0.0)]
    if init == "j" and fin == "yut":
        return [("uet", -0.25), ("yuet", 0.0)]

    if init == "z":
        s_init = "j"
    elif init == "c":
        s_init = "ch"
    elif init == "j":
        s_init = "y"
    else:
        s_init = init

    fin_map: dict[str, list[tuple[str, float]]] = {
        "aa": [("a", 0.0)],
        "o": [("oh", 0.0), ("o", 0.0)],
        "ou": [("o", 0.0)],
        "u": [("oo", 0.0), ("u", 0.0)],
        "ui": [("ooi", 0.0), ("ui", 0.0)],
        "un": [("oon", 0.0), ("un", 0.0)],
        "ut": [("oot", 0.0), ("ut", 0.0)],
        "oe": [("euh", 0.0), ("eu", 0.0)],
        "oeng": [("eung", 0.0)],
        "oek": [("euk", 0.0)],
        "eoi": [("ui", 0.0)],
        "eon": [("un", 0.0)],
        "eot": [("ut", 0.0)],
        "oet": [("ut", 0.0)],
        "yu": [("ue", 0.0), ("u", -0.25)],
        "yun": [("uen", 0.0)],
        "yut": [("uet", 0.0)],
    }
    s_fins = fin_map.get(fin, [(fin, 0.0)])

    results: dict[str, float] = {}
    for s_fin, off in s_fins:
        _merge_key_offset(results, f"{s_init}{s_fin}", off)
    if init == "w" and fin in ("ui", "un", "ut"):
        _merge_key_offset(results, f"oo{fin[1:]}", -0.25)
    return sorted(results.items())


def jyutping_to_eduhk_keys(base: str) -> list[tuple[str, float]]:
    """Layer B (4): EduHK / ILE romanisation (non-academic-j keys; academic j- = /j/ routed last)."""
    if base in ("m", "ng", "hm", "hng"):
        return [(base, -0.15)]

    parts = split_init_final(base)
    if parts is None:
        raise ValueError(f"Unrecognized Jyutping base: {base!r}")
    init, fin = parts

    if init == "j":
        if fin == "yu":
            return [("y", -0.25)]
        if fin == "yun":
            return [("yn", -0.25)]
        if fin == "yut":
            return [("yt", -0.25)]
        return []

    if init == "z":
        e_init = "dz"
    elif init == "c":
        e_init = "ts"
    else:
        e_init = init

    fin_map: dict[str, tuple[str, ...]] = {
        "eoi": ("oey",),
        "eon": ("oen",),
        "eot": ("oet",),
        "oet": ("oet",),
        "yu": ("y", "yue"),
        "yun": ("yn", "yuen"),
        "yut": ("yt", "yuet"),
    }
    e_fins = fin_map.get(fin, (fin,))

    results: dict[str, float] = {}
    for e_fin in e_fins:
        _merge_key_offset(results, f"{e_init}{e_fin}", -0.15)
    return sorted(results.items())


def jyutping_to_guangdong_keys(base: str) -> list[tuple[str, float]]:
    """Layer B (5): Guangdong / Pinyin-influenced Cantonese spellings."""
    if base in ("m", "ng", "hm", "hng"):
        return []

    parts = split_init_final(base)
    if parts is None:
        raise ValueError(f"Unrecognized Jyutping base: {base!r}")
    init, fin = parts

    results: dict[str, float] = {}

    if init in ("gw", "kw"):
        g_init = "gu" if init == "gw" else "ku"
        _merge_key_offset(results, f"{g_init}{fin}", -0.25)
        if fin.startswith("aa"):
            _merge_key_offset(results, f"{g_init}{fin[1:]}", -0.25)
        if fin == "ong":
            _merge_key_offset(results, f"{g_init}ang", -0.25)

    if init in ("c", "s"):
        p_init = "q" if init == "c" else "x"
        if fin.startswith("i"):
            _merge_key_offset(results, f"{p_init}{fin}", -0.25)
        elif fin.startswith("yu"):
            _merge_key_offset(results, f"{p_init}{fin[1:]}", -0.25)

    if fin in ("aau", "au"):
        for h_init in _both_habitual_inits(init):
            _merge_key_offset(results, f"{h_init}ao", -0.25)
        if init == "z":
            _merge_key_offset(results, "zao", -0.25)

    return sorted(results.items())


def jyutping_to_hk_habitual_keys(base: str) -> list[tuple[str, float]]:
    """Layer B (3): Two-branch historical HK (Eitel/Dyer-Ball, 1888 SR, Meyer-Wempe) & English habits."""
    results: dict[str, float] = {}
    if base in ("m", "ng", "hm", "hng"):
        return [(base, 0.0)]

    parts = split_init_final(base)
    if parts is None:
        raise ValueError(f"Unrecognized Jyutping base: {base!r}")
    init, fin = parts

    # Traditional HK base rules (avoiding `yyu` or `wwoo`).
    if init == "j" and fin == "yu":
        _merge_key_offset(results, "yu", 0.0)
        _merge_key_offset(results, "yue", 0.0)
        _merge_key_offset(results, "ue", -0.35)
    elif init == "j" and fin == "yun":
        _merge_key_offset(results, "yuen", 0.0)
        _merge_key_offset(results, "uen", -0.35)
        _merge_key_offset(results, "un", -0.35)
    elif init == "j" and fin == "yut":
        _merge_key_offset(results, "yuet", 0.0)
        _merge_key_offset(results, "uet", -0.35)
    elif init == "w" and fin == "u":
        _merge_key_offset(results, "wu", 0.0)
        _merge_key_offset(results, "woo", -0.35)
        _merge_key_offset(results, "u", -0.35)
        _merge_key_offset(results, "oo", -0.35)
    else:
        if init == "b":
            hk_inits = [("p", 0.0)]
        elif init == "d":
            hk_inits = [("t", 0.0)]
        elif init == "g":
            hk_inits = [("k", 0.0)]
            if fin in ("un", "ui", "ut"):
                hk_inits.append(("kw", 0.0))
        elif init == "k":
            hk_inits = [("k", 0.0)]
            if fin in ("un", "ui", "ut"):
                hk_inits.append(("kw", -0.35))
        elif init == "gw":
            hk_inits = [("kw", 0.0)]
        elif init in ("z", "c"):
            hk_inits = [("ch", 0.0), ("ts", 0.0)]
        elif init == "s":
            hk_inits = [("s", 0.0), ("sh", 0.0)]
        elif init == "j":
            hk_inits = [("y", 0.0)]
            if fin in ("i", "iu", "ip", "ik", "im", "in", "ing", "it"):
                hk_inits.append(("", -0.35))
        else:
            hk_inits = [(init, 0.0)]

        if fin in ("aa", "a"):
            hk_fins = [("a", 0.0)]
            if init in ("", "w"):
                hk_fins.append(("ah", -0.35))
        elif fin in ("aai", "aau", "aam", "aan", "aang", "aap", "aat", "aak"):
            # Stripped Eitel/Dyer-Ball single-`a` (0.0) + 1888 SR / 1947 Meyer-Wempe long `aa` (-0.30).
            hk_fins = [(fin[1:], 0.0), (fin, -0.30)]
        elif fin in ("ai", "au", "am", "an", "ang", "ap", "at", "ak"):
            hk_fins = [(fin, 0.0)]
        elif fin == "ei":
            hk_fins = [("ei", 0.0), ("i", 0.0), ("ee", -0.35)]
        elif fin == "o":
            hk_fins = [("o", 0.0), ("oh", -0.35)]
        elif fin == "ou":
            hk_fins = [("o", 0.0)]
        elif fin == "u":
            hk_fins = [("u", 0.0), ("oo", -0.35)]
        elif fin == "ui":
            hk_fins = [("ui", 0.0), ("ooi", -0.35)]
        elif fin == "un":
            hk_fins = [("un", 0.0), ("oon", -0.35)]
        elif fin == "ung":
            hk_fins = [("ung", 0.0), ("oong", -0.35)]
        elif fin == "ut":
            hk_fins = [("ut", 0.0), ("oot", -0.35)]
        elif fin == "uk":
            hk_fins = [("uk", 0.0), ("ook", -0.35)]
        elif fin == "oe":
            hk_fins = [("eu", 0.0)]
        elif fin == "oeng":
            hk_fins = [("eung", 0.0)]
        elif fin == "oek":
            hk_fins = [("euk", 0.0)]
        elif fin == "oet":
            hk_fins = [("ut", 0.0), ("eut", -0.35)]
        elif fin == "eoi":
            hk_fins = [("ui", 0.0)]
        elif fin == "eon":
            hk_fins = [("un", 0.0)]
        elif fin == "eot":
            hk_fins = [("ut", 0.0)]
        elif fin == "yu":
            hk_fins = [("u", 0.0), ("ue", 0.0)]
        elif fin == "yun":
            hk_fins = [("uen", 0.0)]
        elif fin == "yut":
            hk_fins = [("uet", 0.0)]
        else:
            hk_fins = [(fin, 0.0)]

        for hk_init, init_pen in hk_inits:
            for hk_fin, fin_pen in hk_fins:
                _merge_key_offset(results, f"{hk_init}{hk_fin}", init_pen + fin_pen)

        # 1888 Standard Romanization & 1935/1947 Meyer-Wempe unspelt [w] before ooi/oon/oot.
        if init == "w" and fin in ("ui", "un", "ut"):
            _merge_key_offset(results, f"oo{fin[1:]}", -0.35)

    # Bounded everyday HK / surname / English-style / Meyer-Wempe spelling habits across
    # both traditional and voiced-stop (Yale/Sidney Lau) initial sets.
    habitual_final_variants: dict[str, tuple[tuple[str, float], ...]] = {
        "oi": (("oy", -0.25),),       # choy/tsoy 蔡, hoy 開, loy 來, joy 在
        "am": (("um", -0.25),),       # yum 任/飲, lum 林, gum/kum 金/咁, sum/shum 岑/心
        "ap": (("up", -0.30),),       # up 噏 (via Layer A ngap->ap), yup 入, lup 粒, gup/kup 急, sup 十
        "an": (
            ("un", -0.35),            # sun/shun 新, chun/tsun 陳/真, mun 民/文, wun 雲/尹, bun/pun 濱/賓, kwun 君/坤
            ("en", -0.45),            # sen 晨 (mid-20th-century HK code book)
        ),
        "at": (("ut", -0.35),),       # kut 吉 (Kut Shing St), put 畢, shut/sut 實, yut 日
        "ang": (("eng", -0.40),),     # heng 恆/恒/杏 (Heng On / Heng Fa Chuen), teng 鄧, tseng/cheng 曾
        "ak": (("uck", -0.40),),      # tuck 得/德 (Po Tuck St), luck 勒, chuck 側
        "au": (("ow", -0.25),),       # yow 丘/邱, chow 周, kow 九, low 劉, how 侯, ow 歐/牛
        "aai": (
            ("ai", -0.25),            # dai 大/帶/戴 (Dai Fat St), gai 解/街, bai 擺/拜
            ("ay", -0.30),            # day 大, tay 太, gay 街, fay 快
        ),
        "aau": (("au", -0.25),),      # bau 包/飽, gau 搞/教/交
        "aam": (("am", -0.25),),      # dam 啖/膽/擔, gam 減/監
        "aan": (("an", -0.25),),      # dan 但/單/蛋, ban 班/版/辦, gwan 關, gan 揀/間, jan 讚
        "aang": (("ang", -0.25),),    # bang 棚, gang 耕
        "aap": (("ap", -0.25),),      # dap 答/踏, gap 夾/甲
        "aat": (("at", -0.25),),      # bat 八, dat 達, gwat 刮
        "aak": (("ak", -0.25),),      # bak 白/百, gak 格/隔, jak 窄/責
        "ou": (("oo", -0.25),),       # soo 蘇, loo 盧, too/doo 杜/都, koo 高, moo 毛, oo 澳
        "o": (
            ("or", -0.25),            # or 柯/哦/屙 (plus 我/餓/鵝 via Layer A ng-<->∅- & equivalence)
            ("aw", -0.35),            # law 羅, haw 何, jaw 咗, gaw 哥, ngaw 我
        ),
        "ok": (("ock", -0.40),),      # lock 落/樂/駱, hock 學, kwock 郭
        "ung": (("ong", -0.45),),     # acoustic [oŋ] (Bauer & Benedict 1997): dong 東, gong 工/公, long 龍, hong 紅, jong 中, yong 用
        "uk": (("ok", -0.45),),       # acoustic [ok] (Bauer & Benedict 1997): fok 服/福, lok 六/綠, dok 讀/獨, ok 屋
        "e": (
            ("eah", -0.35),           # cheah 謝
            ("ea", -0.35),            # chea 車/謝 (Wetters 2021; Lau & de Sousa 2022)
        ),
        "ei": (("ay", -0.30),),       # may 美, kay 琪, gay 基, fay 飛, lay 嚟, day 哋, way 偉
        "ai": (("ay", -0.30),),       # lay 嚟, tay 睇, way 偉, say 細, kay 啟
        "ik": (("ick", -0.35),),      # yick 益/易/奕, chick, shick, lick
        "iu": (
            ("ew", -0.30),            # yew 姚, chew 趙, jew 照, lew 廖, sew 蕭
            ("iew", -0.30),           # chiew 趙, liew 廖, siew 蕭
        ),
        "oe": (
            ("oeh", -0.25),           # hoeh 靴, koeh 鋸, toeh 朵 (1935/1947 Meyer-Wempe & HK code book)
            ("ur", -0.30),            # hur 靴, gur 鋸, dur 朵
            ("er", -0.35),            # jer 啫, her 靴 (Wetters 2021; Lau & de Sousa 2022)
        ),
        "oeng": (
            ("eong", -0.25),          # cheong 張/昌, leong 梁, yeong 楊, heong 香
            ("oeng", -0.25),          # choeng 張, tsoeng 將, shoeng 上, yoeng 楊, koeng 強
            ("ueng", -0.30),          # shueng/sueng 想, chueng/jueng 張/長, lueng 兩/梁, yueng 羊/樣/楊, hueng 香/向
        ),
        "oek": (
            ("oek", -0.25),           # choek 著, tsoek 爵, shoek 削, yoek 約, koek 卻
            ("uek", -0.30),           # yuek 約/若, juek 着/雀, luek 略
        ),
        "i": (("ee", -0.30),),        # dee 啲, see 詩/思, chee/jee 志/知, yee 怡/意
    }
    variants = habitual_final_variants.get(fin)
    if variants is not None:
        for h_init in _both_habitual_inits(init):
            for v_fin, v_off in variants:
                _merge_key_offset(results, f"{h_init}{v_fin}", v_off)

    # Historical 19th-century [ɔm]/[ɔp] -> modern [ɐm]/[ɐp] preserved on velar, glottal,
    # and zero initials in 1888 Standard Romanization, 1935/1947 Meyer-Wempe, and Hong Kong
    # names (Hung Hom 紅磡, Wo Hop Shek 和合石, surname Kom 甘/柑, Om 庵, Op 噏 via Layer A).
    if init in ("", "g", "k", "h", "ng"):
        if fin == "am":
            for h_init in _both_habitual_inits(init):
                _merge_key_offset(results, f"{h_init}om", -0.25)
        elif fin == "ap":
            for h_init in _both_habitual_inits(init):
                _merge_key_offset(results, f"{h_init}op", -0.30)

    # Specific attested HKID / colloquial forms.
    if base in ("zi", "ci"):
        _merge_key_offset(results, "tsz", -0.25)
        _merge_key_offset(results, "tze", -0.25)
    elif base == "si":
        _merge_key_offset(results, "sze", -0.15)
        _merge_key_offset(results, "sz", -0.35)
    elif base == "ji":
        _merge_key_offset(results, "yee", -0.25)
    elif base == "joeng":
        _merge_key_offset(results, "young", -0.25)
    elif base == "di":
        _merge_key_offset(results, "d", -0.35)

    return sorted(results.items())


def expand_spoken_initial_bases(base: str) -> list[str]:
    """Layer A (initials): Strictly 1-hop HK spoken initial mergers (no chaining)."""
    if base == "m":
        return ["ng"]
    if base == "ng":
        return ["m"]
    if base in ("hm", "hng"):
        return []

    parts = split_init_final(base)
    if parts is None:
        return []
    init, fin = parts
    targets: list[str] = []

    if init == "n" and split_init_final(f"l{fin}") is not None:
        targets.append(f"l{fin}")
    elif init == "l" and split_init_final(f"n{fin}") is not None:
        targets.append(f"n{fin}")
    elif init == "ng" and fin[0] in ("a", "o", "e") and split_init_final(fin) is not None:
        targets.append(fin)
    elif (
        init == ""
        and fin[0] in ("a", "o", "e")
        and fin not in ("m", "ng")
        and split_init_final(f"ng{fin}") is not None
    ):
        targets.append(f"ng{fin}")
    elif init == "gw" and fin.startswith("o") and split_init_final(f"g{fin}") is not None:
        targets.append(f"g{fin}")
    elif init == "g" and fin.startswith("o") and split_init_final(f"gw{fin}") is not None:
        targets.append(f"gw{fin}")
    elif init == "kw" and fin.startswith("o") and split_init_final(f"k{fin}") is not None:
        targets.append(f"k{fin}")
    elif init == "k" and fin.startswith("o") and split_init_final(f"kw{fin}") is not None:
        targets.append(f"kw{fin}")

    return targets


def expand_spoken_coda_bases(base: str) -> list[str]:
    """Layer A (codas): Strictly 1-hop HK spoken -ng<->-n and -k<->-t mergers."""
    if base in ("m", "ng", "hm", "hng"):
        return []

    parts = split_init_final(base)
    if parts is None:
        return []
    init, fin = parts
    alt_fin = CODA_MERGER_MAP.get(fin)
    if alt_fin is None:
        return []
    cand = f"{init}{alt_fin}"
    if split_init_final(cand) is None:
        return []
    return [cand]


def _render_tone_invariant_layer_b(base: str) -> list[tuple[str, float]]:
    merged: dict[str, float] = {}
    for cin_key, off in (
        jyutping_to_sidney_lau_keys(base)
        + jyutping_to_eduhk_keys(base)
        + jyutping_to_guangdong_keys(base)
        + jyutping_to_hk_habitual_keys(base)
    ):
        if len(cin_key) <= MAX_KEYSTROKE:
            _merge_key_offset(merged, cin_key, off)
    return sorted(merged.items())


def _render_jyutping_last_keys(base: str) -> list[tuple[str, float]]:
    """Collects LSHK Jyutping and EduHK academic j- = /j/ keys routed to the last-place tier."""
    merged: dict[str, float] = {}
    for cin_key, off in jyutping_to_lshk_keys(base):
        if len(cin_key) <= MAX_KEYSTROKE:
            _merge_key_offset(merged, cin_key, off)
    if base == "jyu":
        _merge_key_offset(merged, "jy", -0.15)
        _merge_key_offset(merged, "jyue", -0.15)
    elif base == "jyun":
        _merge_key_offset(merged, "jyn", -0.15)
        _merge_key_offset(merged, "jyuen", -0.15)
    elif base == "jyut":
        _merge_key_offset(merged, "jyt", -0.15)
        _merge_key_offset(merged, "jyuet", -0.15)
    return sorted(merged.items())


def _candidate_tier(ch: str, is_jyutping_last: bool) -> int:
    """Assigns the explicit 4-tier priority bucket (0 < 1 < 2 < 3) for `(ch, scheme_class)`."""
    if is_rare_cjk_plane(ch) and ch not in COMMON_HK_HKSCS_CHARS:
        return TIER_JYUTPING_RARE if is_jyutping_last else TIER_NON_JYUTPING_RARE
    return TIER_JYUTPING_BMP if is_jyutping_last else TIER_NON_JYUTPING_BMP


def _is_better_rank(lhs: tuple[int, float], rhs: tuple[int, float]) -> bool:
    """Returns True when `(tier, score)` `lhs` strictly outranks `rhs`."""
    if lhs[0] != rhs[0]:
        return lhs[0] < rhs[0]
    return lhs[1] > rhs[1]


def _merge_bucket_candidate(
    bucket: dict[str, tuple[int, float]],
    ch: str,
    tier: int,
    score: float,
) -> None:
    cand = (tier, score)
    prev = bucket.get(ch)
    if prev is None or _is_better_rank(cand, prev):
        bucket[ch] = cand


def _render_primary_layer_b(base: str) -> list[str]:
    # Yale's `off == 0.0` key is tone-invariant (low-register `-h` carries `-0.35`).
    # Excludes LSHK Jyutping so Layer A coda mergers expand only across primary non-Jyutping habits.
    primary: set[str] = set()
    for cin_key, off in (
        jyutping_to_yale_keys(base, 1)
        + jyutping_to_sidney_lau_keys(base)
        + jyutping_to_hk_habitual_keys(base)
    ):
        if off == 0.0 and len(cin_key) <= MAX_KEYSTROKE:
            primary.add(cin_key)
    return sorted(primary)


def parse_explicit_pct(raw: str | None) -> float | None:
    if raw is None:
        return None
    stripped = raw.strip()
    if not stripped:
        return None
    if stripped.endswith("%"):
        stripped = stripped[:-1].strip()
    try:
        return float(stripped)
    except ValueError:
        return None


def _compute_rime_only_score(
    ch: str,
    info: RimeReadingInfo,
    in_any_yy_char: bool = True,
) -> float:
    pct = info.max_explicit_pct if info.max_explicit_pct is not None else 20.0
    pct = max(0.1, min(100.0, pct))
    # Rime's `%` column encodes intra-character reading share, not corpus frequency; cap BMP
    # characters completely absent from YuetYam below top empirical HK characters.
    if not in_any_yy_char and not is_rare_cjk_plane(ch) and ch not in COMMON_HK_HKSCS_CHARS:
        score = max(-8.8, min(-7.40, -8.6 + 1.2 * (pct / 100.0)))
    else:
        score = max(-8.6, min(-6.1, -8.4 + 2.2 * (pct / 100.0)))
    # Penalize CJK Ext-A and non-BMP rare glyphs unconditionally (matching cooker.rs:2178-2184),
    # because Rime's `%` column encodes intra-character reading share, not corpus frequency.
    if is_rare_cjk_plane(ch) and ch not in COMMON_HK_HKSCS_CHARS:
        score = max(-9.5, min(-8.4, score - 2.40))
    return score


def _unify_equivalent_key_groups(
    buckets: dict[str, dict[str, tuple[int, float]]],
) -> None:
    """Assigns the best-(tier, score) candidate union to every key inside each equivalence group."""
    for group in EQUIVALENT_KEY_GROUPS:
        merged: dict[str, tuple[int, float]] = {}
        for key in group:
            for ch, ranked in buckets.get(key, {}).items():
                _merge_bucket_candidate(merged, ch, ranked[0], ranked[1])
        if merged:
            for key in group:
                buckets[key] = dict(merged)


def _apply_archaic_variant_guard(
    buckets: dict[str, dict[str, tuple[int, float]]],
) -> None:
    for candidates in buckets.values():
        if len(candidates) < 2:
            continue
        for archaic, standard in ARCHAIC_TO_STANDARD.items():
            if archaic in candidates and standard in candidates:
                if _is_better_rank(candidates[archaic], candidates[standard]):
                    candidates[standard] = candidates[archaic]
                s_tier, s_score = candidates[standard]
                a_tier, a_score = candidates[archaic]
                cap = s_score - 1.25
                if a_tier == s_tier and a_score > cap:
                    candidates[archaic] = (a_tier, cap)
        for left, right in HK_COSTANDARD_PAIRS:
            if left in candidates and right in candidates:
                l_tier, l_score = candidates[left]
                r_tier, r_score = candidates[right]
                best_tier = min(l_tier, r_tier)
                peak = max(
                    sc for tr, sc in ((l_tier, l_score), (r_tier, r_score)) if tr == best_tier
                )
                floor = peak - COSTANDARD_PARITY_GAP
                if l_tier > best_tier or l_score < floor:
                    candidates[left] = (best_tier, floor)
                if r_tier > best_tier or r_score < floor:
                    candidates[right] = (best_tier, floor)


def render_cin_bytes(
    yuetyam_path: pathlib.Path,
    rime_chars_path: pathlib.Path,
) -> tuple[bytes, BuildStats]:
    pair_yy_rank: dict[tuple[str, str], int] = {}
    best_yy_rank: dict[str, int] = {}
    yy_phrase_pair_counts: dict[tuple[str, str], int] = defaultdict(int)
    pair_tones: dict[tuple[str, str], set[int]] = defaultdict(set)
    unrecognized_single_tokens: set[str] = set()

    # 1. Ingest YuetYam single-character rows in empirical Cantonese frequency order, and count
    #    constituent (char, jyutping_base) occurrences in 2..=6-char rows for morpheme/colloquial attestation.
    single_rank = 0
    with yuetyam_path.open("r", encoding="utf-8-sig") as handle:
        for raw_line in handle:
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue
            parts = line.split("\t") if "\t" in line else line.split()
            if len(parts) < 2:
                continue
            word = parts[0].strip()
            syl_tokens = parts[1].split() if "\t" in line else parts[1:]
            if len(word) != 1:
                if 2 <= len(word) <= 6 and len(syl_tokens) == len(word):
                    parsed_pairs: list[tuple[str, str]] = []
                    all_ok = True
                    for raw_ch, tok in zip(word, syl_tokens):
                        norm_c = normalize_single_char(raw_ch, apply_benzi=True)
                        parsed = split_jyutping_toned(tok)
                        if norm_c is None or parsed is None:
                            all_ok = False
                            break
                        parsed_pairs.append((norm_c, parsed[0]))
                    if all_ok:
                        for p_key in parsed_pairs:
                            yy_phrase_pair_counts[p_key] += 1
                continue
            ch = normalize_single_char(word, apply_benzi=True)
            if ch is None:
                continue
            if len(syl_tokens) != 1:
                continue
            parsed = split_jyutping_toned(syl_tokens[0])
            if parsed is None:
                if TONED_SYLLABLE_RE.match(syl_tokens[0].strip().lower()):
                    unrecognized_single_tokens.add(syl_tokens[0].strip().lower())
                continue
            base, tone = parsed
            pair_key = (ch, base)
            if pair_key not in pair_yy_rank:
                pair_yy_rank[pair_key] = single_rank
            if ch not in best_yy_rank:
                best_yy_rank[ch] = single_rank
            pair_tones[pair_key].add(tone)
            single_rank += 1

    # 2. Ingest Rime Cantonese single-character readings and optional weights.
    rime_info: dict[tuple[str, str], RimeReadingInfo] = {}
    rime_ligatures: list[tuple[str, list[tuple[str, int]], float | None]] = []

    in_body = False
    with rime_chars_path.open("r", encoding="utf-8-sig") as handle:
        for raw_line in handle:
            line = raw_line.strip()
            if not in_body:
                if line == "...":
                    in_body = True
                continue
            if not line or line.startswith("#"):
                continue
            cols = line.split("\t")
            if len(cols) < 2:
                continue
            ch = normalize_single_char(cols[0].strip(), apply_benzi=False)
            if ch is None:
                continue
            explicit_pct = parse_explicit_pct(cols[2]) if len(cols) >= 3 else None
            reading_tokens = cols[1].strip().split()
            if not reading_tokens:
                continue

            if len(reading_tokens) == 1:
                tok = reading_tokens[0]
                parsed = split_jyutping_toned(tok)
                if parsed is None:
                    if TONED_SYLLABLE_RE.match(tok.lower()):
                        unrecognized_single_tokens.add(tok.lower())
                    continue
                base, tone = parsed
                pair_key = (ch, base)
                info = rime_info.get(pair_key)
                if info is None:
                    info = RimeReadingInfo(tones=set())
                    rime_info[pair_key] = info
                info.record(tone, explicit_pct)
                if explicit_pct != 0.0:
                    pair_tones[pair_key].add(tone)
            else:
                parsed_seq: list[tuple[str, int]] = []
                valid_seq = True
                for tok in reading_tokens:
                    parsed = split_jyutping_toned(tok)
                    if parsed is None:
                        valid_seq = False
                        if TONED_SYLLABLE_RE.match(tok.lower()):
                            unrecognized_single_tokens.add(tok.lower())
                        break
                    parsed_seq.append(parsed)
                if valid_seq:
                    rime_ligatures.append((ch, parsed_seq, explicit_pct))

    if not in_body:
        raise RuntimeError(
            f"Rime dictionary frontmatter terminator '...' not found in {rime_chars_path}"
        )

    if unrecognized_single_tokens:
        sample = ", ".join(sorted(unrecognized_single_tokens)[:20])
        raise RuntimeError(f"Unrecognized Jyutping syllables encountered: {sample}")

    # 3. Record essential baseline floor (matching KeyKeyDbCooker).
    essential_floor: dict[tuple[str, str], float] = {}
    for raw_ch, toned, floor_score in ESSENTIAL_CANTO_CHARS:
        ch = normalize_single_char(raw_ch, apply_benzi=False)
        parsed = split_jyutping_toned(toned)
        if ch is None or parsed is None:
            raise RuntimeError(f"Invalid ESSENTIAL_CANTO_CHARS entry: {(raw_ch, toned)!r}")
        base, tone = parsed
        pair_key = (ch, base)
        prev = essential_floor.get(pair_key)
        if prev is None or floor_score > prev:
            essential_floor[pair_key] = floor_score
        pair_tones[pair_key].add(tone)

    # 4. Score all valid (char, jyutping_base) pairs and expand via Layer A -> Layer B.
    all_pairs = set(pair_yy_rank.keys()) | set(rime_info.keys()) | set(essential_floor.keys())
    buckets: dict[str, dict[str, tuple[int, float]]] = defaultdict(dict)
    inv_cache: dict[str, list[tuple[str, float]]] = {}
    jp_last_cache: dict[str, list[tuple[str, float]]] = {}
    primary_cache: dict[str, list[str]] = {}
    yale_cache: dict[tuple[str, int], list[tuple[str, float]]] = {}

    def get_inv(cand: str) -> list[tuple[str, float]]:
        cached = inv_cache.get(cand)
        if cached is None:
            cached = _render_tone_invariant_layer_b(cand)
            inv_cache[cand] = cached
        return cached

    def get_jp_last(cand: str) -> list[tuple[str, float]]:
        cached = jp_last_cache.get(cand)
        if cached is None:
            cached = _render_jyutping_last_keys(cand)
            jp_last_cache[cand] = cached
        return cached

    def get_primary(cand: str) -> list[str]:
        cached = primary_cache.get(cand)
        if cached is None:
            cached = _render_primary_layer_b(cand)
            primary_cache[cand] = cached
        return cached

    def get_yale(cand: str, tone: int) -> list[tuple[str, float]]:
        cache_key = (cand, tone)
        cached = yale_cache.get(cache_key)
        if cached is None:
            cached = [
                (k, off) for k, off in jyutping_to_yale_keys(cand, tone) if len(k) <= MAX_KEYSTROKE
            ]
            yale_cache[cache_key] = cached
        return cached

    for pair_key in all_pairs:
        ch, base = pair_key
        rc = rime_info.get(pair_key)
        in_yy = pair_key in pair_yy_rank
        in_essential = pair_key in essential_floor

        is_yy_attested = in_yy and pair_yy_rank[pair_key] < YY_ZERO_PCT_ATTESTATION_MAX_RANK
        if rc is not None and rc.is_zero_only and not is_yy_attested and not in_essential:
            continue

        if in_yy:
            eff_rank = pair_yy_rank[pair_key]
            if rc is not None and rc.is_primary:
                eff_rank = min(eff_rank, max(best_yy_rank[ch], 1500))
            base_score = max(-8.8, min(-2.10, -2.10 - 1.25 * math.log10(eff_rank + 1.0)))
            # Penalize non-exempt CJK Ext-A/non-BMP glyphs in YuetYam (matching cooker.rs:2043-2049).
            if is_rare_cjk_plane(ch) and ch not in COMMON_HK_HKSCS_CHARS:
                base_score = max(-9.5, min(-8.2, base_score - 2.20))
            is_yy_colloquial_attested = (
                rc is not None
                and rc.max_explicit_pct is not None
                and rc.max_explicit_pct >= RIME_COLLOQUIAL_MINOR_EXEMPT_MIN_PCT
                and eff_rank < YY_ZERO_PCT_ATTESTATION_MAX_RANK
                and yy_phrase_pair_counts.get(pair_key, 0) >= YY_COLLOQUIAL_MINOR_EXEMPT_MIN_PHRASES
            )
            if rc is not None and rc.is_minor and not is_yy_colloquial_attested:
                base_score -= 1.50
        elif rc is not None:
            base_score = _compute_rime_only_score(ch, rc, in_any_yy_char=(ch in best_yy_rank))
        else:
            base_score = essential_floor[pair_key]

        if (
            0x4E00 <= ord(ch) <= 0x9FFF
            and not is_rare_cjk_plane(ch)
            and yy_phrase_pair_counts.get(pair_key, 0) >= MORPHEME_PHRASE_FLOOR_MIN_COUNT
        ):
            base_score = max(base_score, MORPHEME_PHRASE_SCORE_FLOOR)

        if in_essential and essential_floor[pair_key] > base_score:
            base_score = essential_floor[pair_key]

        tones = pair_tones.get(pair_key)
        if not tones:
            raise RuntimeError(f"Missing tones for surviving reading pair: {pair_key!r}")

        sorted_tones = sorted(tones)
        non_jp_tier = _candidate_tier(ch, is_jyutping_last=False)
        jp_last_tier = _candidate_tier(ch, is_jyutping_last=True)

        # Canonical reading + 1-hop Layer A spoken initial expansions -> all Layer B renderers.
        # Tone-invariant renderers run once per candidate base; only Yale low-register `-h` uses tones.
        # LSHK Jyutping and academic `j-` = /j/ keys emit into the lower-priority `jp_last_tier`.
        for cand, layer_offset in [(base, 0.0)] + [
            (alt, SPOKEN_INITIAL_OFFSET) for alt in expand_spoken_initial_bases(base)
        ]:
            cand_score = base_score + layer_offset
            for cin_key, offset in get_inv(cand):
                _merge_bucket_candidate(buckets[cin_key], ch, non_jp_tier, cand_score + offset)
            for tone in sorted_tones:
                for cin_key, offset in get_yale(cand, tone):
                    _merge_bucket_candidate(buckets[cin_key], ch, non_jp_tier, cand_score + offset)
            for cin_key, offset in get_jp_last(cand):
                _merge_bucket_candidate(buckets[cin_key], ch, jp_last_tier, cand_score + offset)

        # 1-hop Layer A spoken coda expansions -> primary non-Jyutping (off == 0.0) Layer B keys only.
        for cand in expand_spoken_coda_bases(base):
            cand_score = base_score + SPOKEN_CODA_OFFSET
            for cin_key in get_primary(cand):
                _merge_bucket_candidate(buckets[cin_key], ch, non_jp_tier, cand_score)

    # 5. Multi-syllable single-character ligatures (e.g. 呎, 吋, 嗧, 瓩).
    # Union pure-scheme primary Cartesian products separately (no mixed-scheme keys),
    # placing LSHK Jyutping ligatures last in the demoted Jyutping tier.
    for ch, parsed_seq, explicit_pct in rime_ligatures:
        if explicit_pct == 0.0:
            continue
        info = RimeReadingInfo(
            tones={parsed_seq[0][1]},
            has_unweighted=(explicit_pct is None),
            max_explicit_pct=explicit_pct,
        )
        lig_score = _compute_rime_only_score(ch, info) - 0.10

        yale_per_syl: list[list[str]] = []
        lau_per_syl: list[list[str]] = []
        hk_per_syl: list[list[str]] = []
        lshk_per_syl: list[list[str]] = []
        for base, tone in parsed_seq:
            yale_per_syl.append(
                sorted({k for k, off in jyutping_to_yale_keys(base, tone) if off == 0.0})
            )
            lau_per_syl.append(
                sorted({k for k, off in jyutping_to_sidney_lau_keys(base) if off == 0.0})
            )
            hk_per_syl.append(
                sorted({k for k, off in jyutping_to_hk_habitual_keys(base) if off == 0.0})
            )
            lshk_per_syl.append(
                sorted({k for k, _off in jyutping_to_lshk_keys(base)})
            )

        non_jp_joined: list[str] = []
        jp_only_joined: list[str] = []
        seen_joined: set[str] = set()
        for scheme_per_syl in (yale_per_syl, lau_per_syl, hk_per_syl):
            for combo in itertools.product(*scheme_per_syl):
                joined = "".join(combo)
                if len(joined) <= MAX_KEYSTROKE and joined not in seen_joined:
                    seen_joined.add(joined)
                    non_jp_joined.append(joined)
                    if len(seen_joined) >= MAX_LIGATURE_KEYS:
                        break
            if len(seen_joined) >= MAX_LIGATURE_KEYS:
                break

        if len(seen_joined) < MAX_LIGATURE_KEYS:
            for combo in itertools.product(*lshk_per_syl):
                joined = "".join(combo)
                if len(joined) <= MAX_KEYSTROKE and joined not in seen_joined:
                    seen_joined.add(joined)
                    jp_only_joined.append(joined)
                    if len(seen_joined) >= MAX_LIGATURE_KEYS:
                        break

        lig_non_jp_tier = _candidate_tier(ch, is_jyutping_last=False)
        lig_jp_last_tier = _candidate_tier(ch, is_jyutping_last=True)
        for joined in non_jp_joined:
            _merge_bucket_candidate(buckets[joined], ch, lig_non_jp_tier, lig_score)
        for joined in jp_only_joined:
            _merge_bucket_candidate(buckets[joined], ch, lig_jp_last_tier, lig_score)

    # 6. Unify exact key-equivalence groups before archaic/Simplified-leakage capping.
    _unify_equivalent_key_groups(buckets)
    _apply_archaic_variant_guard(buckets)

    # 7. Serialize deterministically for KeyKeyWin (`cin.rs` + `CinHelper.cs`).
    lines: list[str] = [
        "%gen_inp",
        "#",
        "# NewYale.cin: 新耶魯 Multi-Habit Hong Kong Cantonese Table for KeyKeyWin",
        "# Created by Keith Li, follow me on LinkedIn (https://www.linkedin.com/in/keithlihk/) or https://keithli.com",
        "# Sister project: KeyKeyWin (https://github.com/keithligh/KeyKeyWin)",
        "#",
        "# License & Attribution Notice:",
        "#   - Generator, clean-room phonological rules, and compilation:",
        "#     Copyright (c) 2026 Keith Li (MIT License).",
        "#     Original clean-room historical-phonological synthesis referencing Eitel (1877),",
        "#     Dyer Ball (1888), 1888 Standard Romanization, Meyer-Wempe (1947), Huang & Kok (1958),",
        "#     Sidney Lau (1977), Bauer & Benedict (1997), and Cantonese linguistics scholarship",
        "#     (Kataoka & Lee 2008; Kataoka 2014; Cheng 2014; Wetters 2021; Lau & de Sousa 2022);",
        "#     zero tables copied.",
        "#     (Downstream redistribution of NewYale.cin as Adapted Material remains",
        "#     subject to the CC-BY-4.0 attribution terms below.)",
        "#   - Baseline Hong Kong character hygiene constants adapted from keithligh/KeyKeyWin",
        "#     (MIT License, Copyright (c) 2026 KeyKeyWin Contributors).",
        "#   - Upstream Corpus 1 (CC0-1.0, Public Domain Dedication):",
        f"#       yuetyam/jyutping @ {YUETYAM_COMMIT}",
        "#       Modules/Preparing/Sources/Preparing/Resources/jyutping.txt",
        f"#       SHA-256: {PINNED_SOURCES['yuetyam_jyutping']['sha256']}",
        "#       https://creativecommons.org/publicdomain/zero/1.0/",
        "#   - Upstream Corpus 2 (CC-BY-4.0):",
        f"#       rime/rime-cantonese @ {RIME_CANTONESE_COMMIT}",
        "#       https://github.com/rime/rime-cantonese",
        "#       jyut6ping3.chars.dict.yaml",
        f"#       SHA-256: {PINNED_SOURCES['rime_cantonese_chars']['sha256']}",
        "#       Attribution: Cantonese Computational Linguistics Infrastructure Development",
        "#       Workgroup (CanCLID) and Rime Cantonese contributors. No endorsement is implied.",
        "#       https://creativecommons.org/licenses/by/4.0/",
        "#       Changes made: filtered single-character Jyutping readings, ranked by",
        "#       reading-specific Cantonese frequency, and mapped via clean-room MIT",
        "#       phonological rules into unified multi-habit Cantonese keys.",
        "#",
        "%ename NewYale",
        "%cname 新耶魯",
        "%tcname 新耶魯",
        "%scname 新耶鲁",
        "%encoding UTF-8",
        "%selkey 1234567890",
        "%auto_compose true",
        f"%max_keystroke {MAX_KEYSTROKE}",
        "%keyname begin",
    ]

    for code in range(ord("a"), ord("z") + 1):
        letter = chr(code)
        lines.append(f"{letter} {letter}")

    lines.append("%keyname end")
    lines.append("%chardef begin")

    unique_chars: set[str] = set()
    key_count = 0
    pair_count = 0
    max_key_len = 0

    for cin_key in sorted(buckets.keys()):
        candidates = buckets[cin_key]
        if not candidates:
            continue
        key_count += 1
        if len(cin_key) > max_key_len:
            max_key_len = len(cin_key)
        ordered = sorted(
            candidates.items(),
            key=lambda item: (
                item[1][0],
                -item[1][1],
                best_yy_rank.get(item[0], 999_999),
                ord(item[0]),
            ),
        )
        for ch, _ranked in ordered:
            lines.append(f"{cin_key}\t{ch}")
            unique_chars.add(ch)
            pair_count += 1

    lines.append("%chardef end")
    payload = ("\n".join(lines) + "\n").encode("utf-8")
    stats = BuildStats(
        key_count=key_count,
        unique_char_count=len(unique_chars),
        pair_count=pair_count,
        max_key_len=max_key_len,
        sha256=sha256_bytes(payload),
    )
    return payload, stats


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    repo_root = pathlib.Path(__file__).resolve().parent
    parser = argparse.ArgumentParser(
        description="Build or verify NewYale.cin (新耶魯) for KeyKeyWin from pinned corpora."
    )
    parser.add_argument(
        "--output",
        type=pathlib.Path,
        default=repo_root / "NewYale.cin",
        help="Destination `.cin` path (default: ./NewYale.cin).",
    )
    parser.add_argument(
        "--cache-dir",
        type=pathlib.Path,
        default=repo_root / ".cache" / "corpus",
        help="Local cache directory for SHA-256-verified upstream corpora.",
    )
    parser.add_argument(
        "--verify",
        action="store_true",
        help="Rebuild in memory and assert byte-for-byte identity with --output.",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    corpus_paths = fetch_pinned_corpus(args.cache_dir)
    expected_bytes, stats = render_cin_bytes(
        corpus_paths["yuetyam_jyutping"],
        corpus_paths["rime_cantonese_chars"],
    )

    if args.verify:
        if not args.output.is_file():
            print(f"[NewYale] ERROR: Missing output file {args.output}", file=sys.stderr)
            return 1
        actual_bytes = args.output.read_bytes()
        if actual_bytes != expected_bytes:
            print(
                f"[NewYale] ERROR: {args.output} differs from deterministic rebuild "
                f"(disk={sha256_bytes(actual_bytes)}, expected={stats.sha256})",
                file=sys.stderr,
            )
            return 1
        print(
            f"[NewYale] VERIFIED byte-for-byte: {args.output} "
            f"(keys={stats.key_count:,}, chars={stats.unique_char_count:,}, "
            f"pairs={stats.pair_count:,}, max_key={stats.max_key_len}, "
            f"bytes={len(expected_bytes):,}, sha256={stats.sha256})"
        )
        return 0

    args.output.parent.mkdir(parents=True, exist_ok=True)
    tmp_out = args.output.with_name(args.output.name + ".tmp")
    try:
        tmp_out.write_bytes(expected_bytes)
        os.replace(tmp_out, args.output)
    finally:
        tmp_out.unlink(missing_ok=True)

    print(
        f"[NewYale] Wrote {args.output} "
        f"(keys={stats.key_count:,}, chars={stats.unique_char_count:,}, "
        f"pairs={stats.pair_count:,}, max_key={stats.max_key_len}, "
        f"bytes={len(expected_bytes):,}, sha256={stats.sha256})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
