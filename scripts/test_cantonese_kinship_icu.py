"""Portable ICU check of the actual production regex and native fixture cases.
This is not Swift runtime execution or a translation-quality benchmark.
"""
import ctypes as c
import ctypes.util
import os
from pathlib import Path
import re
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
def production():
    if base := os.environ.get("ALTCANTO_MEANING_BASE"):
        return subprocess.check_output(["git", "show", f"{base}:Sayboard/Services/CantoneseOutput.swift"], cwd=ROOT, text=True)
    return (ROOT / "Sayboard/Services/CantoneseOutput.swift").read_text()

class ICU:
    def __init__(self):
        lib = ctypes.util.find_library("icui18n")
        if not lib:
            raise unittest.SkipTest("ICU not installed")
        self.lib = c.CDLL(lib)
        self.suffix = "_" + re.search(r"\.so\.(\d+)", lib).group(1) if re.search(r"\.so\.(\d+)", lib) else ""
        self.open = self.bind("uregex_open", c.c_void_p, [c.POINTER(c.c_uint16), c.c_int32, c.c_uint32, c.c_void_p, c.POINTER(c.c_int32)])
        self.set = self.bind("uregex_setText", None, [c.c_void_p, c.POINTER(c.c_uint16), c.c_int32, c.POINTER(c.c_int32)])
        self.find = self.bind("uregex_find", c.c_int8, [c.c_void_p, c.c_int32, c.POINTER(c.c_int32)])
        self.close = self.bind("uregex_close", None, [c.c_void_p])
    def bind(self, name, result, args):
        try:
            fn = getattr(self.lib, name + self.suffix)
        except AttributeError as exc:
            raise unittest.SkipTest("ICU regex symbols unavailable") from exc
        fn.restype = result
        fn.argtypes = args
        return fn
    @staticmethod
    def utf16(s):
        raw = s.encode("utf-16-le")
        return (c.c_uint16 * (len(raw)//2)).from_buffer_copy(raw)
    def matches(self, pattern, text):
        p, t = self.utf16(pattern), self.utf16(text)
        error = c.c_int32(0)
        handle = self.open(p, len(p), 2, None, c.byref(error))
        if not handle or error.value > 0:
            raise AssertionError(f"ICU pattern compile: {error.value} {pattern}")
        try:
            self.set(handle, t, len(t), c.byref(error))
            result = self.find(handle, 0, c.byref(error))
            if error.value > 0:
                raise AssertionError(f"ICU find: {error.value}")
            return bool(result)
        finally:
            self.close(handle)

class KinshipProductionRegexTest(unittest.TestCase):
    def test_native_fixtures_via_icu(self):
        icu = ICU()
        src = production().split("enum CantoneseGermanMeaning {", 1)[1]
        def pattern(name):
            return re.search(r'let ' + name + r' = try! NSRegularExpression\(\s*pattern: #"(.*?)"#', src).group(1)
        terms = re.findall(r'"([^"]+)"', re.search(r'let grandfatherTerms = \[(.*?)\]', src).group(1))
        guard = src.split("static func preservesKinship", 1)[1].split("private static func matches", 1)[0]
        scoped = "matches(vocativeDaaiLo, in: source)" in guard
        old = 'source.contains("大佬")' in guard
        self.assertTrue(scoped or old, "Portable guard mirror requires review")
        fixtures = re.findall(r'\("([^"]*)", "([^"]*)", (true|false), (true|false)\)', (ROOT/"scripts/check-cantonese-german-meaning.swift").read_text())
        self.assertEqual(len(fixtures), 23)
        for source, output, enabled, expected in fixtures:
            direct = icu.matches(pattern("vocativeDaaiLo"), source) if scoped else "大佬" in source
            applies = enabled == "true" and direct and not any(term in source for term in terms) and not icu.matches(pattern("sourceGrandfather"), source)
            actual = not applies or not icu.matches(pattern("germanGrandfather"), output)
            with self.subTest(source=source, output=output):
                self.assertEqual(actual, expected == "true")

if __name__ == "__main__":
    unittest.main()
