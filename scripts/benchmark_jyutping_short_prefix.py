#!/usr/bin/env python3
"""Measure selective short-prefix index on local fixture and labelled synthetic stress.

No upstream fetch, user data or native keyboard timing. Uses both exact
production SQLite SQL paths and the resource compiler's parity assertion.
"""
import argparse
import importlib.util
import json
from pathlib import Path
import shutil
import sqlite3
import statistics
import tempfile
import time

ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location("builder",ROOT/"scripts/build-jyutping-lexicon.py")
builder=importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)
PREFIXES=("n","ne","ng","m","g","ga","h","ho","s","si","z","zi","j","ji","d","de","b","ba","f","fa","t","ti","k","ka")

def measure(path, loops=5):
    with sqlite3.connect(path,cached_statements=64) as db:
        db.execute("DROP TABLE IF EXISTS short_prefix_entries")
        db.execute("DROP TABLE IF EXISTS short_prefix_coverage")
        db.commit()
        db.execute("VACUUM")
        size_before=path.stat().st_size
        count=db.execute("SELECT COUNT(*) FROM entries").fetchone()[0]
        build_start=time.process_time_ns()
        rows=builder.install_short_prefix_index(db)
        db.commit()
        build_cpu=(time.process_time_ns()-build_start)/1e6
        db.execute("VACUUM")
        size_after=path.stat().st_size
        coverage_start=time.process_time_ns()
        coverage=set(db.execute("SELECT column_id,prefix FROM short_prefix_coverage"))
        coverage_cpu=(time.process_time_ns()-coverage_start)/1e6
        legacy=[]
        selected=[]
        for column_id,column in enumerate(builder.SHORT_PREFIX_COLUMNS):
            for prefix in PREFIXES:
                old=(f"SELECT word,romanization FROM entries WHERE {column}>=? AND {column}<? ORDER BY priority LIMIT ?",(prefix,prefix+"{",72))
                legacy.append(old)
                selected.append((f"SELECT e.word,e.romanization FROM short_prefix_entries p JOIN entries e ON e.priority=p.priority WHERE p.column_id={column_id} AND p.prefix=? ORDER BY p.priority LIMIT ?",(prefix,72)) if (column_id,prefix) in coverage else old)
        def run(queries):
            return [db.execute(sql,params).fetchall() for sql,params in queries]
        expected=run(legacy)
        assert run(selected)==expected
        cpu=[[],[]];wall=[[],[]]
        for round_index in range(9):
            for i in ([0,1] if round_index%2==0 else [1,0]):
                queries=(legacy,selected)[i]
                c=time.process_time_ns();w=time.perf_counter_ns()
                for _ in range(loops):actual=run(queries)
                cpu[i].append((time.process_time_ns()-c)/1e6/loops)
                wall[i].append((time.perf_counter_ns()-w)/1e6/loops)
                assert actual==expected
        accelerated=sum(a!=b for a,b in zip(legacy,selected))
        baseline,new=map(statistics.median,cpu)
        before_wall,after_wall=map(statistics.median,wall)
        return dict(entries=count,covered_prefixes=len(coverage),index_rows=rows,
                    bytes_added=size_after-size_before,overhead_pct=round((size_after-size_before)/size_before*100,2),
                    build_cpu_ms=round(build_cpu,3),coverage_startup_cpu_ms=round(coverage_cpu,3),queries=len(legacy),
                    accelerated_queries=accelerated,
                    baseline_cpu_ms=round(baseline,3),indexed_cpu_ms=round(new,3),cpu_speedup=round(baseline/new,2) if accelerated else None,
                    baseline_wall_ms=round(before_wall,3),indexed_wall_ms=round(after_wall,3),wall_speedup=round(before_wall/after_wall,2) if accelerated else None,
                    exact_ordered_rows=True)

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--stress",action="store_true",help="Repeat phonetic distributions with synthetic words to model larger range sizes")
    args=parser.parse_args()
    with tempfile.TemporaryDirectory() as work:
        path=Path(work)/"local.sqlite3"
        builder.compile_database(b"",path,verify_upstream=False)
        if args.stress:
            stress=Path(work)/"stress.sqlite3"
            shutil.copy2(path,stress)
        print(json.dumps({"scope":"checked-in 2,421-entry lexicon fixture","result":measure(path)},indent=2),flush=True)
        if args.stress:
            with sqlite3.connect(stress) as db:
                rows=db.execute("SELECT word,romanization,plain,compact,yale,sidney,initials FROM entries").fetchall()
                last=db.execute("SELECT max(priority) FROM entries").fetchone()[0]
                for replica in range(32):
                    db.executemany("INSERT INTO entries VALUES (?,?,?,?,?,?,?,?)",[
                        (word+f"#{replica}",romanization,plain,compact,yale,sidney,initials,last+1+replica*len(rows)+i)
                        for i,(word,romanization,plain,compact,yale,sidney,initials) in enumerate(rows)
                    ])
            print(json.dumps({"scope":"synthetic 33x cardinality stress; not real upstream lexicon","result":measure(stress)},indent=2),flush=True)

if __name__=="__main__":
    main()
