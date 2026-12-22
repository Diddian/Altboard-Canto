#!/usr/bin/env python3
"""Offline scoring for AltCanto transcripts. This tool neither runs ASR nor reads audio."""
import argparse
from collections import defaultdict
import json
import math
from pathlib import Path
import re
import sys
import unicodedata as ud


LANGS = {"yue-HK": "cer", "zh-Hant": "cer", "zh-Hans": "cer", "en": "wer", "de": "wer"}
KINDS = {"speech", "code_switch", "silence"}
IDENT = re.compile(r"[A-Za-z0-9][A-Za-z0-9._+@:-]{0,127}\Z")
WORD = re.compile(r"[^\W_]+(?:['’][^\W_]+)*", re.UNICODE)


def is_han(char):
    name = ud.name(char, "")
    return name.startswith(("CJK UNIFIED IDEOGRAPH-", "CJK COMPATIBILITY IDEOGRAPH-")) or char in "〇々〻"


def tokens(text, metric):
    text = ud.normalize("NFC", text)
    if metric == "cer":
        return [char for char in text if not char.isspace()
                and ud.category(char)[0] not in ("P", "Z", "C")]
    text = text.lower().replace("’", "'")
    if metric == "wer":
        return WORD.findall(text)
    # Padding splits adjacent Han and Latin without requiring spaces in the transcript.
    expanded = "".join(f" {char} " if is_han(char) else char for char in text)
    return WORD.findall(expanded)


def distance(ref, hyp):
    previous = list(range(len(hyp) + 1))
    for i, expected in enumerate(ref, start=1):
        row = [i]
        for j, actual in enumerate(hyp, start=1):
            row.append(min(row[-1] + 1, previous[j] + 1, previous[j - 1] + (expected != actual)))
        previous = row
    return previous[-1]


def validate(row):
    required = ("sample_id", "engine", "language", "kind", "reference", "raw", "delivered")
    if not isinstance(row, dict) or any(not isinstance(row.get(k), str) for k in required):
        raise ValueError("expected string fields: " + ", ".join(required))
    if not IDENT.fullmatch(row["engine"]) or not IDENT.fullmatch(row["sample_id"]):
        raise ValueError("engine and sample_id must be opaque identifiers of 1–128 safe characters")
    lang, kind = row["language"], row["kind"]
    if lang not in LANGS or kind not in KINDS:
        raise ValueError("unsupported language or kind (see schema)")
    status = row.get("status", "ok")
    if status not in ("ok", "no_speech", "error"):
        raise ValueError("status must be ok, no_speech or error")
    if status != "ok" and (row["raw"].strip() or row["delivered"].strip()):
        raise ValueError("non-ok status requires empty raw and delivered fields")
    if kind == "silence":
        if row["reference"].strip():
            raise ValueError("silence clips must have an empty reference")
    else:
        metric = LANGS[lang]
        if kind == "code_switch":
            ref = row["reference"]
            if lang != "yue-HK" or not any(is_han(c) for c in ref) or not re.search(r"[A-Za-z]", ref):
                raise ValueError("code_switch clips must be yue-HK with both Han and English in the reference")
            metric = "mer"
        if not tokens(row["reference"], metric):
            raise ValueError("speech reference must contain scoreable text")
    timings = row.get("latency_ms", {})
    if not isinstance(timings, dict) or any(k not in ("cold", "warm") for k in timings):
        raise ValueError("latency_ms accepts only cold/warm lists")
    if status != "ok" and any(timings.values()):
        raise ValueError("timings must describe successful observations only")
    for reps in timings.values():
        if not isinstance(reps, list) or any(
            isinstance(v, bool) or not isinstance(v, (float, int))
            or not math.isfinite(v) or v < 0 for v in reps
        ):
            raise ValueError("latency observations must be finite nonnegative numbers")
    return row


