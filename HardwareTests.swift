import Foundation
@main struct HardwareTests {
 static func main() async {
  let usb=KeyboardUSB()
  do {
   let original=try await usb.read()
   try JSONEncoder().encode(original).write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
   do {
    for effect in 1...22 {
     let wanted=Lighting(effect:effect,brightness:144,speed:91,hue:57,saturation:173)
     let actual=try await usb.apply(wanted)
     print("effect",effect,"actual",actual)
     guard actual.effect==effect && abs(actual.brightness-wanted.brightness)<=2 && actual.speed==91 && actual.hue==57 && actual.saturation==173 else {throw KeyboardError.protocolMismatch}
    }
    for value in [0,255] {
     let actual=try await usb.apply(Lighting(effect:1,brightness:value,speed:value,hue:value,saturation:value))
     print("extreme",value,"actual",actual)
     guard abs(actual.brightness-value)<=1 && actual.speed==value && actual.hue==value && actual.saturation==value else {throw KeyboardError.protocolMismatch}
    }
    var off=original;off.effect=0
    guard try await usb.apply(off).effect==0 else {throw KeyboardError.protocolMismatch}
    let restored=try await usb.apply(original,persist:true)
    guard restored==original else {throw KeyboardError.protocolMismatch}
    print("PASS: 22 effects, brightness/hue/saturation/speed extremes, power off/on, persistent save and exact restoration: \(original)")
   } catch {
    _ = try await usb.apply(original,persist:true);throw error
   }
  } catch { print("FAIL: \(error)");exit(1) }
 }
}
