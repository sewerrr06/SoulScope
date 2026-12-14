import SwiftUI

private func rgb(_ h:Int)->Color{
    Color(red:Double(h>>16)/255,green:Double((h>>8)&255)/255,blue:Double(h&255)/255)
}
private let shell=rgb(0xE6E7E9), ink=rgb(0x16171A), lcd=rgb(0x1C1D21)
private let seam=rgb(0xC2C4C8), grid=rgb(0x2E3036), muted=rgb(0xADB2BC)
private let signal=rgb(0xFF3B1D), yellow=rgb(0xEAB308), led=rgb(0x10B981), cobalt=rgb(0x1D4ED8)
private func mono(_ size:CGFloat,_ weight:Font.Weight = .medium)->Font {
    .system(size:size,weight:weight,design:.monospaced).monospacedDigit()
}
private func engrave(_ title:String,_ size:CGFloat=10)->Text{
    Text(title.uppercased()).font(.system(size:size,weight:.bold)).tracking(size*0.06)
}
private extension View {
    func screen()->some View{
        foregroundStyle(.white).background(ink).padding(2).background(Color.black)
            .overlay(Rectangle().strokeBorder(rgb(0x45474D),lineWidth:1))
    }
}
private struct Key:ButtonStyle{
    var hot=false
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration c:Configuration)->some View{
        c.label.font(.system(size:10,weight:.bold)).tracking(0.6)
            .padding(.horizontal,10).frame(height:27)
            .foregroundStyle(enabled ? ink:rgb(0x85878B))
            .background(hot && enabled ? signal:rgb(0xF6F6F5))
            .border(ink).background(ink.offset(x:c.isPressed ? 0:2,y:c.isPressed ? 0:2))
            .offset(y:c.isPressed ? 2:0)
    }
}
private struct Switch:ToggleStyle{
    func makeBody(configuration c:Configuration)->some View{
        Button{c.isOn.toggle()}label:{
            HStack(spacing:6){
                Rectangle().fill(c.isOn ? signal:ink).frame(width:28,height:14)
                    .overlay(alignment:c.isOn ? .trailing:.leading){
                        Rectangle().fill(.white).frame(width:10,height:10).padding(2)
                    }
                c.label.font(.system(size:10,weight:.bold)).tracking(0.6)
            }
        }.buttonStyle(.plain)
    }
}
extension Sample {
    var channels:[Double?]{
        [soc,display,volts,amps,aux,soh,capacity,remaining,power,pedal,speed.map(Double.init)]
        + temps.map{$0.map(Double.init)}
    }
}
private let names=["ЗАРЯД BMS","НА ПАНЕЛІ","БАТАРЕЯ","СТРУМ","МЕРЕЖА 12 В","SOH ≈","ЄМНІСТЬ ≈","ДОСТУПНО ≈","ПОТУЖНІСТЬ","ПЕДАЛЬ","ШВИДКІСТЬ"]
private let units=["%","%","В","А","В","%","кВт·год","кВт·год","кВт","%","км/год"]
private let scales:[Double]=[100,100,420,250,16,100,27,27,100,100,180]
private struct Meter:View {
    let i:Int
    let value:Double?
    let range:ClosedRange<Double>?
    var small:Bool{ i>=11 }
    var body:some View{
        let title=small ? "МОДУЛЬ "+String(i-10):names[i]
        let unit=small ? "°C":units[i]
        let fraction=abs(value ?? 0)/(small ? 60:scales[i])
        VStack(alignment:.leading,spacing:3){
            HStack(spacing:5){
                Text(String(format:"%02d /",i+1)).font(mono(10)).foregroundStyle(muted)
                engrave(title,small ? 9:10)
            }
            HStack(alignment:.firstTextBaseline,spacing:4){
                Text(value.map{small || i==10 ? String(Int($0)):fmt($0)} ?? "—")
                    .font(mono(small ? 18:23,.semibold))
                Text(unit).font(mono(10)).foregroundStyle(muted)
            }
            Text(range.map{small ? "\(Int($0.lowerBound)) … \(Int($0.upperBound))":"↓"+fmt($0.lowerBound)+"  ↑"+fmt($0.upperBound)} ?? "—  /  —")
                .font(mono(10)).foregroundStyle(muted)
            Canvas{ctx,size in
                let n=small ? 12:22
                let w=size.width/CGFloat(n)
                for j in 0..<n{
                    let rect=CGRect(x:CGFloat(j)*w,y:0,width:max(1,w-2),height:size.height)
                    ctx.fill(Path(rect),with:.color(Double(j)<fraction*Double(n) ? (i==9 ? yellow:seam):rgb(0x383B41)))
                }
            }.frame(height:5).padding(.top,2)
        }.lineLimit(1).minimumScaleFactor(0.72).padding(.horizontal,9).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading).background(lcd)
    }
}
private extension Flow {
    var trace:Color{
        switch self{
        case .discharge:return signal
        case .regen:return yellow
        case .plug:return rgb(0x7098FF)
        case .input:return muted
        case .idle:return .white
        }
    }
}
private let clockText:DateFormatter={
    let f=DateFormatter();f.dateFormat="HH:mm:ss";return f
}()
private struct Scope:View{
    let data:[Sample]
    let trip:Bool
    let simulated:Bool
    @State private var position:CGFloat?
    private let left:CGFloat=48,right:CGFloat=14
    var body:some View{
        let end=data.last?.date ?? Date()
        let span=max(10,end.timeIntervalSince(data.first?.date ?? end))
        let start=end.addingTimeInterval(-span)
        let target=start.addingTimeInterval(Double(position ?? 1)*span)
        let selected=position==nil ? data.last:data.min{abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target))}
        let limit=max(1,ceil((data.map{abs($0.power)}.max() ?? 0)*1.05))
        let lower:Double=trip ? 100:max(5,ceil(data.map{abs($0.amps)}.max() ?? 0))
        VStack(spacing:0){
            HStack{
                if simulated {
                    engrave("ДЕМО · СИМУЛЯЦІЯ БЕЗ АВТО",11).foregroundStyle(ink).padding(5).background(yellow)
                }
                engrave(position==nil ? "TIME BASE":"CURSOR").foregroundStyle(muted)
                Text(selected.map{clockText.string(from:$0.date)} ?? "--:--:--").font(mono(12))
                Spacer()
                Text(selected?.flow.rawValue.uppercased() ?? "STANDBY").foregroundStyle(selected?.flow.trace ?? muted).font(mono(12,.bold))
            }.padding(.horizontal,12).frame(height:32).background(lcd)
            Canvas{ctx,size in
                let w=size.width-left-right
                let h=(size.height-76)/2
                func x(_ r:Sample)->CGFloat{left+w*r.date.timeIntervalSince(start)/span}
                func line(_ a:CGPoint,_ b:CGPoint,_ color:Color,_ width:CGFloat=1){
                    var p=Path();p.move(to:a);p.addLine(to:b)
                    ctx.stroke(p,with:.color(color),lineWidth:width)
                }
                func label(_ t:String,_ x:CGFloat,_ y:CGFloat,_ color:Color=muted,_ anchor:UnitPoint = .center,_ fontSize:CGFloat=10){
                    ctx.draw(Text(t).font(mono(fontSize)).foregroundColor(color),at:CGPoint(x:x,y:y),anchor:anchor)
                }
                for channel in 0...1{
                    let top=CGFloat(channel)*(h+28)+27
                    let bound=channel==0 ? limit:lower
                    let positive=channel==1 && trip
                    let unit=channel==0 ? "кВт":(trip ? "%":"А")
                    let readout=channel==0 ? selected?.power:(trip ? selected?.pedal:selected?.amps)
                    label(channel==0 ? "CH-09 // POWER":(trip ? "CH-10 // ACCELERATOR":"CH-04 // CURRENT"),12,top-14,.white,.leading,11)
                    label((readout.map(fmt) ?? "—")+" "+unit,size.width-right,top-14,channel==0 ? .white:yellow,.trailing,13)
                    for j in 0...10 {
                        let u=left+w*CGFloat(j)/10
                        line(.init(x:u,y:top),.init(x:u,y:top+h),grid)
                    }
                    for j in 0...4{
                        let y=top+h*CGFloat(j)/4
                        line(.init(x:left,y:y),.init(x:left+w,y:y),j==2 && !positive ? rgb(0x62656B):grid)
                        if j%2==0{label(String(Int(bound*(1-Double(j)/(positive ? 4:2)))),left-6,y,muted,.trailing)}
                    }
                    for u in [left,left+w]{for y in [top,top+h]{label("+",u,y)}}
                    var previous:CGPoint?
                    for r in data{
                        let v:Double?=channel==0 ? r.power:(trip ? r.pedal:r.amps)
                        guard let v else{previous=nil;continue}
                        let y=top+h*(1-v/bound)/(positive ? 1:2)
                        let pt=CGPoint(x:x(r),y:y)
                        let color=channel==0 ? r.flow.trace:yellow
                        if let previous{line(previous,pt,color,1.8)}
                        if r.date==selected?.date{ctx.fill(Path(CGRect(x:pt.x-3,y:pt.y-3,width:6,height:6)),with:.color(.white))}
                        previous=pt
                    }
                }
                for j in 0...4{
                    let t=Double(j)/4
                    label(clockText.string(from:start.addingTimeInterval(span*t)),left+w*t,size.height-10,muted,j==4 ? .trailing:.center)
                }
                if position != nil,let r=selected{
                    let u=x(r)
                    line(.init(x:u,y:27),.init(x:u,y:size.height-20),.white,1)
                }
            }.contentShape(Rectangle()).overlay{
                GeometryReader{g in
                    Color.clear.contentShape(Rectangle()).onContinuousHover{phase in
                        switch phase{
                        case .active(let p):position=min(1,max(0,(p.x-left)/(g.size.width-left-right)))
                        case .ended:position=nil
                        }
                    }
                }
            }
            HStack(spacing:14){
                ForEach([Flow.discharge,.regen,.plug],id:\.rawValue){f in
                    HStack(spacing:5){Rectangle().fill(f.trace).frame(width:12,height:3);engrave(f.rawValue,9)}
                }
                Spacer()
            }.padding(.horizontal,12).frame(height:27).background(lcd)
        }.screen().help("Наведи курсор на графік для синхронного зрізу останніх 120 знімків")
    }
}
private struct Console:View{
    @ObservedObject var m:Monitor
    var body:some View{
        VStack(spacing:10){
            HStack(spacing:12){
                Menu{
                    ForEach(m.ports,id:\.self){p in Button(p){m.path=p}}
                }label:{Text(m.path.isEmpty ? "OBDII · Bluetooth LE":m.path).font(mono(11)).lineLimit(1)}
                    .menuStyle(.borderlessButton).frame(width:175).padding(6).background(.white).border(seam).disabled(m.running)
                Button{m.scan()}label:{Image(systemName:"arrow.clockwise")}.disabled(m.running).help("Оновити порти")
                Toggle(m.trip ? "ГРУПАМИ":"ЦІЛЬ 1 ГЦ",isOn:$m.fast).disabled(m.running).help("Увімкнено — одна додаткова група за цикл. Вимкнено — усі групи за цикл.")
                Toggle("ПОЇЗДКА",isOn:$m.trip).disabled(m.running).help("Педаль і швидкість VMCU можуть знизити частоту опитування")
                Spacer()
                if m.running {
                    Button("СТОП"){m.stop()}.buttonStyle(Key(hot:true))
                }else{
                    Button("СИМУЛЯЦІЯ"){m.start(true)}
                    Button("ПІДКЛЮЧИТИ"){m.start(false)}.buttonStyle(Key(hot:true)).disabled(m.path.isEmpty)
                }
                Button("ЕКСПОРТ CSV"){m.save()}.disabled(m.rows.isEmpty)
            }.toggleStyle(Switch())
            Rectangle().fill(seam).frame(height:1)
            HStack(spacing:10){
                engrave("LOG /")
                if m.left>0{
                    Text(String(format:"● %02d:%02d:%02d",m.left/3600,m.left/60%60,m.left%60)).foregroundStyle(.white).padding(6).background(ink)
                    Button("ЗАВЕРШИТИ ЗАПИС"){m.endLog()}.buttonStyle(Key(hot:true))
                }else{
                    TextField("10",text:$m.duration).textFieldStyle(.plain).multilineTextAlignment(.center).frame(width:48).padding(6).background(.white).border(seam)
                    Button(m.seconds ? "С ▾":"ХВ ▾"){m.seconds.toggle()}.help("Змінити одиницю тривалості")
                    Button("● ЗАПИС"){m.beginLog()}.disabled(!m.running || m.period<1 || m.period>86400)
                    if m.period<1 || m.period>86400{Text("1 с … 24 год")}
                }
                if let url=m.logURL{
                    Button("ФАЙЛ ↗"){NSWorkspace.shared.activateFileViewerSelecting([url])}.help(m.logInfo)
                }
                Spacer()
                let info=m.logInfo.isEmpty ? m.status:m.logInfo+" · "+m.status
                Text(info).lineLimit(1).truncationMode(.middle).help(info)
            }.font(mono(11))
        }.buttonStyle(Key()).padding(.horizontal,12).padding(.vertical,10).background(shell).border(seam)
    }
}
private struct Matrix:View{
    @ObservedObject var m:Monitor
    var body:some View{
        let r=m.rows.last
        let cells=r?.valid ?? []
        let lo=cells.min(),hi=cells.max()
        VStack(spacing:8){
            HStack{
                engrave("BMS / Матриця комірок",11)
                Text("\(cells.count)/96   мВ").font(mono(11))
                Spacer()
                if let d=r?.spread,let lo,let hi{
                    Text("↓ "+String(lo)).foregroundStyle(yellow)
                    Text("↑ "+String(hi)).foregroundStyle(signal)
                    Text("Δ "+String(d)+" мВ")
                }else{Text("Δ —")}
            }.font(mono(13,.semibold))
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:1),count:12),spacing:1){
                ForEach(0..<96,id:\.self){i in
                    let v=r?.cells[i]
                    let color:Color = v==nil || lo==hi ? .white:(v==hi ? signal:(v==lo ? yellow:.white))
                    HStack(spacing:4){
                        Text(String(format:"%02d",i+1)).font(mono(9)).foregroundStyle(muted)
                        Text(v.map(String.init) ?? "—").font(mono(13,.semibold)).foregroundStyle(color)
                    }.frame(maxWidth:.infinity).frame(height:24).background(lcd)
                }
            }.background(rgb(0x393B41))
            HStack{
                engrave("Крок 20 мВ · Колір позначає крайні значення",9)
                Spacer()
                if let r,r.group != 0{Text("BMS ↓ #\(r.minCell) \(r.minMV)   ↑ #\(r.maxCell) \(r.maxMV)  /  4 ЦИКЛИ").font(mono(10))}
            }.foregroundStyle(muted)
        }.padding(10).screen()
    }
}
struct Dashboard:View{
    @ObservedObject var m:Monitor
    private var header:some View{
        HStack(spacing:12){
            Canvas{ctx,_ in
                for i in 0...2 {
                    var p=Path()
                    let x=CGFloat(i*11)
                    p.move(to:.init(x:x,y:29));p.addLine(to:.init(x:x+10,y:2))
                    ctx.stroke(p,with:.color(i==2 ? signal:ink),lineWidth:7)
                }
            }.frame(width:34,height:31).padding(.leading,4)
            Text("SoulScope").font(.system(size:27,weight:.black)).tracking(-1.1)
            Rectangle().fill(seam).frame(width:1,height:32)
            VStack(alignment:.leading,spacing:3){
                engrave("Kia Soul EV  /  Battery analyzer")
                Text("PS EV   ·   2014   /   27 кВт·год").font(mono(10))
            }
            Spacer()
            Circle().fill(m.running ? (m.demo ? yellow:(m.rows.isEmpty ? signal:led)):rgb(0x979A9E)).frame(width:8,height:8).overlay(Circle().stroke(ink,lineWidth:1))
            engrave(m.demo ? (m.running ? "ДЕМО":"ДЕМО / СТОП"):(m.running ? (m.rows.isEmpty ? "ЗВ’ЯЗОК…":"LIVE"):"OFFLINE"),11)
            Canvas{ctx,_ in
                for j in 0..<37 where j%7 != 0{
                    ctx.fill(Path(CGRect(x:j*3,y:0,width:j%3==0 ? 2:1,height:19)),with:.color(ink))
                }
            }.frame(width:111,height:19)
            Text("SS–27\nREV 02").font(mono(10,.bold))
        }.frame(height:42)
    }
    private func meters(_ ids:[Int],_ columns:Int,_ height:CGFloat)->some View{
        let vals=m.rows.last?.channels ?? []
        return LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:1),count:columns),spacing:1){
            ForEach(ids,id:\.self){i in
                Meter(i:i,value:vals.indices.contains(i) ? vals[i]:nil,range:m.limits[i]).frame(height:height)
            }
        }.background(rgb(0x404249)).screen()
    }
    private var analysis:some View{
        VStack(alignment:.leading,spacing:8){
            engrave("Розряд   /   відставання від медіани",11)
            Text(m.balance.summary.replacingOccurrences(of:"     ",with:"\n")).font(mono(11)).lineSpacing(3)
            Text("До 5 комірок із відставанням ≥ 20 мВ у понад половині вимірів. У дужках — частота.").font(.system(size:11))
            Divider()
            engrave("Вхідний струм   /   екстремуми",11)
            if m.charge.count>0{
                HStack(spacing:4){
                    ForEach([true,false],id:\.self){low in
                        VStack(alignment:.leading,spacing:4){
                            Text(low ? "MIN":"MAX").font(mono(10,.bold))
                            Text(m.charge.top(low ? m.charge.low:m.charge.high).replacingOccurrences(of:", ",with:"\n")).font(mono(10)).lineSpacing(2)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }else{Text("—").font(mono(11))}
            Spacer(minLength:0)
            Divider()
            Text("≈ Оцінка для 27 кВт·год за деградацією BMS. Залишок за зарядом на панелі.").font(.system(size:11))
        }.fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,minHeight:262,alignment:.topLeading).padding(10).background(shell).border(seam)
    }
    var body:some View{
        VStack(spacing:9){
            header
            Console(m:m)
            ScrollView{
                VStack(spacing:9){
                    if m.rows.isEmpty {
                        HStack{
                            engrave("01 / Підключення")
                            Text("Увімкни запалювання й Bluetooth, вибери OBDII та натисни «Підключити». Новий сеанс очищає попередні знімки.").font(.system(size:11))
                            Spacer()
                        }.padding(8).background(shell).border(seam)
                    }
                    HStack(spacing:9){
                        Scope(data:Array(m.rows.suffix(120)),trip:m.trip || m.demo,simulated:m.demo)
                        meters(Array(0..<8),2,86).frame(width:330)
                    }.frame(height:351)
                    if m.trip || m.demo{meters([8,9,10],3,84)}
                    meters(Array(11...18),8,75)
                    HStack(alignment:.top,spacing:9){
                        Matrix(m:m)
                        analysis.frame(width:300)
                    }
                }.padding(.trailing,2)
            }
        }.foregroundStyle(ink).padding(14).frame(minWidth:1010,minHeight:670)
        .background(Canvas{ctx,size in
            for x in stride(from:6,to:size.width,by:8){
                for y in stride(from:6,to:size.height,by:8){ctx.fill(Path(CGRect(x:x,y:y,width:1,height:1)),with:.color(seam))}
            }
        }.background(shell))
        .preferredColorScheme(.light).onAppear{
            m.scan()
            if CommandLine.arguments.contains("--trip"){m.trip=true}
            if CommandLine.arguments.contains("--connect-ble") && !m.running {m.start(false)}

        }.onDisappear{m.stop()}
    }
}
#if !TIMER_TEST
@main struct SoulScope:App{
    @StateObject var model=Monitor()
    var body:some Scene{Window("SoulScope",id:"main"){Dashboard(m:model)}.defaultSize(width:1160,height:845)}
}
#endif
