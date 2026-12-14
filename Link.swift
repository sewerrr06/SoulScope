import Foundation
import Darwin

struct Failure: LocalizedError {
    let message:String
    init(_ m:String){message=m}
    var errorDescription:String?{message}
}

// Headerless ELM auto-formatted ISO-TP, with optional hex length.
func payload(_ raw:String,_ id:Int, address:String="7EC") throws -> [Int] {
    var bytes=[Int](), size:Int?, index=0
    let bad=Failure("Неповна або невідома відповідь 210\(id)")
    let can=raw.uppercased().split(whereSeparator:{$0.isNewline}).map{$0.replacingOccurrences(of:" ",with:"")}.filter{$0.hasPrefix(address)}
    if address=="7EA" && can.isEmpty {throw bad}
    if !can.isEmpty {
        for row in can {
            var hex=row.dropFirst(3), frame=[Int]()
            while hex.count>=2,let n=UInt8(hex.prefix(2),radix:16){frame.append(Int(n));hex=hex.dropFirst(2)}
            guard hex.isEmpty,frame.count>=2,frame.count<=8 else{throw bad}
            if frame[0]==16 {
                guard frame.count==8,frame[2]==97,frame[3]==id else{continue}
                size=frame[1];bytes=Array(frame.dropFirst(2));index=1
            }else if let length=size {
                guard frame[0]==32+index else{throw bad}
                bytes+=frame.dropFirst();index+=1
                if bytes.count>=length && length>=2{return Array(bytes[2..<length])}
                guard frame.count==8 else{throw bad}
            }
        }
        throw bad
    }
    for line in raw.uppercased().split(whereSeparator:{$0.isNewline}) {
        var s=line.replacingOccurrences(of:" ",with:"")
        if s.isEmpty || s=="SEARCHING..." {continue}
        if s.count==3, let n=Int(s,radix:16), bytes.isEmpty {size=n;continue}
        if let c=s.firstIndex(of:":") {
            guard Int(s[..<c],radix:16)==index else{throw bad}
            index+=1
            s=String(s[s.index(after:c)...])
        }
        while !s.isEmpty {
            guard s.count>=2,let n=UInt8(s.prefix(2),radix:16) else{throw bad}
            bytes.append(Int(n));s.removeFirst(2)
        }
    }
    guard bytes.starts(with:[97,id]),bytes.count >= (size ?? bytes.count), (size ?? bytes.count)>=2 else{throw bad}
    return Array(bytes.prefix(size ?? bytes.count).dropFirst(2))
}

