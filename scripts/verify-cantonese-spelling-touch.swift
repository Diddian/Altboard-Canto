import Foundation
import CoreGraphics
@main struct Verify {
 static func main() {
  typealias M = CantoneseSpellingTouch
  typealias E = CantoneseSpellingTouch.Event
  var count=0
  func expect(_ actual:[E], _ expected:[E], _ label:String) { precondition(actual == expected,"\(label): \(actual) != \(expected)"); count += 1 }
  for time in [0.02,0.10,0.499,0.5,1.0,2.0] {
    var m=M(mode:.tapOnly)
    expect(m.advance(elapsed:time),[],"tap-only never opens reading/editor")
    expect(m.finish(elapsed:time,distance:0),[.select],"tap-only stationary release selects once")
    expect(m.finish(elapsed:time,distance:0),[],"tap-only no duplicate release")
  }
  for distance in [13.0,Double.nan,Double.infinity] {
    var m=M(mode:.tapOnly)
    expect(m.move(distance:distance),[],"tap-only scroll cancels without host edit")
    expect(m.finish(elapsed:0.1,distance:0),[],"tap-only no edit after scroll")
  }
  var reused=M(mode:.tapOnly);expect(reused.cancel(),[],"tap-only reuse cancels");expect(reused.finish(elapsed:0.1,distance:0),[],"tap-only no stale activation")
  for time in [0.02,0.10,0.25,0.499] {var m=M();expect(m.advance(elapsed:time),[],"no premature tooltip");expect(m.finish(elapsed:time,distance:0),[.select],"short tap selects");expect(m.finish(elapsed:time,distance:0),[],"no double tap")}
  for time in [0.5,0.75,0.999] {var m=M();expect(m.advance(elapsed:0.5),[.reading],"reading at 500ms");expect(m.advance(elapsed:time),[],"once");expect(m.finish(elapsed:time,distance:12),[.hideReading],"release without host commit")}
  var m=M();expect(m.advance(elapsed:0.5),[.reading],"first");expect(m.advance(elapsed:1),[.edit],"edit precisely one second");expect(m.advance(elapsed:2),[],"edit once");expect(m.finish(elapsed:2,distance:0),[],"editor persists after release")
  m=M();expect(m.finish(elapsed:0.5,distance:0),[.reading,.hideReading],"deadline race excludes short tap");m=M();expect(m.finish(elapsed:1,distance:0),[.reading,.edit],"late scheduling uses absolute time")
  for bad in [13.0,Double.nan,Double.infinity] {m=M();expect(m.move(distance:bad),[],"scroll before threshold");expect(m.finish(elapsed:0.2,distance:0),[],"no selection after scroll");m=M();_ = m.advance(elapsed:0.5);expect(m.move(distance:bad),[.hideReading],"drag cancels reading");expect(m.advance(elapsed:1),[],"no edit after cancellation")}
  m=M();expect(m.cancel(),[],"reuse before reading");expect(m.advance(elapsed:1),[],"reuse blocks timers");m=M();_ = m.advance(elapsed:0.5);expect(m.cancel(),[.hideReading],"cancel clears tooltip");expect(m.finish(elapsed:1,distance:0),[],"no edit after cancelled")
  for x in [5.0,150,295] { for y in [10.0,100,220] {
    let b=CGRect(x:0,y:0,width:300,height:250), size=CGSize(width:72,height:30), a=CGRect(x:x-10,y:y,width:20,height:30)
    let center=CantoneseSpellingTooltipPlacement.center(anchor:a,size:size,bounds:b,gap:4)
    let bubble=CGRect(x:center.x-size.width/2,y:center.y-size.height/2,width:size.width,height:size.height)
    precondition(b.contains(bubble),"bubble bounded"); precondition(!bubble.intersects(a),"bubble adjacent"); count += 2
  }}
  for x in [30.0,150.0,270.0] {
    let b=CGRect(x:0,y:0,width:300,height:250), size=CGSize(width:55,height:30), a=CGRect(x:x-15,y:4,width:30,height:38)
    let center=CantoneseSpellingTooltipPlacement.center(anchor:a,size:size,bounds:b,gap:4)
    let bubble=CGRect(x:center.x-size.width/2,y:center.y-size.height/2,width:size.width,height:size.height)
    precondition(b.contains(bubble) && (bubble.maxX <= a.minX-4 || bubble.minX >= a.maxX+4), "top-row reading must be beside the key, never beneath the thumb")
    count += 1
  }
  print("Native host Swift timing lifecycle \(count)/\(count)")
 }
}
