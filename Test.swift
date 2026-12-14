import Foundation
@main struct Test {
 static func main() throws {
    let can=try payload("7EC 10 09 61 02 FF FF FF FF\r7EC 21 BB B8 BA 00 00 00 00",2)
    assert(can == [255,255,255,255,187,184,186])
    assert((try? payload("7EC 10 09 61 02 FF FF FF FF\r7EC 22 BB B8 BA 00 00 00 00",2))==nil)
    assert(Sample.demo(0).spread==40)
    let demo=Sample.demo(0)
    var car=demo
    let vm=try payload("7EA 10 0D 61 01 FF FF FF FF\r7EA 21 00 00 00 00 00 4B 32",1,address:"7EA")
    car.drive(vm);assert(car.pedal==37.5 && car.speed==50 && car.flow == .discharge)
    car.amps = -10;assert(car.flow == .regen)
    car.connected=true;assert(car.flow == .plug)
    car.connected=false;car.speed=0;assert(car.flow == .input)
    car.amps=0;assert(car.flow == .idle)
    assert(demo.soh==89 && abs(demo.capacity!-24.03)<0.001 && abs(demo.remaining!-18.9837)<0.001)
    var balance=Balance()
    for _ in 1...5 {balance.add(demo)}
    assert(balance.summary.contains("№3 ") && balance.summary.contains("№36 ") && balance.summary.contains("№69 "))
    assert((try? payload("026\r0:61 02 00",2))==nil)
    let link=try Link(CommandLine.arguments[1])
    try link.setup()
    let frames=try (1...5).map{try link.frame($0)}
    let s=try Sample(frames)
    assert(s.spread==20 && s.amps == -10 && s.temps[0] == -3 && s.volts==365 && s.display==75)
    var partial=frames;partial[2]=[]
    let p=try Sample(partial)
    assert(p.valid.count==64 && p.spread==nil)
    var charge=ChargeSummary();charge.add(s);assert(charge.count==1 && charge.high[31]==1)
    assert(p.soh==nil);balance.add(p);balance.add(s);assert(balance.count==5)
    print("PASS")
 }
}
