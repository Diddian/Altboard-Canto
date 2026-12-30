import hashlib
import importlib.util
import pathlib
import sqlite3
import tempfile
import unittest

HERE=pathlib.Path(__file__).parent
SPEC=importlib.util.spec_from_file_location('phonetic_alias_builder',HERE/'build-phonetic-aliases.py')
MOD=importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MOD)

FIXTURE=[('你','nei5',1),('我','ngo5',2),('得','dak1',3),('德','dak1',4),('知','zi1',5),('人','jan4',6),('完','jyun4',7),('袁','jyun4',8),('會','wui5',9),('會','wui6',10),('點','dim2',11),('唔','m4',12),('唔知','m4 zi1',13),('緊','gan2',14),('俾','bei2',15),('都','dou1',16),('哋','dei6',17),('妹','mui6',18),('香','hoeng1',19),('港','gong2',20),('香港人','hoeng1 gong2 jan4',21),('尖沙咀','zim1 saa1 zeoi2',22),('張學友','zoeng1 hok6 jau5',23),('平心靜氣','ping4 sam1 zing6 hei3',24),('關','gwaan1',25),('張','zoeng1',26),('去','heoi3',27),('佢','keoi5',28),('想','soeng2',29),('打','daa2',30)]

class PhoneticAliasTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.db=sqlite3.connect(':memory:')
        cls.db.execute('CREATE TABLE entries(word TEXT, romanization TEXT, priority INTEGER PRIMARY KEY)')
        cls.db.executemany('INSERT INTO entries VALUES (?,?,?)',FIXTURE)
        cls.db.execute('CREATE TABLE existing_sentinel(value TEXT)')
        cls.db.execute("INSERT INTO existing_sentinel VALUES ('untouched')")
        cls.db.commit()
        cls.preexisting=cls.db.execute('SELECT * FROM entries ORDER BY priority').fetchall()
        cls.result=MOD.compile_aliases(cls.db)
    @classmethod
    def tearDownClass(cls):cls.db.close()
    def lookup(self,alias,word):
        return self.db.execute('SELECT romanization,source,penalty,priority FROM phonetic_aliases WHERE alias=? AND word=? ORDER BY priority,penalty',(alias,word)).fetchall()
    def test_owner_examples(self):
        for alias,word,reading in [('duck','得','dak1'),('deem','點','dim2'),('wooe','會','wui5'),('gun','緊','gan2'),('bae','俾','bei2'),('dough','都','dou1'),('day','哋','dei6'),('mooi','妹','mui6')]:
            with self.subTest(alias=alias):
                self.assertIn(reading,[r[0] for r in self.lookup(alias,word)])
    def test_context_shorthand(self):
        self.assertEqual(self.lookup('g','知')[0][:3],('zi1','kongish-context',100))
        self.assertEqual(self.lookup('mg','唔知')[0][:3],('m4 zi1','kongish-context',105))
        for alias,word in [('tst','尖沙咀'),('jsj','尖沙咀'),('jhy','張學友'),('psth','平心靜氣')]:
            self.assertEqual(self.lookup(alias,word)[0][1],'keykey-shorthand-reviewed')
    def test_six_schemes(self):
        for alias,word in [('kwan','關'),('guan','關'),('dzoeng','張'),('hoey','去'),('or','我'),('uen','袁'),('lei','你'),('kui','佢')]:
            with self.subTest(alias=alias):self.assertTrue(self.lookup(alias,word))
    def test_tones_and_non_invented_collision(self):
        self.assertFalse(self.lookup('uen','人'))
        self.assertFalse(self.lookup('duck','知'))
        self.assertEqual({r[0] for r in self.lookup('wooe','會')},{'wui5','wui6'})
        # Every alias carries canonical tone from word-level evidence.
        valid={(w,r) for w,r,_ in FIXTURE}
        self.assertTrue(all((w,r) in valid or all((ch,sy) in valid for ch,sy in zip(w,r.split())) for w,r in self.db.execute('SELECT word,romanization FROM phonetic_aliases')))
    def test_protected_latin_and_bounded_alphabet(self):
        self.assertEqual(self.db.execute("SELECT count(*) FROM phonetic_aliases WHERE alias IN ('ff','gg')").fetchone()[0],0)
        for alias, in self.db.execute('SELECT DISTINCT alias FROM phonetic_aliases'):
            self.assertRegex(alias,r'^[a-z]{1,24}$')
    def test_old_tables_are_untouched(self):
        self.assertEqual(self.db.execute('SELECT * FROM entries ORDER BY priority').fetchall(),self.preexisting)
        self.assertEqual(self.db.execute('SELECT * FROM existing_sentinel').fetchall(),[('untouched',)])
    def test_ambiguity_preserved(self):
        rows=self.db.execute("SELECT word FROM phonetic_aliases WHERE alias='duck'").fetchall()
        self.assertIn(('得',),rows);self.assertIn(('德',),rows)
        self.assertTrue(self.db.execute("SELECT 1 FROM phonetic_aliases WHERE source='newyale-shared'").fetchone())
    def test_indexed_lookup(self):
        explain=self.db.execute("EXPLAIN QUERY PLAN SELECT word,romanization,priority,penalty FROM phonetic_aliases WHERE alias=? ORDER BY priority,penalty,word,romanization LIMIT ?",('tst',8)).fetchall()
        self.assertTrue(any('idx_phonetic_alias_rank' in str(row) and 'SEARCH' in str(row) for row in explain),explain)
        self.assertFalse(any('TEMP B-TREE' in str(row) for row in explain),explain)
    def test_repeatable(self):
        before=self.db.execute('SELECT * FROM phonetic_aliases ORDER BY alias,word,romanization').fetchall()
        MOD.compile_aliases(self.db)
        self.assertEqual(before,self.db.execute('SELECT * FROM phonetic_aliases ORDER BY alias,word,romanization').fetchall())
    def test_source_pinned_renderer(self):
        self.assertEqual(hashlib.sha256((MOD.DATA_DIRECTORY/'newyale_renderer.py').read_bytes()).hexdigest(),MOD.RENDERER_SHA)
        self.assertTrue((HERE.parent/'JyutpingResources/PhoneticAliasAttribution.txt').exists())
    def test_baseline_without_additive_table_cannot_resolve_owner_forms(self):
        db=sqlite3.connect(':memory:')
        db.execute('CREATE TABLE entries(word TEXT, romanization TEXT, priority INTEGER PRIMARY KEY)')
        db.executemany('INSERT INTO entries VALUES (?,?,?)',FIXTURE)
        with self.assertRaises(sqlite3.OperationalError):
            db.execute("SELECT word FROM phonetic_aliases WHERE alias='deem'").fetchall()
        MOD.compile_aliases(db)
        self.assertEqual(db.execute("SELECT word FROM phonetic_aliases WHERE alias='deem' ORDER BY priority LIMIT 1").fetchone(),('點',))
        db.close()

if __name__=='__main__':unittest.main()
