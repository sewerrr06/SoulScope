import Foundation
@main struct TimerTest{
 static func main()throws{
    let d=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer{try? FileManager.default.removeItem(at:d)}
    let m=Monitor()
    m.rows.append(Sample.demo(0));m.rows.append(Sample.demo(8))
    assert(m.limits[8]!.lowerBound<0 && m.limits[8]!.upperBound>0)
    m.rows=[];assert(m.limits.isEmpty)
    m.running=true;m.seconds=true;m.duration="2";m.demo=true
    m.beginLog(directory:d)
    m.record(Sample.demo(0))
    RunLoop.main.run(until:Date().addingTimeInterval(1))
    m.record(Sample.demo(1))
    RunLoop.main.run(until:Date().addingTimeInterval(1.4))
    m.record(Sample.demo(2))
    let lines=try String(contentsOf:m.logURL!,encoding:.utf8).split(separator:"\n")
    assert(lines.count==3 && m.left==0 && m.running)
    assert(lines.allSatisfy{$0.split(separator:",",omittingEmptySubsequences:false).count==125})
    m.seconds=false;m.duration="5";m.beginLog(directory:d)
    assert(m.left==300);m.record(Sample.demo(3));m.stop()
    assert(m.left==0 && !m.running)
    print("PASS")
 }
}
