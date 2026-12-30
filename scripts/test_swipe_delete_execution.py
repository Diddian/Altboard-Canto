"""Execute real tap interceptor and repeat-button dispatcher with a fake host.
UIKit/native cursor and keyboard instrumentation remain physical-device gates.
"""
from pathlib import Path
import subprocess,sys,tempfile
root=Path(__file__).resolve().parents[1]
layout=Path(sys.argv[1]) if len(sys.argv)>1 else root/'SayboardKeyboard/Views/Layouts/AlphabeticKeyboardLayout.swift'
button=Path(sys.argv[2]) if len(sys.argv)>2 else root/'SayboardKeyboard/Views/RepeatDeleteButton.swift'
s=layout.read_text();f=s[s.index('  private func interceptAlphabeticDelete()'):s.index('  private func deleteCompositionCharacter()')].replace('private func','func',1)
s=button.read_text();g=s[s.index('  private func performDelete('):s.rindex('\n}')].replace('private func','func',1)
pre='''import Foundation
final class Proxy {var text:String;var characterCalls=0,wordCalls=0;init(_ text:String){self.text=text};func canDeleteBackward()->Bool{!text.isEmpty};func deleteBackward(){characterCalls+=1;if !text.isEmpty{text.removeLast()}};func deleteWordBackward(){wordCalls+=1;while text.last?.isWhitespace==true{text.removeLast()};while text.last?.isWhitespace==false{text.removeLast()}}}
final class Learning {func recordDelete(){};func invalidate(){}}
enum KeyboardTouchLearning {static let shared=Learning()}
enum KeyboardSound {case delete}
enum KeyboardHaptics {static func key(playsSound:Bool){};static func playKeySound(_ sound:KeyboardSound){}}
final class Layout {let proxy:Proxy;var usesShapeMode=false;var shapeBuffer="";var shapeLatinBuffer="";var swipeAlternatives=["wrong"];var swipeCaret:Int?=1;var refreshed=0,updated=0;var owned=true
 init(_ text:String){proxy=Proxy(text)}
 func clearSwipeAlternatives(){swipeAlternatives=[];swipeCaret=nil}
 func hasOwnedSwipeContext(_ caret:Int?)->Bool{owned && caret != nil}
 func updateCandidates(){updated+=1};func refreshAutomaticShift(){refreshed+=1}
'''
pre+=f+'''\n}
final class Button {let proxy:Proxy;var onDeleteIntercept:(()->Bool)?;var onTapDeleteIntercept:(()->Bool)?;var onHostDeletion:(()->Void)?;var hasLocalDeletion:(()->Bool)?;init(_ layout:Layout){proxy=layout.proxy;onTapDeleteIntercept=layout.interceptAlphabeticDelete;onHostDeletion={layout.updateCandidates()}}\n'''+g+'''\n}
var failures=0
func check(_ name:String,_ expected:Bool){ print((expected ? "PASS " : "FAIL ")+name);if !expected{failures+=1}}
let owned=Layout("Earlier wrong ");let tap=Button(owned);tap.performDelete(repeating:false)
check("single tap after committed swipe removes only trailing separator",owned.proxy.text=="Earlier wrong" && owned.proxy.characterCalls==1 && owned.swipeAlternatives.isEmpty && owned.swipeCaret==nil)
tap.performDelete(repeating:false)
check("second tap removes one final character",owned.proxy.text=="Earlier wron" && owned.proxy.characterCalls==2)
let stale=Layout("Elsewhere wrong ");stale.owned=false;Button(stale).performDelete(repeating:false)
check("stale caret cannot delete old swipe word",stale.proxy.text=="Elsewhere wrong" && stale.proxy.characterCalls==1)
let emoji=Layout("Text 👨‍👩‍👧‍👦");emoji.swipeAlternatives=[];Button(emoji).performDelete(repeating:false)
check("host owns extended grapheme deletion",emoji.proxy.text=="Text " && emoji.proxy.characterCalls==1)
let held=Layout("Earlier wrong ");let hold=Button(held);hold.performDelete(repeating:true,repeats:0);hold.performDelete(repeating:true,repeats:24)
check("explicit hold continues character then word deletion",held.proxy.text=="Earlier " && held.proxy.characterCalls==1 && held.proxy.wordCalls==1)
let shape=Layout("untouched");shape.usesShapeMode=true;shape.shapeBuffer="ab";shape.shapeLatinBuffer="ab";Button(shape).performDelete(repeating:false)
check("shape preedit deletes locally without host mutation",shape.shapeBuffer=="a" && shape.shapeLatinBuffer=="a" && shape.proxy.characterCalls==0)
exit(failures==0 ? 0 : 1)
'''
with tempfile.TemporaryDirectory() as work:
 p=Path(work)/'fixture.swift';p.write_text(pre);subprocess.run([sys.argv[3] if len(sys.argv)>3 else 'swift',str(p)],check=True)