protocol ELM {func ask(_ cmd:String)throws->String}
final class Link:ELM {
    let fd:Int32
    init(_ path:String)throws{
        fd=open(path,O_RDWR|O_NOCTTY|O_NONBLOCK)
        guard fd>=0 else{throw Failure("Не вдалося відкрити порт. Перевір спарювання та закрий інші OBD-програми.")}
        var t=termios()
        guard tcgetattr(fd,&t)==0 else{throw Failure("Помилка порту")}
        cfmakeraw(&t); cfsetspeed(&t,speed_t(B38400))
        t.c_cflag |= tcflag_t(CLOCAL|CREAD)
        guard tcsetattr(fd,TCSANOW,&t)==0 else{throw Failure("Помилка конфігурації порту")}
        tcflush(fd,TCIOFLUSH)
    }
    deinit{if fd>=0{close(fd)}}
    func ask(_ cmd:String)throws->String{
        let str=cmd+"\r"
        guard write(fd,str,str.utf8.count)==str.utf8.count else{throw Failure("Втрачено зв’язок")}
        let end=ProcessInfo.processInfo.systemUptime+5
        var data=[UInt8]()
        while ProcessInfo.processInfo.systemUptime<end && data.count<4096 {
            var buf=[UInt8](repeating:0,count:512)
            let n=read(fd,&buf,512)
            if n>0 {
                data+=buf.prefix(n)
                if let j=data.firstIndex(of:62){return String(decoding:data[..<j],as:UTF8.self)}
            }else if n<0 && errno != EAGAIN {break}
            else{usleep(15000)}
        }
        throw Failure("ELM327 не відповідає на \(cmd). Перевір Bluetooth.")
    }
}
extension ELM {
    func setup()throws{
        _=try ask("ATZ")
        for c in ["ATE0","ATL0","ATH1","ATSP6","ATCAF1","ATCFC1","ATSH7E4","ATCRA7EC","ATAT0","ATST0A","ATFCSH7E4","ATFCSD300000","ATFCSM1"] {
            usleep(200000)
            guard try ask(c).contains("OK") || ask(c).contains("OK") else{throw Failure("ELM327 не підтримує \(c)")}
        }
    }
    func selectECU(_ tx:String,_ rx:String)throws{
        for c in ["ATSH"+tx,"ATCRA"+rx,"ATFCSH"+tx] {
            guard try ask(c).contains("OK") else{throw Failure("Не вдалося вибрати блок "+tx)}
        }
    }
    func drivingData()throws->[Int]{
        try selectECU("7E2","7EA")
        let raw=try ask("2101")
        try selectECU("7E4","7EC")
        return (try? payload(raw,1,address:"7EA")) ?? []
    }
    func frame(_ i:Int)throws->[Int]{
        let raw=try ask("210\(i)")
        if raw.contains("NO DATA"){return []}
        return (try? payload(raw,i)) ?? []
    }
}
enum Flow:String {
    case discharge="Розряд", regen="Рекуперація", plug="Заряджання від кабелю", idle="Близько нуля", input="Надходження енергії"
}
struct Sample {
    var pedal:Double?
    var speed:Int?
    var connected=false
    var rpm:Int?
    mutating func drive(_ data:[Int]){
        guard data.count>=11 else{return}
        if data[9]<=200 {pedal=Double(data[9])/2}
        if data[10]<=180 {speed=data[10]}
    }
    var flow:Flow{
        if power>0.1{return .discharge}
        if power >= -0.1{return .idle}
        if connected{return .plug}
        let moving=speed.map{$0>0} ?? (abs(rpm ?? 0)>50)
        return moving ? .regen:.input
    }
    var date=Date()
    var group=0
    var minCell=0,maxCell=0,minMV=0,maxMV=0
    var soc,volts,amps,aux:Double
    var temps:[Int?]
    var cells:[Int?]
    var display:Double?
    var detMin:Double?,detMax:Double?
    var soh:Double?{
        guard let lo=detMin,let hi=detMax else{return nil}
        return min(100,110-(lo+hi)/2)
    }
    var capacity:Double?{soh.map{$0*0.27}}
    var remaining:Double?{
        guard let capacity,let display else{return nil}
        return capacity*display/100
    }
    var power:Double{volts*amps/1000}
    var valid:[Int]{cells.compactMap{$0}}
    var spread:Int?{valid.count==96 ? valid.max()!-valid.min()! : nil}
    init(_ frames:[[Int]])throws{
        let a=frames[0], b=frames[4]
        guard a.count>=30,a[4]<=200 else{throw Failure("Немає даних BMS 2101. Перевір живлення авто та профіль 27 кВт·год.")}
        connected=a[9] & 0xE0 != 0
        if a.count>=55 {rpm=Int(Int16(truncatingIfNeeded:a[53]*256+a[54]))}
        minCell=a[26];maxCell=a[24];minMV=a[25]*20;maxMV=a[23]*20
        soc=Double(a[4])/2
        volts=Double(a[12]*256+a[13])/10
        amps=Double(Int16(truncatingIfNeeded:a[10]*256+a[11]))/10
        aux=Double(a[29])/10
        display=b.count>=32 && b[31]<=200 ? Double(b[31])/2 : nil
        if b.count>=31 {
            let hi=b[25]*256+b[26],lo=b[28]*256+b[29]
            if hi>0 && hi<=1000 && lo<=hi {
                detMin=Double(lo)/10
                detMax=Double(hi)/10
            }
        }
        temps=(Array(a[16...20])+(b.count>=12 ? Array(b[9...11]):[-1,-1,-1])).map{$0<0 ? nil : Int(Int8(truncatingIfNeeded:$0))}
        cells=[]
        for f in frames[1...3] {
            for j in 4..<36 {cells.append(f.count>=36 && f[j]>0 && f[j]<255 ? f[j]*20:nil)}
        }
    }
    static func demo(_ tick:Int)->Sample{
        var a=[Int](repeating:0,count:36)
        a[4]=153;a[11]=90+Int(75*sin(Double(tick)/5));a[12]=14;a[13]=68;a[29]=139
        a.replaceSubrange(16...20,with:[19,21,20,19,21])
        var b=a;b[31]=158;b[9]=20;b[10]=22;b[11]=21
        b[25]=0;b[26]=250;b[28]=0;b[29]=170;var f=[a]
        for k in 0..<3 {var c=[Int](repeating:190,count:36);c[6+k]=189;c[18+k]=191;f.append(c)}
        var sample=try! Sample(f+[b])
        let phase=Double(tick)*0.4
        sample.speed=Int(45+20*sin(phase))
        sample.pedal=max(0,55*cos(phase))
        sample.amps=55*cos(phase)
        return sample
    }
}

// Compare each cell with the pack median in complete discharge frames.
struct Balance {
    var count=0
    var sums=Array(repeating:0,count:96)
    var below=Array(repeating:0,count:96)
    mutating func add(_ s:Sample){
        guard s.amps >= 5, s.valid.count==96 else{return}
        let values=s.valid, sorted=values.sorted()
        let median=(sorted[47]+sorted[48])/2
        count+=1
        for i in values.indices {
            let delta=median-values[i]
            sums[i]+=delta
            if delta>=20 {below[i]+=1}
        }
    }
    var summary:String{
        guard count>=5 else{return "Потрібно 5 повних вимірів під час розряду ≥ 5 А. Зібрано: \(count)/5."}
        let ids=(0..<96).filter{below[$0]*2>count && sums[$0]>0}.sorted{sums[$0] == sums[$1] ? $0<$1 : sums[$0]>sums[$1]}
        if ids.isEmpty{return "За \(count) вимірів стійкого відставання не виявлено."}
        return ids.prefix(5).map{i in
            let avg=String(format:"%.1f",Double(sums[i])/Double(count))
            return "№\(i+1)   −\(avg) мВ   (\(below[i])/\(count))"
        }.joined(separator:"     ")
    }
}

struct ChargeSummary {
    var count=0
    var low=Array(repeating:0,count:96)
    var high=Array(repeating:0,count:96)
    mutating func add(_ sample:Sample){
        let v=sample.valid
        guard sample.amps < -1,v.count==96,let a=v.min(),let b=v.max(),a<b else{return}
        count+=1
        for i in v.indices {
            if v[i]==a{low[i]+=1}
            if v[i]==b{high[i]+=1}
        }
    }
    func top(_ totals:[Int])->String{
        let ids=totals.indices.filter{totals[$0]>0}.sorted{totals[$0]==totals[$1] ? $0<$1 : totals[$0]>totals[$1]}
        return ids.prefix(3).map{"№\($0+1) (\(totals[$0])/\(count))"}.joined(separator:", ")
    }
}
