"""Actual offline SQLite parity for bounded high-cardinality prefix lookups."""
import importlib.util
from pathlib import Path
import sqlite3
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location("builder",ROOT/"scripts/build-jyutping-lexicon.py")
builder=importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)

class ShortPrefixIndex(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp=tempfile.TemporaryDirectory()
        path=Path(cls.temp.name)/"lexicon.sqlite3"
        builder.compile_database(b"",path,verify_upstream=False)
        cls.db=sqlite3.connect(path)
        # Production skips the small checked-in fixture. Expand its real
        # phonetic distribution with synthetic unique words to exercise the
        # high-cardinality branch without fetching the upstream lexicon.
        cls.small_index_rows=cls.db.execute("SELECT COUNT(*) FROM short_prefix_entries").fetchone()[0]
        rows=cls.db.execute("SELECT word,romanization,plain,compact,yale,sidney,initials FROM entries").fetchall()
        maximum=cls.db.execute("SELECT max(priority) FROM entries").fetchone()[0]
        for replica in range(3):
            cls.db.executemany("INSERT INTO entries VALUES (?,?,?,?,?,?,?,?)", [
                (word+f"#{replica}",romanization,plain,compact,yale,sidney,initials,maximum+1+replica*len(rows)+i)
                for i,(word,romanization,plain,compact,yale,sidney,initials) in enumerate(rows)
            ])
        cls.db.execute("DROP TABLE short_prefix_entries")
        cls.db.execute("DROP TABLE short_prefix_coverage")
        builder.install_short_prefix_index(cls.db)
        cls.db.commit()
    @classmethod
    def tearDownClass(cls):
        cls.db.close()
        cls.temp.cleanup()

    def test_selective_index_exact_results_and_bounded_size(self):
        self.assertEqual(self.small_index_rows,0)
        expected={}
        columns=("plain","compact","yale","sidney")
        for column_id,column in enumerate(columns):
            for length in (1,2):
                counts=self.db.execute(f"SELECT substr({column},1,?) AS prefix,COUNT(*) FROM entries GROUP BY prefix", (length,)).fetchall()
                expected.update({(column_id,prefix): count for prefix,count in counts
                                 if len(prefix)==length and prefix.isascii() and prefix.isalnum() and count>=builder.SHORT_PREFIX_MIN_CARDINALITY})
        self.assertTrue(expected)
        actual=dict(((column_id,prefix),count) for column_id,prefix,count in self.db.execute(
            "SELECT column_id,prefix,COUNT(*) FROM short_prefix_entries GROUP BY column_id,prefix"))
        self.assertEqual(set(actual),set(expected))
        self.assertEqual(set(self.db.execute("SELECT column_id,prefix FROM short_prefix_coverage")),set(expected))
        self.assertTrue(all(count==72 for count in actual.values()))
        for column_id,prefix in expected:
            for limit in (1,12,72):
                legacy=self.db.execute(f"SELECT word,romanization FROM entries WHERE {columns[column_id]}>=? AND {columns[column_id]}<? ORDER BY priority LIMIT ?", (prefix,prefix+"{",limit)).fetchall()
                indexed=self.db.execute("SELECT e.word,e.romanization FROM short_prefix_entries p JOIN entries e ON e.priority=p.priority WHERE p.column_id=? AND p.prefix=? ORDER BY p.priority LIMIT ?", (column_id,prefix,limit)).fetchall()
                self.assertEqual(indexed,legacy,(column_id,prefix,limit))
        self.assertEqual(self.db.execute("PRAGMA quick_check").fetchone(),("ok",))

    def test_indexed_lookup_avoids_temp_sort(self):
        plan=self.db.execute("EXPLAIN QUERY PLAN SELECT e.word,e.romanization FROM short_prefix_entries p JOIN entries e ON e.priority=p.priority WHERE p.column_id=0 AND p.prefix=? ORDER BY p.priority LIMIT ?",("n",72)).fetchall()
        self.assertNotIn("TEMP B-TREE", repr(plan).upper())
        self.assertIn("PRIMARY KEY",repr(plan).upper())

    def test_runtime_keeps_older_db_ranking_and_fallback(self):
        src=(ROOT/"SayboardKeyboard/JyutpingDictionary.swift").read_text()
        self.assertIn("self.shortPrefixCoverage = self.loadShortPrefixCoverage()",src)
        self.assertIn("SELECT column_id,prefix FROM short_prefix_coverage",src)
        for number,column in enumerate(builder.SHORT_PREFIX_COLUMNS):
            self.assertIn(f'case "{column}": columnID = {number}',src)
        self.assertEqual(builder.SHORT_PREFIX_LIMIT,72)
        self.assertEqual(builder.SHORT_PREFIX_MIN_CARDINALITY,1024)
        self.assertIn("private static let shortPrefixLimit = 72",src)
        self.assertIn("matches.count == limit",src)
        self.assertIn("SELECT word,romanization FROM entries WHERE \\(column)>=? AND \\(column)<? ORDER BY priority LIMIT ?",src)
        self.assertIn("ConfirmedChoiceLearning.HiddenWords(defaults: self.defaults).filter(&ordered)",src)
        self.assertIn("gatherCandidates(self.prefixCandidates(for: input, column: \"compact\", limit: queryLimit)",src)
        self.assertIn("gatherCandidates(self.prefixCandidates(for: plain, column: column, limit: queryLimit)",src)

if __name__=="__main__":
    unittest.main()
