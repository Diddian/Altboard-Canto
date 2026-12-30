#!/usr/bin/env python3
"""Run actual indexed dictionary/ranking with isolated defaults and shipped SQLite.
No host text or real App Group access. Constructor only is replaced in a temp copy.
Usage: python scripts/check-personal-phrase.py [repo] [--baseline] [--db PATH]
"""
from pathlib import Path
import argparse, subprocess, tempfile
p=argparse.ArgumentParser(); p.add_argument('repo',nargs='?',default=Path(__file__).resolve().parents[1],type=Path);p.add_argument('--baseline',action='store_true');p.add_argument('--vocabulary',action='store_true');p.add_argument('--db',type=Path);a=p.parse_args();root=a.repo.resolve();db=(a.db or root/'JyutpingResources/jyutping.sqlite3').resolve()
assert db.is_file(), f'Offline dictionary required: {db}'
base=(root/'SayboardKeyboard/JyutpingDictionary.swift').read_text();ctor='  private init() {';resource='    guard let url = Bundle.main.url(forResource: "jyutping", withExtension: "sqlite3") else {\n      DiagnosticLog.write("jyutping: offline dictionary resource missing")\n      FeatureDiagnostics.record(.cantonesePronunciation, .unavailable)\n      return\n    }';assert all(base.count(x)==1 for x in ('  static let shared = JyutpingDictionary()','private let defaults = UserDefaults(suiteName: AppGroup.identifier)',ctor,resource))
base=base.replace('  static let shared = JyutpingDictionary()','').replace('private let defaults = UserDefaults(suiteName: AppGroup.identifier)','private let defaults: UserDefaults?').replace(ctor,'  init(fixtureURL: URL, fixtureDefaults: UserDefaults) {\n    self.defaults = fixtureDefaults').replace(resource,'    let url = fixtureURL')
files=['Shared/CantonesePersonalSpelling.swift','Shared/CantoneseSyllableEditing.swift','Shared/CantoneseSchemePreference.swift','Shared/CantoneseRomanizationVariants.swift','Shared/CantoneseNgramDecoder.swift','Shared/ConfirmedChoiceLearning.swift','Shared/KeyboardKind.swift','SayboardKeyboard/DictionaryStatementCache.swift','scripts/verify-personal-phrase.swift']
for optional in ('Shared/CantoneseExpressiveTyping.swift','Shared/NewYalePreferencePolicy.swift'):
 if not a.baseline or (root/optional).exists(): files.append(optional)
with tempfile.TemporaryDirectory(prefix='altcanto-phrase-') as td:
 t=Path(td);d=t/'JyutpingDictionary.swift';d.write_text(base);stubs=t/'IsolatedDiagnostics.swift';stubs.write_text('import Foundation\nenum SharedKey { static let keyboardRomanizationScheme = \"keyboardRomanizationScheme\" }\nenum DiagnosticLog { static func write(_ message:String) {} }\nenum FeatureDiagnostics { enum Feature { case cantonesePronunciation }; enum Status { case ready, unavailable, slow, selected }; static func record(_ f:Feature,_ s:Status,durationMs:Int?=nil) {} }\n');exe=t/'verify';subprocess.run(['swiftc','-O']+(['-D','BASELINE'] if a.baseline else [])+(['-D','VOCABULARY'] if a.vocabulary else [])+[str(stubs),str(d)]+[str(root/f) for f in files]+['-o',str(exe)],check=True);raise SystemExit(subprocess.run([str(exe),str(db)]).returncode)
