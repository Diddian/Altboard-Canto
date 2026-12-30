#!/usr/bin/env python3
"""Validate the new alias resource before caching and after IPA packaging."""
import argparse
import pathlib
import sqlite3

p=argparse.ArgumentParser();p.add_argument('database',type=pathlib.Path);args=p.parse_args()
root=args.database.parent
for notice in ('PhoneticAliasAttribution.txt','NewYaleRendererLicense.txt','NewYaleThirdPartyNotices.txt','KeyKeyLicense.txt','KeyKeyThirdPartyNotices.txt'):
    if not (root/notice).is_file() or not (root/notice).stat().st_size:
        raise SystemExit(f'Missing phonetic attribution: {notice}')
with sqlite3.connect(f'{args.database.resolve().as_uri()}?mode=ro', uri=True) as db:
    assert db.execute('PRAGMA quick_check').fetchone()==('ok',)
    n=db.execute('SELECT count(*) FROM phonetic_aliases').fetchone()[0]
    assert n>=200000, f'Alias resource unexpectedly small: {n}'
    assert db.execute("SELECT count(*) FROM phonetic_aliases WHERE alias IN ('ff','gg')").fetchone()[0]==0
    assert db.execute("SELECT count(*) FROM phonetic_aliases WHERE alias='uen' AND word='人'").fetchone()[0]==0
    for a,w in [('kwan','關'),('guan','關'),('dzoeng','張'),('hoey','去'),('or','我'),('uen','袁'),('duck','得'),('gun','緊'),('deem','點'),('wooe','會'),('tst','尖沙咀'),('jhy','張學友'),('psth','平心靜氣'),('mghai','唔係'),('gumdou','咁都'),('cls','痴撚線'),('hongkong','香港')]:
        assert db.execute('SELECT 1 FROM phonetic_aliases WHERE alias=? AND word=?',(a,w)).fetchone(),f'Missing required alias: {a} -> {w}'
    qp=db.execute('EXPLAIN QUERY PLAN SELECT word,romanization,priority,penalty FROM phonetic_aliases WHERE alias=? ORDER BY priority,penalty,word,romanization LIMIT ?',('tst',8)).fetchall()
    assert any('idx_phonetic_alias_rank' in str(row) and 'SEARCH' in str(row) for row in qp),qp
    assert not any('TEMP B-TREE' in str(row) for row in qp),qp
    print(f'PASS indexed phonetic resource ({n} rows), protected Latin, negative alias, required mappings and notices')
