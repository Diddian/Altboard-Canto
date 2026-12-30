#!/usr/bin/env python3
"""Compile an additive, indexed cantonese phonetic alias layer.

Every syllable is rendered from a known toned reading, not inverted from a
character-only alias table. For multi-word phrases, a canonical exact reading
or an explicitly reviewed, individually verified reading is required. Existing
SQLite entries, ranks, tone indices, user choices and all other tables are
read only. Runtime does not depend on Python or the upstream renderer.
"""
from __future__ import annotations

import argparse
import collections
import functools
import hashlib
import importlib.util
import math
import pathlib
import re
import sqlite3
import sys

DATA_DIRECTORY = pathlib.Path(__file__).with_name('data') / 'phonetic'
RENDERER_SHA = 'f738104da2608980275d7beb63c7315ae697de55c5faf862356350a6cb2d98eb'
VALID_ALIAS = re.compile('[a-z]{1,24}')
VALID_READING = re.compile('[a-z]+[1-6](?: [a-z]+[1-6])*')
VALID_HAN = re.compile('[\u3400-\u9fff\U00020000-\U000323af]+')
PROTECTED_LATIN = {'ff', 'gg'}


def load_renderer():
    path = DATA_DIRECTORY / 'newyale_renderer.py'
    if hashlib.sha256(path.read_bytes()).hexdigest() != RENDERER_SHA:
        raise ValueError('NewYale renderer does not match pinned revision')
    spec = importlib.util.spec_from_file_location('altcanto_newyale_renderer', path)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = mod
    spec.loader.exec_module(mod)
    return mod


@functools.lru_cache(maxsize=1)
def renderer():
    return load_renderer()


@functools.lru_cache(maxsize=8192)
def render_aliases(reading):
    """Independent scheme renderings with no multi-hop fuzzy closure."""
    mod = renderer()
    parsed = mod.split_jyutping_toned(reading)
    if not parsed:
        return ()
    base, tone = parsed
    candidates = {}
    def add(key, origin, penalty):
        if not VALID_ALIAS.fullmatch(key) or key in PROTECTED_LATIN:
            return
        prev = candidates.get(key)
        value = int(penalty)
        if prev is None or value < prev[0]:
            candidates[key] = (value, {origin})
        elif value == prev[0]:
            prev[1].add(origin)
    def render(base, tone, extra, fuzzy=False):
        for scheme, rows in (
            ('jyutping', mod.jyutping_to_lshk_keys(base)),
            ('yale', mod.jyutping_to_yale_keys(base, tone)),
            ('sidney', mod.jyutping_to_sidney_lau_keys(base)),
            ('eduhk', mod.jyutping_to_eduhk_keys(base)),
            ('guangdong', mod.jyutping_to_guangdong_keys(base)),
            ('hk', mod.jyutping_to_hk_habitual_keys(base)),
        ):
            for k, off in rows:
                origin = 'newyale-fuzzy' if fuzzy else 'newyale-' + scheme
                # Offset uses its published sign convention; preserve noncanonical
                # aliases with a bounded positive edit penalty, never as inferred tone.
                add(k, origin, extra + max(0, round(-off * 40)))
    render(base, tone, 0)
    # The canonical Jyutping tone is authoritative regardless of rendering.
    # Each allowed fuzzy neighbor is exactly one hop from the verified original.
    for variant in mod.expand_spoken_initial_bases(base):
        if variant != base:
            render(variant, tone, 50, True)
    for variant in mod.expand_spoken_coda_bases(base):
        if variant != base:
            for key in mod._render_primary_layer_b(variant):
                add(key, 'newyale-fuzzy', 70)
    return tuple((key, next(iter(schemes)) if len(schemes)==1 else 'newyale-shared', penalty)
                 for key, (penalty, schemes) in sorted(candidates.items()))


def load_tsv(path, fields):
    for line_number, raw in enumerate(path.read_text(encoding='utf-8').splitlines(), 1):
        if not raw or raw.startswith('#'):
            continue
        columns = raw.split('\t')
        if len(columns) != fields:
            raise ValueError(f'{path.name}:{line_number}: expected {fields} fields')
        yield columns


