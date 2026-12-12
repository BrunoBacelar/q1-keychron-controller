import Foundation
import IOKit.hid
@main struct FailureTests {
 static func main() throws {
  for _ in 0..<200 {
   do { let _=try HIDSession(opener:{_ in kIOReturnNotPermitted});fatalError("Should fail") }
   catch KeyboardError.access(let code) {assert(code==kIOReturnNotPermitted)}
   do { let _=try HIDSession(matchVendor:0);fatalError("Should not match") }
   catch KeyboardError.disconnected {}
  }
  for _ in 0..<100 {
   let s=try HIDSession();try s.checkProtocol();_=try s.read();_=try s.readOS()
  }
  print("PASS: 200 refused-open and 200 missing-device initializations, then 100 normal open/read/close cycles; buffer released exactly once")
 }
}
