import SwiftUI

import UniformTypeIdentifiers


func fmt(_ x:Double)->String{String(format:"%.1f",x)}
class Monitor:ObservableObject {
    @Published var charge=ChargeSummary()
    @Published var balance=Balance()
    @Published var trip=false
    @Published var fast=true
    @Published var ports=[String]()
    @Published var path=""
    @Published var running=false
    @Published var demo=false
    @Published var status="Вибери ELM327 або запусти демо"
    var limits=[Int:ClosedRange<Double>]()
    @Published var rows=[Sample](){
        didSet{
            if rows.isEmpty {limits.removeAll()}
            if let row=rows.last {
                for (i,v) in row.channels.enumerated(){
                    guard let v else{continue}
                    let old=limits[i] ?? v...v
                    limits[i]=min(old.lowerBound,v)...max(old.upperBound,v)
                }
            }
        }
    }
    let queue=DispatchQueue(label:"elm")
    var job:DispatchWorkItem?
    func scan(){
        ports=["OBDII · Bluetooth LE"] + ((try? FileManager.default.contentsOfDirectory(atPath:"/dev")) ?? []).filter{$0.hasPrefix("cu.") && !["cu.Bluetooth-Incoming-Port","cu.debug-console","cu.wlan-debug"].contains($0)}.sorted()
        if !ports.contains(path){path=ports.first ?? ""}
    }
    func stop(){endLog();job?.cancel();job=nil;running=false;status="Зупинено · останній знімок"}
    func start(_ simulated:Bool){
        let port=path,quick=fast,driveMode=trip
        charge=ChargeSummary();balance=Balance();rows=[];demo=simulated;running=true;status="Підключення…"
        let token=UUID();session=token
        let item=DispatchWorkItem { [self] in
            func active()->Bool{DispatchQueue.main.sync{running && session==token}}
            do{
                guard active() else{return}
                let ble = !simulated && port.hasPrefix("OBDII") ? BLE() : nil
                defer{ble?.disconnect()}
                let link:ELM?
                if let ble {try ble.connect();_=try ble.ask("ATI");link=ble}
                else {link=simulated ? nil : try Link("/dev/"+port)}
                try link?.setup()
                var tick=0
                var frames=Array(repeating:[Int](),count:5)
                var next=ProcessInfo.processInfo.systemUptime
                while active(){
                    let group=quick && !simulated ? 2+tick%4 : 0
                    let sample:Sample
                    if let link {
                        
                        let extra=group==0 ? [2,3,4,5]:[group]
                        for i in extra+[1]{
                            guard active() else{return}
                            frames[i-1]=try link.frame(i)
                        }
                        var reading=try Sample(frames)
                        if driveMode && active(){reading.drive(try link.drivingData())}
                        reading.group=group
                        sample=reading
                    }else{sample=Sample.demo(tick)}
                    DispatchQueue.main.async{[self] in
                        guard running && session==token else{return}
                        if sample.group==0 || sample.group==4 {
                            charge.add(sample);balance.add(sample)
                        }
                        rows.append(sample);record(sample)
                        let interval=rows.count>1 ? String(format:"   ·   %.2f с",sample.date.timeIntervalSince(rows[rows.count-2].date)) : ""
                        status="Останній знімок · "+sample.date.formatted(date:.omitted,time:.standard)+"   /   "+String(rows.count)+" записів"+interval
                    }
                    tick+=1
                    let now=ProcessInfo.processInfo.systemUptime
                    next=max(now,next+1)
                    let delay=next-now
                    if delay>0 {Thread.sleep(forTimeInterval:delay)}
                }
            }catch{
                DispatchQueue.main.async{[self] in
                    if running && session==token {endLog();running=false;status=error.localizedDescription}
                }
            }
        }
        job=item;queue.async(execute:item)
    }
    var session=UUID()
    func encode(_ samples:[Sample],header:Bool)->String{
        let iso=ISO8601DateFormatter();iso.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        var csv=header ? "source,time,additional_group,min_cell,min_mV,max_cell,max_mV,soc_bms,soc_display,V,A,kW,aux_V,det_min_pct,det_max_pct,soh_est_pct,full_est_kWh,remaining_est_kWh,pedal_pct,speed_kmh,flow,"+((1...8).map{"T\($0)_C"}+(1...96).map{"cell\($0)_mV"}).joined(separator:",")+"\n" : ""
        for r in samples{
            let fields=[demo ? "demo":"BMS",iso.string(from:r.date),fmt(r.soc),r.display.map(fmt) ?? "",fmt(r.volts),fmt(r.amps),String(r.power),fmt(r.aux)]
            let health=[r.detMin,r.detMax,r.soh,r.capacity,r.remaining].map{$0.map(fmt) ?? ""}
            var values=fields
            values.insert(contentsOf:[r.group==0 ? "all":"210"+String(r.group),String(r.minCell),String(r.minMV),String(r.maxCell),String(r.maxMV)],at:2)
            let drive=[r.pedal.map(fmt) ?? "",r.speed.map(String.init) ?? "",r.flow.rawValue]
            values += health; values += drive; values += (r.temps+r.cells).map{$0.map(String.init) ?? ""}
            csv+=values.joined(separator:",")+"\n"
        }
        return csv
    }
    @Published var duration="10"
    @Published var seconds=false
    @Published var left=0
    @Published var logURL:URL?
    @Published var logInfo=""
    private var handle:FileHandle?
    private var timer:Timer?
    private var deadline=Date()
    private var began=Date()
    private var written=0
    var period:Int {
        guard let value=Int(duration),value>0,value<=86400 else{return 0}
        return value*(seconds ? 1:60)
    }
    func beginLog(directory:URL?=nil){
        guard running,handle==nil,period>0,period<=86400 else{return}
        do{
            let dir=directory ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("SoulScope Logs")
            try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
            let stamp=DateFormatter()
            stamp.dateFormat="yyyy-MM-dd_HH-mm-ss"
            let name=(demo ? "DEMO":"Kia")+"_"+stamp.string(from:Date())+"_"+UUID().uuidString.prefix(5)+".csv"
            let url=dir.appendingPathComponent(String(name))
            try Data(encode([],header:true).utf8).write(to:url,options:.withoutOverwriting)
            handle=try FileHandle(forWritingTo:url)
            try handle?.seekToEnd()
            began=Date();deadline=began.addingTimeInterval(Double(period))
            written=0;left=period;logURL=url;logInfo=""
            let clock=Timer(timeInterval:0.2,repeats:true){[weak self] _ in
                guard let self else{return}
                let n=Int(ceil(self.deadline.timeIntervalSinceNow))
                if n<=0 {self.endLog()} else if self.left != n {self.left=n}
            }
            timer=clock;RunLoop.main.add(clock,forMode:.common)
        }catch{endLog();logInfo=error.localizedDescription}
    }
    func record(_ sample:Sample){
        guard let handle,sample.date>=began else{return}
        guard sample.date<deadline else{return endLog()}
        do{
            try handle.write(contentsOf:Data(encode([sample],header:false).utf8))
            written+=1
        }catch{endLog();logInfo=error.localizedDescription}
    }
    func endLog(){
        timer?.invalidate();timer=nil
        guard let file=handle else{return}
        handle=nil;left=0
        do{try file.close();logInfo="Запис завершено · "+String(written)+" знімків"}
        catch{logInfo=error.localizedDescription}
    }
    func save(){
        let panel=NSSavePanel();panel.allowedContentTypes=[.commaSeparatedText]
        panel.nameFieldStringValue=demo ? "Soul-DEMO.csv":"Soul.csv"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        let csv=encode(rows,header:true)
        do{try csv.write(to:url,atomically:true,encoding:.utf8)}catch{status=error.localizedDescription}
    }
}
