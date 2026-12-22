import importlib.util
import json
from pathlib import Path
import subprocess
import sys
import unittest

SCRIPTS = Path(__file__).resolve().parents[1]
SCRIPT = SCRIPTS / "asr-eval.py"
spec = importlib.util.spec_from_file_location("asr_eval", SCRIPT)
asr = importlib.util.module_from_spec(spec)
spec.loader.exec_module(asr)


class AsrEvalTests(unittest.TestCase):
    def row(self, **kw):
        base = dict(sample_id="a", engine="x", language="yue-HK", kind="speech",
                    reference="請打開窗戶", raw="请打开窗户", delivered="請打開窗戶")
        return base | kw

    def load(self, *rows):
        return asr.load(json.dumps(r) for r in rows)

    def test_strict_cer_does_not_fold_script(self):
        report = asr.summarize(self.load(self.row()))["by_engine"]["x"]["yue-HK"]
        self.assertEqual(report["raw"]["metrics"]["cer"], {"edits": 3, "reference_units": 5, "error_pct": 60.0})
        self.assertEqual(report["delivered"]["metrics"]["cer"]["edits"], 0)

    def test_mer_handles_adjacent_han_and_english(self):
        self.assertEqual(asr.tokens("我哋去Central搭MTR", "mer"), ["我", "哋", "去", "central", "搭", "mtr"])
        row = self.row(kind="code_switch", reference="我哋去 Central 搭 MTR",
                       raw="我哋去central搭", delivered="我哋去Central搭MTR")
        report = asr.summarize(self.load(row))["by_engine"]["x"]["yue-HK"]
        self.assertEqual(report["raw"]["metrics"]["mer"]["edits"], 1)
        self.assertEqual(report["delivered"]["metrics"]["mer"]["reference_units"], 6)
        self.assertNotIn("cer", report["raw"]["metrics"])

    def test_wer_handles_case_apostrophe_and_accents_without_accent_folding(self):
        row = self.row(language="de", reference="Grüße, Küste!", raw="GRÜßE Kuste", delivered="Grüße Küste")
        report = asr.summarize(self.load(row))["by_engine"]["x"]["de"]
        self.assertEqual(report["raw"]["metrics"]["wer"]["error_pct"], 50.0)
        self.assertEqual(asr.tokens("DON’T, stop.", "wer"), ["don't", "stop"])
        self.assertEqual(asr.tokens("e\u0301", "cer"), ["é"])

    def test_silence_counts_even_punctuation_only_inserts(self):
        row = self.row(kind="silence", reference="", raw="－", delivered="\t")
        report = asr.summarize(self.load(row))["by_engine"]["x"]["yue-HK"]
        self.assertEqual(report["raw"]["silence_false_insert_pct"], 100)
        self.assertEqual(report["delivered"]["silence_false_insert_pct"], 0)

    def test_no_silence_denominator_and_error_count(self):
        row = self.row(raw="", delivered="", status="error")
        report = asr.summarize(self.load(row))["by_engine"]["x"]["yue-HK"]
        self.assertIsNone(report["raw"]["silence_false_insert_pct"])
        self.assertEqual(report["engine_errors"], 1)
        self.assertEqual(report["raw"]["metrics"]["cer"]["error_pct"], 100)

    def test_corpus_rate_counts_units_not_clip_means_and_can_exceed_100(self):
        rows = self.load(self.row(reference="好", raw="好好好", delivered="好"),
                         self.row(sample_id="b", reference="我而家返香港", raw="我而家返香港", delivered="我而家返香港"))
        report = asr.summarize(rows)["by_engine"]["x"]["yue-HK"]
        self.assertEqual(report["raw"]["metrics"]["cer"]["error_pct"], 28.5714)
        self.assertEqual(asr.rate(2, 1), 200)

    def test_timings_nearest_rank_and_split(self):
        rows = self.load(self.row(latency_ms={"cold": [10, 50], "warm": [5, 2, 7]}))
        metrics = asr.summarize(rows)["by_engine"]["x"]["yue-HK"]["latency_ms"]
        self.assertEqual(metrics["cold"], {"n": 2, "p50_ms": 10, "p95_ms": 50})
        self.assertEqual(metrics["warm"], {"n": 3, "p50_ms": 5, "p95_ms": 7})

    def test_duplicate_reference_conflict_and_unpaired(self):
        with self.assertRaisesRegex(ValueError, "duplicate"):
            self.load(self.row(), self.row())
        with self.assertRaisesRegex(ValueError, "differs"):
            self.load(self.row(), self.row(engine="y", reference="唔同"))
        rows = self.load(self.row(), self.row(engine="y", sample_id="different"))
        self.assertFalse(asr.summarize(rows)["coverage"]["yue-HK"]["paired"])
        with self.assertRaisesRegex(ValueError, "unpaired"):
            asr.summarize(rows, require_paired=True)

    def test_rejects_bad_timings_and_invalid_mixed_reference(self):
        for v in (float("nan"), -1, True):
            with self.subTest(v=v), self.assertRaisesRegex(ValueError, "finite nonnegative"):
                self.load(self.row(latency_ms={"warm": [v]}))
        with self.assertRaisesRegex(ValueError, "both Han and English"):
            self.load(self.row(kind="code_switch", reference="只是漢字"))

    def test_cli_prints_only_aggregates(self):
        infile = SCRIPTS / "fixtures" / "asr-synthetic.jsonl"
        it = subprocess.run([sys.executable, SCRIPT, "--require-paired", infile],
                            check=True, capture_output=True, text=True)
        report = json.loads(it.stdout)
        self.assertEqual(report["coverage"]["yue-HK"]["shared_clips"], 3)
        self.assertEqual(report["by_engine"]["synthetic-b"]["yue-HK"]["raw"]["metrics"]["mer"]["edits"], 1)
        self.assertNotIn("hk-read-01", it.stdout)
        self.assertNotIn("Central", it.stdout)
