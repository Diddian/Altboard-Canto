"""Portable SQLite lookup-cache contracts; no native keyboard runtime claim."""
from pathlib import Path
import unittest
import sqlite3

ROOT=Path(__file__).resolve().parents[1]
JYUT=ROOT/"SayboardKeyboard/JyutpingDictionary.swift"
SHAPE=ROOT/"SayboardKeyboard/ChineseShapeDictionary.swift"

class DictionaryStatementReuse(unittest.TestCase):
    def test_hot_lookup_paths_reuse_bounded_templates_not_input_results(self):
        src=JYUT.read_text()
        helper=(ROOT/"SayboardKeyboard/DictionaryStatementCache.swift").read_text()
        self.assertIn("final class DictionaryStatementCache",helper)
        self.assertIn("private let capacity = 32",helper)
        self.assertIn("[String: Entry]",helper)
        self.assertIn("sqlite3_prepare_v2",helper)
        self.assertIn("sqlite3_finalize(handle)",helper)
        self.assertIn("sqlite3_reset(entry.handle)",helper)
        self.assertIn("sqlite3_clear_bindings(entry.handle)",helper)
        self.assertIn("reset != SQLITE_OK || clear != SQLITE_OK",helper)
        self.assertIn("!cached.inUse",helper)
        self.assertIn("self.connection != database",helper)
        for method in ("private func query(", "private func corpusFrequency(", "private func curatedNextWords(", "private func corpusContinuations("):
            chunk=src.split(method,1)[1].split("\n  private func",1)[0]
            self.assertIn("self.statementCache.withStatement",chunk)
            self.assertNotIn("sqlite3_prepare_v2",chunk)

    def test_shape_uses_same_read_only_cache_and_retains_ranking(self):
        src=SHAPE.read_text()
        self.assertIn("private let statementCache = DictionaryStatementCache()",src)
        fetch=src.split("private func fetch(",1)[1]
        self.assertIn("self.statementCache.withStatement",fetch)
        self.assertNotIn("sqlite3_prepare_v2",fetch)
        self.assertIn("ConfirmedChoiceLearning.HiddenWords(defaults: self.defaults).filter(&ordered)",src)
        self.assertIn("ChineseShapeRanking.score(",src)

    def test_sqlite_repeated_bindings_and_limits_have_identical_rows(self):
        # Actual SQLite execution under both driver cache policies, with
        # changing parameters and limits. Swift helper behavior is gated by
        # its separate native smoke test.
        outputs=[]
        for capacity in (0,32):
            db=sqlite3.connect(":memory:", cached_statements=capacity)
            try:
                db.execute("CREATE TABLE entries(word TEXT, romanization TEXT, plain TEXT, priority INTEGER PRIMARY KEY)")
                db.executemany("INSERT INTO entries VALUES (?,?,?,?)", [
                    ("你好","nei5 hou2","neihou",1),("你","nei5","nei",2),
                    ("妳","nei5","nei",3),("我","ngo5","ngo",4),
                ])
                sql="SELECT word,romanization FROM entries WHERE plain=? ORDER BY priority LIMIT ?"
                exact=[db.execute(sql,(code,limit)).fetchall() for code,limit in [
                    ("nei",1),("ngo",72),("missing",72),("nei",72),("neihou",1),(None,72)
                ]]
                outputs.append(exact)
            finally:
                db.close()
        self.assertEqual(outputs[0],outputs[1])
        self.assertEqual(outputs[0],[
            [("你","nei5")],[("我","ngo5")],[],[("你","nei5"),("妳","nei5")],[("你好","nei5 hou2")],[]
        ])
        workflow=(ROOT/".github/workflows/build-unsigned-ipa.yml").read_text()
        self.assertIn("SayboardKeyboard/DictionaryStatementCache.swift scripts/verify-dictionary-statement-cache.swift",workflow)

if __name__=="__main__":
    unittest.main()
