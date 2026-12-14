import CoreBluetooth
final class BLE:NSObject,ELM,CBCentralManagerDelegate,CBPeripheralDelegate{
    private let q=DispatchQueue(label:"soul.ble")
    private let signal=DispatchSemaphore(value:0)
    private var manager:CBCentralManager!
    private var device:CBPeripheral?
    private var tx:CBCharacteristic?
    private var rx:CBCharacteristic?
    private var errorText:String?
    private var buffer=""
    private var waiting=false
    func connect()throws{
        q.sync{waiting=true;manager=CBCentralManager(delegate:self,queue:q)}
        try awaitReply(15,"OBDII BLE не знайдено або немає відповіді")
    }
    func disconnect(){
        q.sync{
            if manager?.state == .poweredOn {
                manager.stopScan()
                if let device {manager.cancelPeripheralConnection(device)}
            }
        }
    }
    private func finish(_ message:String?=nil){
        if let message {errorText=message}
        if waiting {waiting=false;signal.signal()}
    }
    private func awaitReply(_ seconds:Int,_ message:String)throws{
        guard signal.wait(timeout:.now()+Double(seconds)) == .success else{throw Failure(message)}
        if let e=q.sync(execute:{errorText}){throw Failure(e)}
    }
    func centralManagerDidUpdateState(_ c:CBCentralManager){
        switch c.state{
        case .poweredOn:c.scanForPeripherals(withServices:[CBUUID(string:"FFF0")])
        case .unknown,.resetting:break
        default:finish("Увімкни Bluetooth і дозволь доступ для SoulScope в параметрах macOS.")
        }
    }
    func centralManager(_ c:CBCentralManager,didDiscover p:CBPeripheral,advertisementData a:[String:Any],rssi:NSNumber){
        guard device==nil,(a[CBAdvertisementDataLocalNameKey] as? String ?? p.name)?.uppercased()=="OBDII" else{return}
        c.stopScan();device=p;p.delegate=self;c.connect(p)
    }
    func centralManager(_ c:CBCentralManager,didConnect p:CBPeripheral){p.discoverServices([CBUUID(string:"FFF0")])}
    func centralManager(_ c:CBCentralManager,didFailToConnect p:CBPeripheral,error:Error?){finish("Помилка підключення BLE")}
    func centralManager(_ c:CBCentralManager,didDisconnectPeripheral p:CBPeripheral,error:Error?){finish("OBDII від’єднано")}
    func peripheral(_ p:CBPeripheral,didDiscoverServices error:Error?){
        guard let s=p.services?.first(where:{$0.uuid.uuidString=="FFF0"}) else{return finish("Немає FFF0")}
        p.discoverCharacteristics(nil,for:s)
    }
    func peripheral(_ p:CBPeripheral,didDiscoverCharacteristicsFor s:CBService,error:Error?){
        let all=s.characteristics ?? []
        let writers=all.filter{$0.properties.contains(.write) || $0.properties.contains(.writeWithoutResponse)}
        tx=writers.first{$0.uuid.uuidString=="FFF2"} ?? writers.first
        rx=all.first{$0.properties.contains(.notify)}
        guard let rx,tx != nil else{return finish("Немає каналів BLE")}
        p.setNotifyValue(true,for:rx)
    }
    func peripheral(_ p:CBPeripheral,didUpdateNotificationStateFor c:CBCharacteristic,error:Error?){
        finish(c.isNotifying ? nil:"BLE не приймає сповіщення")
    }
    func peripheral(_ p:CBPeripheral,didWriteValueFor c:CBCharacteristic,error:Error?){
        if error != nil {finish("Помилка запису BLE")}
    }
    func peripheral(_ p:CBPeripheral,didUpdateValueFor c:CBCharacteristic,error:Error?){
        guard waiting,c==rx,let data=c.value else{return}
        buffer+=String(decoding:data,as:UTF8.self)
        if buffer.contains(">"){finish()}
    }
    func ask(_ cmd:String)throws->String{
        try q.sync{
            guard errorText==nil,let device,device.state == .connected,let tx else{throw Failure(errorText ?? "BLE від’єднано")}
            buffer="";waiting=true
            device.writeValue(Data((cmd+"\r").utf8),for:tx,type:tx.properties.contains(.writeWithoutResponse) ? .withoutResponse:.withResponse)
        }
        try awaitReply(6,"Немає відповіді BLE на "+cmd)
        return q.sync{String(buffer.prefix{$0 != ">"})}
    }
}
