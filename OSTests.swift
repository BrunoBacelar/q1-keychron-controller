import Foundation
@main struct OSTests {
 static func main() async {
  let usb=KeyboardUSB()
  do {
   let original=try await usb.readOS()
   let lighting=try await usb.read()
   for mode in [2,0,2,0] {
    guard try await usb.setOS(mode)==mode else {throw KeyboardError.protocolMismatch}
    let fresh=try HIDSession();let reply=try fresh.request([0xac,0],prefix:[0xac,0])
    guard Int(reply[3])==mode && reply[4]==(1<<mode) else {throw KeyboardError.protocolMismatch}
   }
   _=try await usb.setOS(original)
   let after=try await usb.read()
   guard lighting==after else {throw KeyboardError.protocolMismatch}
   do { _=try await usb.setOS(1);throw KeyboardError.protocolMismatch }
   catch KeyboardError.invalid {}
   print("PASS: Mac/Windows switching, fresh-session reading, EEPROM persistence bytes, invalid mode rejected, original mode and lighting restored. Original mode: \(original)")
  } catch {print("FAIL: \(error)");exit(1)}
 }
}
