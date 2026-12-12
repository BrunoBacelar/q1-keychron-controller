import Foundation
@main struct WireTests {
 static func main() throws {
  assert(GlassWire.crc(Array("123456789".utf8))==0xF4 && GlassWire.crc16(Array("123456789".utf8))==0x29B1)
  for u:UInt16 in [0]+Array(0x300...0x3FF) {
   let raw=[UInt8(u&255),UInt8(u>>8)]
   assert(ConsumerReport.usage(reportID:0x0A,bytes:raw)==u)
   assert(ConsumerReport.usage(reportID:0x0A,bytes:[0x0A]+raw)==u)
   assert(ConsumerReport.usage(reportID:0,bytes:[0x0A]+raw)==u)
   assert(ConsumerReport.usage(reportID:0x0A,bytes:raw+[0,0,0,0])==u)
   assert(ConsumerReport.usage(reportID:0x0A,bytes:[0x0A]+raw+[0,0,0,0])==u)
  }
  assert(ConsumerReport.usage(reportID:1,bytes:[4,0,0,0,0,0])==nil)
  var lines:[String]=[]
  for e in 0...22 {
   let packet=try GlassWire.command(sequence:UInt8(e+1),op:1,payload:[UInt8(e),123,127,244,100])
   assert(packet.count==10 && GlassWire.crc16(Array(packet.prefix(8)))==(UInt16(packet[8])<<8|UInt16(packet[9])))
   lines.append(packet.map{String(format:"%02x",$0)}.joined())
  }
  for mode:UInt8 in [0,2] {lines.append(try GlassWire.command(sequence:70+mode,op:2,payload:[mode]).map{String(format:"%02x",$0)}.joined())}
  for op:UInt8 in [0,3] {lines.append(try GlassWire.command(sequence:80+op,op:op,payload:[]).map{String(format:"%02x",$0)}.joined())}
  var frame:[UInt8]=[0xD3,1,0,7,253,127,0,255,0,64,0x8E,0x0F,2,2]
  frame.append(GlassWire.crc(frame))
  let value=try GlassWire.snapshot(frame,transport:"Bluetooth",now:Date(timeIntervalSince1970:100))
  assert(value.battery.percent==64 && value.battery.millivolts==3982 && value.lighting.effect==7 && value.battery.measuredAt==Date(timeIntervalSince1970:98))
  for i in frame.indices {for bit in 0..<8 {var bad=frame;bad[i] ^= 1<<bit;do{_=try GlassWire.snapshot(bad,transport:"Bluetooth");fatalError("Corruption accepted")}catch{}}}
  frame[9]=255;frame[12]=1;frame[14]=GlassWire.crc(Array(frame.prefix(14)))
  let unknown=try GlassWire.snapshot(frame,transport:"USB");assert(unknown.battery.percent==nil && unknown.battery.millivolts==nil && unknown.battery.externalPower)
  do{_=try GlassWire.command(sequence:1,op:2,payload:[1]);fatalError()}catch KeyboardError.invalid{}
  // All byte values, including escape and start markers, survive streaming.
  for value:UInt8 in [0,1,127,253,254,255] {
   var body:[UInt8]=[0xD3,1,0,7,value,127,value,255,0,64,0x8E,0x0F,2,2]
   body.append(GlassWire.crc(body));var decoder=ConsumerDecoder();var decoded:[UInt8]?
   var stream:[UInt16]=[0x3FF]
   for byte in body {if byte>=254 {stream += [0x3FE,0x300|UInt16(byte-254)]}else{stream.append(0x300|UInt16(byte))}}
   for usage in stream {_=decoder.consume(0);if let result=decoder.consume(usage){decoded=result}}
   assert(decoded==body)
  }
  try lines.joined(separator:"\n").write(toFile:CommandLine.arguments[1],atomically:true,encoding:.utf8)
  print("PASS: Swift encodes all 23 lighting states, both OS modes, get/save; CRC standard vector, all 120 telemetry bit corruptions rejected, real/unknown battery decoding")
 }
}
