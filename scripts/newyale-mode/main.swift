import Foundation
func check(_ value: @autoclosure () -> Bool, _ label: String) {
  guard value() else { fatalError(label) }
  print("PASS \(label)")
}
check(CantoneseRomanizationScheme.stored(nil) == .jyutping, "existing raw default untouched")
check(CantoneseRomanizationScheme.stored("yale") == .yale, "legacy Yale raw retained")
check(CantoneseRomanizationScheme.stored("yuetyam") == .yuetyam, "legacy Yuetyam raw retained")
check(CantoneseRomanizationScheme.stored("future") == .jyutping, "unknown fallback")
check(CantoneseRomanizationScheme.stored("newYale") == .newYale, "NewYale raw roundtrip")
check(CantoneseRomanizationScheme.selectablePreferences == [.jyutping, .newYale], "two meaningful user preferences")
check(CantoneseRomanizationScheme.yale.visibleInputPreference == .jyutping && CantoneseRomanizationScheme.yuetyam.visibleInputPreference == .jyutping, "legacy choices display historical hybrid behavior")
check(CantoneseRomanizationScheme.newYale.prefersNewYaleAliases, "NewYale active")
check(!CantoneseRomanizationScheme.jyutping.prefersNewYaleAliases, "hybrid stays default")
let tier = NewYalePreferencePolicy.sourceTier
check(tier("newyale-shared", "jau", "zau6", 0) == 0, "Yale/HK jau collision")
check(tier("newyale-shared", "jau", "jau5", 0) == 100, "Jyutping jau remains lower cold prior")
check(tier("newyale-jyutping", "zi", "zi1", 0) == 0, "noncolliding Jyutping accepted")
check(tier("newyale-fuzzy", "ngo", "ngo5", 70) == nil, "fuzzy accepted without formal boost")
check(tier("kongish-owner", "ng", "m4", 5) == nil, "Kongish not standalone scheme")
check(tier("keykey-shorthand-reviewed", "tst", "zim1 saa1 zeoi2", 75) == nil, "shorthand not formal scheme")
check(tier("newyale-hk", "jau", "zaau2", 10) == 10, "direct habitual alias keeps its source penalty")
let evidence: [(tier: Int?, confirmed: Int)] = [(100,0),(0,0),(nil,0),(0,0),(100,4)]
let order = NewYalePreferencePolicy.preferredIndices
check(order(true, "jau", evidence) == [4,1,3,0,2], "confirmed choice overrides cold source prior")
check(order(false, "jau", evidence) == [0,1,2,3,4], "hybrid unchanged")
check(order(true, "jau5", evidence) == [0,1,2,3,4], "explicit tone untouched")
check(Set(order(true,"jau",evidence)) == Set(evidence.indices), "no candidate exclusion")
