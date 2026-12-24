#!/usr/bin/env python3
"""Portable exact-data algorithm benchmark, not a Swift/iPhone timing."""
import collections
import hashlib
import importlib.util
import json
from pathlib import Path
import statistics
import time

root = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("emoji_builder", root / "build-emoji-catalog.py")
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)
rows = builder.parse_catalog((root / "data/emoji-test-17.0.txt").read_text())
bases = builder.canonical_tone_bases(rows)
groups = collections.defaultdict(list)
for _, _, glyph in rows:
    groups[bases[glyph]].append(glyph)


def preference(glyph):
    modifiers = {ord(s) - 0x1F3FA for s in glyph if 0x1F3FB <= ord(s) <= 0x1F3FF}
    return 0 if not modifiers else (next(iter(modifiers)) if len(modifiers) == 1 else None)


def precompute():
    result, checks = {}, 0
    for base, variants in groups.items():
        if len(variants) <= 1:
            continue
        tones = {}
        for glyph in variants:
            checks += 1
            tone = preference(glyph)
            if tone is not None and tone > 0:
                tones.setdefault(tone, glyph)
        if tones:
            result[base] = tones
    return result, checks


start = time.process_time_ns()
index, build_checks = precompute()
build_ms = (time.process_time_ns() - start) / 1e6
work = [(base, tone) for _ in range(10) for tone in range(6) for base in groups]


def baseline():
    count, result = 0, []
    for base, tone in work:
        variants = groups[base]
        default = next((x for x in variants if x == base), base)
        choices = list(variants)
        if tone == 0:
            result.append(default)
            continue
        selected = default
        for glyph in choices:
            count += 1
            if preference(glyph) == tone:
                selected = glyph
                break
        result.append(selected)
    return result, count


def candidate():
    return [index.get(base, {}).get(tone, base) for base, tone in work], 0


first, checks = baseline()
other, _ = candidate()
assert first == other
old, new = [], []
for run in range(7):
    pair = ((baseline, old), (candidate, new))
    for fn, results in pair if run % 2 == 0 else reversed(pair):
        start = time.process_time_ns()
        out, _ = fn()
        results.append((time.process_time_ns() - start) / 1e6)
        assert out == first
print(json.dumps({
    "bases": len(groups), "rows": len(rows), "tone_families": len(index),
    "uniform_entries": sum(len(choices) for choices in index.values()),
    "requests": len(work), "baseline_preference_checks": checks,
    "index_preference_checks": build_checks, "subsequent_preference_checks": 0,
    "old_cpu_ms_median": statistics.median(old), "new_cpu_ms_median": statistics.median(new),
    "index_build_cpu_ms": build_ms, "ratio": statistics.median(old) / statistics.median(new),
    "output_sha256": hashlib.sha256("\0".join(first).encode()).hexdigest(),
}, indent=2))
