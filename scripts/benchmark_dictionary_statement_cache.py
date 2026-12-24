#!/usr/bin/env python3
"""Offline SQLite microbenchmark for reused vs newly prepared dictionary statements.

Uses only checked-in Cantonese lexicon data and synthetic corpus counts.
This is the SQLite/Python driver layer, not SwiftUI latency or a device benchmark.
No network, user phrases, audio, or persistent result cache are used.
"""
import argparse
from contextlib import closing
import hashlib
import importlib.util
import json
from pathlib import Path
import sqlite3
import statistics
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
def build_fixture(path):
    spec = importlib.util.spec_from_file_location("builder", ROOT/"scripts/build-jyutping-lexicon.py")
    builder = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(builder)
    count = builder.compile_database(b"", path, verify_upstream=False)
    with sqlite3.connect(path) as db:
        words = db.execute("SELECT DISTINCT word FROM entries LIMIT 400").fetchall()
        db.execute("CREATE TABLE corpus_words(word TEXT PRIMARY KEY, frequency INTEGER NOT NULL)")
        db.execute("CREATE TABLE corpus_ngrams(gram TEXT PRIMARY KEY, frequency INTEGER NOT NULL)")
        rows = [(word[0], index + 1) for index, word in enumerate(words)]
        db.executemany("INSERT INTO corpus_words VALUES (?,?)", rows)
        db.executemany("INSERT INTO corpus_ngrams VALUES (?,?)", rows)
    return count, words

def workload(words):
    # These are the same bounded exact, prefix, beam-piece, pronunciation and
    # corpus-frequency query templates used by JyutpingDictionary.swift.
    variants = ["n","ne","nei","neihou","ngo","gam","gamjat","sik","hou","ng","m","zi","ji","d","dei","zung","zeng","ngoh","neidei","houhou"]
    queries = []
    for key in variants:
        for column in ("plain", "yale", "sidney"):
            queries.extend([
                (f"SELECT word,romanization FROM entries WHERE {column}=? ORDER BY priority LIMIT ?", (key,72)),
                (f"SELECT word,romanization FROM entries WHERE {column}>=? AND {column}<? ORDER BY priority LIMIT ?", (key,key+"{",72)),
                (f"SELECT word,romanization FROM entries WHERE {column}=? AND length(word)<=3 ORDER BY priority LIMIT ?", (key,14)),
            ])
        queries.extend([
            ("SELECT word,romanization FROM mixed_aliases WHERE alias=? ORDER BY priority LIMIT ?", (key,72)),
            ("SELECT word,romanization FROM mixed_aliases WHERE alias=? AND length(word)<=3 ORDER BY priority LIMIT ?", (key,10)),
            ("SELECT e.word,e.romanization,a.hint_mask FROM pronunciation_aliases a JOIN entries e ON e.priority=a.priority WHERE a.alias=? ORDER BY a.priority LIMIT ?", (key,72)),
        ])
    for word in words:
        queries.extend([
            ("SELECT frequency FROM corpus_words WHERE word=? LIMIT 1", (word[0],)),
            ("SELECT frequency FROM corpus_ngrams WHERE gram=? LIMIT 1", (word[0],)),
        ])
    return queries

def count_select_preparations(path, queries):
    # SQLite's authorizer fires during statement preparation, not each step.
    # These templates each contain one SELECT; count compile events separately
    # from timing so Python callback overhead is never measured as UI speed.
    counts = {}
    for capacity in (0,32):
        with closing(sqlite3.connect(f"file:{path}?mode=ro", uri=True, cached_statements=capacity)) as db:
            select_preparations = 0
            def authorize(action, *_):
                nonlocal select_preparations
                if action == sqlite3.SQLITE_SELECT:
                    select_preparations += 1
                return sqlite3.SQLITE_OK
            db.set_authorizer(authorize)
            for sql, params in queries:
                db.execute(sql, params).fetchall()
            cold = select_preparations
            select_preparations = 0
            for sql, params in queries:
                db.execute(sql, params).fetchall()
            counts[capacity] = {"cold": cold, "warm": select_preparations}
    return counts


def measure(path, queries, rounds=9, loops=2):
    times = {0: [], 32: []}
    cpu_times = {0: [], 32: []}
    digests = {0: set(), 32: set()}
    for index in range(rounds):
        # Alternate order to limit process scheduling and filesystem warm bias.
        for capacity in ([0,32] if index % 2 == 0 else [32,0]):
            with closing(sqlite3.connect(f"file:{path}?mode=ro", uri=True, cached_statements=capacity)) as db:
                def run():
                    return [db.execute(sql, params).fetchall() for sql, params in queries]
                expected = run()
                start = time.perf_counter_ns()
                cpu_start = time.process_time_ns()
                for _ in range(loops):
                    actual = run()
                elapsed = (time.perf_counter_ns() - start) / 1e6 / loops
                cpu_elapsed = (time.process_time_ns() - cpu_start) / 1e6 / loops
                assert actual == expected
                digests[capacity].add(hashlib.sha256(repr(expected).encode()).hexdigest())
                times[capacity].append(elapsed)
                cpu_times[capacity].append(cpu_elapsed)
    assert len(digests[0]) == 1 and digests[0] == digests[32], "Ordered rows changed"
    baseline, reused = (statistics.median(times[n]) for n in (0,32))
    baseline_cpu, reused_cpu = (statistics.median(cpu_times[n]) for n in (0,32))
    preparations = count_select_preparations(path, queries)
    return {
        "queries": len(queries), "distinct_templates": len({sql for sql,_ in queries}),
        "uncached_select_preparations": preparations[0],
        "cached_select_preparations": preparations[32],
        "cold_prepare_reduction_factor": round(preparations[0]["cold"]/preparations[32]["cold"],2),
        "rounds": rounds, "loops_per_round": loops,
        "baseline_median_ms": round(baseline,3), "reused_median_ms": round(reused,3),
        "speedup": round(baseline/reused,2),
        "baseline_cpu_median_ms": round(baseline_cpu,3),
        "reused_cpu_median_ms": round(reused_cpu,3),
        "cpu_speedup": round(baseline_cpu/reused_cpu,2),
        "ordered_rows_sha256": next(iter(digests[0])),
        "sqlite_version": sqlite3.sqlite_version,
        "scope": "SQLite driver cached statements only; no native Swift or keyboard timing",
    }

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rounds", type=int, default=9)
    parser.add_argument("--loops", type=int, default=2)
    args = parser.parse_args()
    if args.rounds < 1 or args.loops < 1: parser.error("rounds and loops must be positive")
    with tempfile.TemporaryDirectory() as work:
        path = Path(work)/"jyutping.sqlite3"
        entries, words = build_fixture(path)
        result = measure(path, workload(words), args.rounds, args.loops)
        result["local_lexicon_entries"] = entries
        print(json.dumps(result, indent=2))
