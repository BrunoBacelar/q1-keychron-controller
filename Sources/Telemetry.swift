import Foundation
struct BatteryReading: Codable, Equatable, Sendable {
    var percent: Int?
    var millivolts: Int?
    var externalPower: Bool = false
    var measuredAt: Date = Date()
    static var unknown: BatteryReading { BatteryReading(percent:nil,millivolts:nil) }
}
struct DeviceSnapshot: Codable, Sendable {
    var lighting: Lighting
    var mode: Int
    var battery: BatteryReading
    var transport: String
    var sequence: UInt8 = 0
    var bluetoothControlSupported: Bool = false
}
enum GlassWire {
    static func crc(_ bytes: [UInt8]) -> UInt8 {
        var crc: UInt8 = 0
        for byte in bytes { crc ^= byte; for _ in 0..<8 { crc = (crc & 0x80) != 0 ? (crc &<< 1) ^ 7 : crc &<< 1 } }
        return crc
    }
    static func crc16(_ bytes:[UInt8]) -> UInt16 {
        var crc:UInt16=0xFFFF
        for byte in bytes {crc ^= UInt16(byte)<<8;for _ in 0..<8 {crc=(crc&0x8000) != 0 ? (crc &<< 1)^0x1021 : crc &<< 1}}
        return crc
    }
    static func command(sequence: UInt8, op: UInt8, payload: [UInt8]) throws -> [UInt8] {
        guard sequence != 0, op <= 3, payload.count == (op == 1 ? 5 : op == 2 ? 1 : 0) else { throw KeyboardError.invalid }
        if op == 1 && payload[0] > 22 { throw KeyboardError.invalid }
        if op == 2 && ![0,2].contains(payload[0]) { throw KeyboardError.invalid }
        let body: [UInt8] = [0xA7,sequence,op] + payload + Array(repeating:0,count:5-payload.count)
        let check=crc16(body)
        return body + [UInt8(check>>8),UInt8(check&255)]
    }
    static func snapshot(_ bytes: [UInt8], transport: String, now: Date = Date()) throws -> DeviceSnapshot {
        guard bytes.count == 15, bytes[0] == 0xD3, bytes[2] == 0, crc(Array(bytes.prefix(14))) == bytes[14], [0,2].contains(bytes[8]) else { throw KeyboardError.protocolMismatch }
        let light = Lighting(effect:Int(bytes[3]),brightness:Int(bytes[4]),speed:Int(bytes[5]),hue:Int(bytes[6]),saturation:Int(bytes[7]))
        guard light.valid, bytes[9] <= 100 || bytes[9] == 255 else { throw KeyboardError.protocolMismatch }
        let valid = bytes[12] & 2 != 0 && bytes[9] != 255
        let battery = BatteryReading(percent:valid ? Int(bytes[9]) : nil, millivolts:valid ? Int(bytes[10]) | Int(bytes[11]) << 8 : nil, externalPower:bytes[12]&1 != 0, measuredAt:now.addingTimeInterval(-Double(bytes[13])))
        return DeviceSnapshot(lighting:light,mode:Int(bytes[8]),battery:battery,transport:transport,sequence:bytes[1],bluetoothControlSupported:true)
    }
}

// Self-synchronizing consumer stream. FF starts a frame; FE escapes a data
// byte FE/FF as FE,00/01, so a fresh response can interrupt an old beacon.
struct ConsumerDecoder {
    private var packet:[UInt8]=[]
    private var collecting=false
    private var escaping=false
    private var lastUsage:UInt16=0
    private var lastAt=Date.distantPast
    mutating func consume(_ usage:UInt16,now:Date=Date()) -> [UInt8]? {
        if usage==lastUsage{return nil};lastUsage=usage
        if usage==0{return nil}
        if usage==0x3FF {packet=[];collecting=true;escaping=false;lastAt=now;return nil}
        guard (0x300...0x3FE).contains(usage),collecting,now.timeIntervalSince(lastAt)<=0.20 else {packet=[];collecting=false;escaping=false;return nil}
        lastAt=now
        if usage==0x3FE {if escaping{collecting=false;packet=[]};escaping=true;return nil}
        var byte=UInt8(usage&255)
        if escaping {guard byte<=1 else{collecting=false;packet=[];escaping=false;return nil};byte += 254;escaping=false}
        packet.append(byte)
        if packet.count==15 {let result=packet;packet=[];collecting=false;return result}
        return nil
    }
}

// Accept only the reserved telemetry usage (or its release), with either
// macOS report layout. Other input reports never reach the stream decoder.
enum ConsumerReport {
    static func usage(reportID:UInt32,bytes:[UInt8])->UInt16? {
        let offset:Int
        if [3,7].contains(bytes.count),bytes.first==0x0A {offset=1}
        else if [2,6].contains(bytes.count),reportID==0x0A {offset=0}
        else{return nil}
        let value=UInt16(bytes[offset])|UInt16(bytes[offset+1])<<8
        if value==0 || (0x300...0x3FF).contains(value) {return value}
        return nil
    }
}