def load(lines):
    rows, seen, fixtures = [], set(), {}
    for number, line in enumerate(lines, start=1):
        if not line.strip():
            continue
        try:
            row = validate(json.loads(line))
            clip = row["language"], row["sample_id"]
            pair = row["engine"], clip
            label = row["reference"], row["kind"]
            if pair in seen:
                raise ValueError("duplicate observation; keep latency repeats in latency_ms")
            if clip in fixtures and fixtures[clip] != label:
                raise ValueError("reference or kind differs between engines for one clip")
            seen.add(pair)
            fixtures[clip] = label
            rows.append(row)
        except json.JSONDecodeError as error:
            raise ValueError(f"line {number}: invalid JSON") from error
        except (ValueError, OverflowError) as error:
            raise ValueError(f"line {number}: {error}") from error
    if not rows:
        raise ValueError("input has no observations")
    return rows


def percentile(samples, fraction):
    ordered = sorted(samples)
    return ordered[math.ceil(fraction * len(ordered)) - 1]


def rate(numerator, denominator):
    return round(100 * numerator / denominator, 4) if denominator else None


def summarize(rows, require_paired=False):
    engine_names = sorted({row["engine"] for row in rows})
    groups = defaultdict(list)
    by_language = defaultdict(lambda: defaultdict(set))
    for row in rows:
        engine, lang = row["engine"], row["language"]
        groups[engine, lang].append(row)
        by_language[lang][engine].add(row["sample_id"])
    coverage = {}
    for lang, by_engine in sorted(by_language.items()):
        sets = [by_engine.get(engine, set()) for engine in engine_names]
        shared, union = set.intersection(*sets), set.union(*sets)
        coverage[lang] = {
            "clips_per_engine": dict(zip(engine_names, map(len, sets))),
            "shared_clips": len(shared), "union_clips": len(union), "paired": shared == union,
        }
        if require_paired and shared != union:
            raise ValueError(f"unpaired observations for {lang}; compare exactly the same clips")
    comparisons = {}
    for (engine, lang), records in sorted(groups.items()):
        bucket = {
            "speech_clips": 0, "code_switch_clips": 0, "silence_clips": 0,
            "speech_no_speech_results": 0, "engine_errors": 0,
        }
        stages = {name: {"metrics": {}, "silence_false_inserts": 0} for name in ("raw", "delivered")}
        timing = defaultdict(list)
        for row in records:
            kind = row["kind"]
            bucket[kind + "_clips"] += 1
            if row.get("status") == "error":
                bucket["engine_errors"] += 1
            if kind != "silence" and row.get("status") == "no_speech":
                bucket["speech_no_speech_results"] += 1
            for state, repeats in row.get("latency_ms", {}).items():
                timing[state].extend(repeats)
            for name, result in stages.items():
                if kind == "silence":
                    result["silence_false_inserts"] += bool(row[name].strip())
                    continue
                metric = "mer" if kind == "code_switch" else LANGS[lang]
                counts = result["metrics"].setdefault(metric, {"edits": 0, "reference_units": 0})
                ref = tokens(row["reference"], metric)
                counts["edits"] += distance(ref, tokens(row[name], metric))
                counts["reference_units"] += len(ref)
        for result in stages.values():
            for counts in result["metrics"].values():
                counts["error_pct"] = rate(counts["edits"], counts["reference_units"])
            result["silence_false_insert_pct"] = rate(result["silence_false_inserts"], bucket["silence_clips"])
        timings = {state: {"n": len(values), "p50_ms": percentile(values, 0.5), "p95_ms": percentile(values, 0.95)}
                   for state, values in sorted(timing.items()) if values}
        comparisons.setdefault(engine, {})[lang] = {**bucket, **stages, "latency_ms": timings}
    return {"schema_version": 1, "coverage": coverage, "by_engine": comparisons}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("jsonl", type=Path, help="local UTF-8 transcript observations")
    parser.add_argument("--require-paired", action="store_true", help="reject unequal clip sets across engines")
    args = parser.parse_args()
    try:
        with args.jsonl.open(encoding="utf-8") as file:
            report = summarize(load(file), require_paired=args.require_paired)
    except (OSError, UnicodeError, ValueError) as error:
        # Never echo JSON rows, transcript text, or UTF-8 byte values on error.
        message = str(error) if isinstance(error, ValueError) and not isinstance(error, UnicodeError) else (
            "input is not valid UTF-8" if isinstance(error, UnicodeError) else "cannot read input file"
        )
        print(f"asr-eval: {message}", file=sys.stderr)
        return 2
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0


if __name__ == "__main__":
    sys.exit(main())