def compile_aliases(db, *, data_directory=DATA_DIRECTORY, require_production=False):
    """Atomically replace only the additive data tables; repeatable on cached DB."""
    scores = {}
    singles = set()
    for word, reading, priority in db.execute('SELECT word, romanization, priority FROM entries'):
        scores.setdefault((word, reading), priority)
        if len(word) == 1 and len(reading.split()) == 1:
            singles.add((word, reading))
    rows = {}
    def add(alias, word, reading, source, penalty, priority):
        if (not VALID_ALIAS.fullmatch(alias) or alias in PROTECTED_LATIN
                or not VALID_HAN.fullmatch(word) or not VALID_READING.fullmatch(reading)
                or len(word) != len(reading.split()) or not 0 <= penalty <= 1000):
            return False
        key = (alias, word, reading)
        # A reviewed owner alias has distinct provenance and a meaningful
        # contextual requirement. Don't overwrite a real canonical collision.
        previous = rows.get(key)
        candidate = (source, penalty, priority)
        if previous is None or (priority, penalty, source) < (previous[2],previous[1],previous[0]):
            rows[key] = candidate
        return True
    def verified(word, reading):
        return ((word, reading) in scores or
                len(word)==len(reading.split()) and all((ch,syl) in singles for ch,syl in zip(word,reading.split())))
    for word, reading in sorted(singles):
        if not VALID_HAN.fullmatch(word):
            continue
        priority = scores[(word, reading)]
        for alias, source, penalty in render_aliases(reading):
            add(alias, word, reading, source, penalty, priority)
    # Reviewed owner and real-world variants. No implicit application. The
    # imported API treats these differently from exact legacy candidates.
    bad_reviewed = []
    for i, (alias, word, reading, source, raw_penalty) in enumerate(load_tsv(data_directory/'kongish-reviewed.tsv', 5)):
        if not verified(word, reading):
            bad_reviewed.append((alias,word,reading)); continue
        if not add(alias, word, reading, source, int(raw_penalty), -1000+i):
            raise ValueError('Invalid reviewed Kongish entry')
    if require_production and bad_reviewed:
        raise ValueError(f'Reviewed readings changed: {bad_reviewed}')
    # Derive a few consistent shorthand forms per phrase, never exponentially
    # expanding arbitrary single-syllable aliases. KeyKey's internal G/K/N
    # represents gw/kw/ng; we offer the compressed letters and full digraphs.
    def shorthand_forms(key, reading):
        syllables = reading.split()
        base = [x[:-1] for x in syllables]
        if len(key)!=len(base):
            return set()
        simple = key.lower()
        expanded = ''.join({'G':'gw','K':'kw','N':'ng'}.get(c,c.lower()) for c in key)
        forms = {simple, expanded}
        # Scheme-specific first-letter initials; one uniform scheme per alias,
        # no combinatorial expansion of ambiguous onset variants.
        yale = ''.join({'z':'j','c':'c','j':'y'}.get(x[0],x[0]) for x in base)
        hk = ''.join({'z':'t','c':'t','j':'y','d':'t','b':'p','g':'k'}.get(x[0],x[0]) for x in base)
        forms.update((yale,hk))
        return {f for f in forms if len(f)>=2 and len(f)<=12}
    accepted_keykey=0
    for row_index,(key,word,reading,score,selection) in enumerate(load_tsv(data_directory/'keykey-phrases.tsv',5)):
        if not math.isfinite(float(score)) or not verified(word,reading):continue
        priority = scores.get((word,reading), 50000+row_index)
        # Positive rank class keeps abbreviation suggestions behind existing
        # explicit choices; no automatic commit of these fallback aliases.
        for alias in shorthand_forms(key,reading):
            add(alias,word,reading,'keykey-shorthand',75,priority)
        if selection=='reviewed-new':
            add(''.join(x[:-1] for x in reading.split()),word,reading,'keykey-phrase-reviewed',35,priority)
        accepted_keykey+=1
    accepted_slang=0
    for row_index,(word,reading,count,tier) in enumerate(load_tsv(data_directory/'slang-reviewed.tsv',4)):
        if not verified(word,reading) or int(count)<0:continue
        priority=scores.get((word,reading), 60000+row_index)
        add(''.join(x[:-1] for x in reading.split()),word,reading,'slang-reviewed',35,priority)
        add(''.join(x[0] for x in reading.split()),word,reading,'slang-reviewed',85,priority)
        accepted_slang+=1
    with db:
        db.execute('DROP TABLE IF EXISTS phonetic_aliases')
        db.execute('''CREATE TABLE phonetic_aliases (
            alias TEXT NOT NULL, word TEXT NOT NULL, romanization TEXT NOT NULL,
            source TEXT NOT NULL, penalty INTEGER NOT NULL, priority INTEGER NOT NULL,
            PRIMARY KEY(alias,word,romanization)
        ) WITHOUT ROWID''')
        db.executemany('INSERT INTO phonetic_aliases VALUES (?,?,?,?,?,?)',
                       ((alias,word,r,source,penalty,priority)
                        for (alias,word,r),(source,penalty,priority) in sorted(rows.items())))
        db.execute('CREATE INDEX idx_phonetic_alias_rank ON phonetic_aliases(alias,priority,penalty,word,romanization)')
    print(f'Compiled {len(rows)} additive phonetic aliases; KeyKey {accepted_keykey} verified phrases; slang {accepted_slang} reviewed phrases')
    return {'aliases':len(rows),'keykey_phrases':accepted_keykey,'slang_phrases':accepted_slang,
            'source_counts':dict(collections.Counter(v[0] for v in rows.values()))}


def main():
    p=argparse.ArgumentParser();p.add_argument('database',type=pathlib.Path,nargs='?',default=pathlib.Path('JyutpingResources/jyutping.sqlite3'));p.add_argument('--fixture',action='store_true');args=p.parse_args()
    if not args.database.is_file():raise SystemExit('Existing canonical SQLite lexicon required')
    with sqlite3.connect(args.database) as db:
        compile_aliases(db,require_production=not args.fixture)
        if db.execute('PRAGMA quick_check').fetchone()!=('ok',):raise RuntimeError('Phonetic alias database failed integrity check')
if __name__=='__main__':main()
