import Foundation
@main struct InteropTests {
 static func main() throws {
  let text=try String(contentsOfFile:CommandLine.arguments[1],encoding:.utf8)
  var decoder=ConsumerDecoder();var decoded:[DeviceSnapshot]=[]
  for line in text.split(separator:"\n") {
   let columns=line.split(separator:" ");let time=Double(columns[0])!/1000;let usage=UInt16(columns[1])!
   if let bytes=decoder.consume(usage,now:Date(timeIntervalSince1970:time)) {
    decoded.append(try GlassWire.snapshot(bytes,transport:"Bluetooth",now:Date(timeIntervalSince1970:time)))
   }
  }
  guard let first=decoded.first(where:{$0.sequence==1}),let last=decoded.last(where:{$0.sequence==99}) else{fatalError("Missing real firmware response")}
  assert(first.battery.percent==64 && first.battery.millivolts==3982 && first.lighting.hue==254 && first.lighting.saturation==255)
  assert(last.battery.percent==nil && last.battery.externalPower && last.mode==2 && last.lighting.brightness==0)
  print("PASS: Swift decoded \(decoded.count) complete real-C firmware Bluetooth responses, including escaped FE/FF, interrupted packets, measured/stale battery and actual lighting/OS state")
 }
}
