import Foundation
import Darwin
@main struct WorkerTests {
 @MainActor static func main() async throws {
  var ticks=0
  let timer=Task {while !Task.isCancelled {ticks+=1;try? await Task.sleep(for:.milliseconds(10))}}
  defer{timer.cancel()}
  for _ in 0..<10 {
   let started=Date()
   do{_=try await WorkerProcess.execute(executable:URL(fileURLWithPath:"/bin/sleep"),arguments:["30"],timeout:0.08);fatalError("hung worker returned success")}
   catch KeyboardError.workerTimeout {} catch{fatalError("wrong timeout: \(error)")}
   assert(Date().timeIntervalSince(started)<1)
  }
  for (executable, arguments, input) in [
   ("/bin/sh", ["-c", "sleep 2 & printf reply"], Optional<Data>.none),
   ("/bin/sleep", ["30"], Optional(Data(repeating: 65, count: 2_000_000)))
  ] {
   let started=Date()
   do { _=try await WorkerProcess.execute(executable:URL(fileURLWithPath:executable),arguments:arguments,input:input,timeout:0.12);fatalError("Missing total deadline") }
   catch KeyboardError.workerTimeout {}
   assert(Date().timeIntervalSince(started)<1)
  }
  let data=Data("worker roundtrip".utf8)
  let echo=try await WorkerProcess.execute(executable:URL(fileURLWithPath:"/bin/cat"),arguments:[],input:data,timeout:1)
  assert(echo==data && ticks>20)
  do{_=try await WorkerProcess.execute(executable:URL(fileURLWithPath:"/usr/bin/false"),arguments:[],timeout:1);fatalError()}catch KeyboardError.workerFailure{}
  do{_=try await WorkerProcess.execute(executable:URL(fileURLWithPath:"/no/such/worker"),arguments:[],timeout:1);fatalError()}catch{}
  let initial=await BluetoothGate.shared.enabled;assert(!initial)
  await BluetoothGate.shared.enable();let armed=await BluetoothGate.shared.enabled;assert(armed)
  await BluetoothGate.shared.disable();let disarmed=await BluetoothGate.shared.enabled;assert(!disarmed)
  print("PASS: 10 hung children, inherited stdout after exit and blocked stdin all bounded by total deadline; main actor responsive; normal IO, crash and missing executable handled; Bluetooth starts disarmed")
 }
}
