import Foundation
actor FakeDevice: LightingDevice {
 var value=Lighting(effect:1,brightness:170,speed:127,hue:20,saturation:100)
 var mode=0
 var online=true
 var failSave=false
 var applied:[Lighting]=[]
 var saves=0
 var snapshots:[Bool]=[]
 func snapshot(force:Bool) throws -> DeviceSnapshot {
  snapshots.append(force)
  guard online else{throw KeyboardError.disconnected}
  return DeviceSnapshot(lighting:value,mode:mode,battery:BatteryReading(percent:42,millivolts:3800),transport:"Bluetooth")
 }
 func read() throws -> Lighting { guard online else {throw KeyboardError.disconnected};return value }
 func apply(_ new:Lighting,persist:Bool) throws -> Lighting {guard online else {throw KeyboardError.disconnected};value=new;applied.append(new);if persist{saves+=1};return value}
 func save() throws {guard !failSave else {throw KeyboardError.timeout};saves+=1}
 func readOS() throws -> Int {mode}
 func setOS(_ new:Int) throws -> Int {guard [0,2].contains(new) else {throw KeyboardError.invalid};mode=new;return mode}
 func setOnline(_ new:Bool){online=new}
 func setFailure(){failSave=true}
 func reads()->[Bool]{snapshots}
 func report()->(Int,Int){(applied.count,saves)}
}
actor PermissionRecorder {
 var operations:[String]=[]
 func call(_ request:WorkerRequest,_ timeout:TimeInterval)->WorkerReply {
  operations.append(request.operation)
  return WorkerReply(ok:true,permission:true)
 }
 func log()->[String]{operations}
}
@main struct StateTests {
 @MainActor static func main() async throws {
  let suite="pt.bbacelar.q1glass.state-tests.\(UUID().uuidString)",fake=FakeDevice()
  let defaults=UserDefaults(suiteName:suite)!;defer{defaults.removePersistentDomain(forName:suite)}
  let m=LightingModel(defaults:defaults,startPolling:false,device:fake)
  m.refresh();try await Task.sleep(for:.milliseconds(100));assert(m.connected && m.osMode==0 && m.lighting.brightness==170 && m.transport=="Bluetooth" && m.batteryText=="42%")
  var v=m.lighting;v.hue=55;m.edit(v);v.hue=80;m.edit(v);v.hue=123;m.edit(v)
  try await Task.sleep(for:.milliseconds(1600));let stats=await fake.report()
  assert(stats.0==1 && stats.1==1 && m.lighting.hue==123 && !m.busy)
  m.setOS(2);try await Task.sleep(for:.milliseconds(100));assert(m.osMode==2 && !m.osBusy)
  m.setOS(0);try await Task.sleep(for:.milliseconds(100));assert(m.osMode==0)
  await fake.setOnline(false);m.refresh();try await Task.sleep(for:.milliseconds(100));assert(!m.connected && m.message.contains("USB"))
  let before=m.lighting;var ignored=before;ignored.hue=3;m.edit(ignored);assert(m.lighting==before)
  await fake.setOnline(true);m.refresh(force:true);try await Task.sleep(for:.milliseconds(100));assert(m.connected && m.lighting.hue==123)
  await fake.setFailure();var changed=m.lighting;changed.speed=3;m.edit(changed)
  try await Task.sleep(for:.milliseconds(1600));assert(m.connected && m.telemetryDelayed && m.message.contains("confirmou"))
  m.refresh();try await Task.sleep(for:.milliseconds(100));assert(m.connected && m.telemetryDelayed && m.message.contains("confirmou"))
  let recorder=PermissionRecorder()
  defaults.set(true,forKey:"bluetoothFirmwareReady")
  let permissionModel=LightingModel(defaults:defaults,startPolling:false,device:fake,permissionWorker:{request,timeout in await recorder.call(request,timeout)})
  await BluetoothGate.shared.disable()
  permissionModel.checkBluetoothPermission()
  try await Task.sleep(for:.milliseconds(100))
  let operations=await recorder.log(), armed=await BluetoothGate.shared.enabled
  assert(permissionModel.bluetoothAuthorized && !permissionModel.bluetoothActive && !armed && operations==["permission"])
  let batteryDevice=FakeDevice()
  let batteryModel=LightingModel(defaults:defaults,startPolling:false,device:batteryDevice)
  batteryModel.bluetoothActive=true
  batteryModel.refresh(force:true);try await Task.sleep(for:.milliseconds(100))
  batteryModel.poll(now:Date().addingTimeInterval(61),displayAwake:false,keyboardIdle:true)
  var reads=await batteryDevice.reads();assert(reads==[true])
  batteryModel.poll(now:Date().addingTimeInterval(61),displayAwake:true,keyboardIdle:false)
  reads=await batteryDevice.reads();assert(reads==[true])
  batteryModel.poll(now:Date().addingTimeInterval(30),displayAwake:true,keyboardIdle:true)
  try await Task.sleep(for:.milliseconds(100));reads=await batteryDevice.reads();assert(reads==[true,false])
  batteryModel.poll(now:Date().addingTimeInterval(61),displayAwake:true,keyboardIdle:true)
  try await Task.sleep(for:.milliseconds(100));reads=await batteryDevice.reads();assert(reads==[true,false,true])
  await batteryDevice.setOnline(false)
  batteryModel.poll(now:Date().addingTimeInterval(61),displayAwake:true,keyboardIdle:true)
  try await Task.sleep(for:.milliseconds(100));let failedReads=await batteryDevice.reads()
  batteryModel.poll(now:Date().addingTimeInterval(200),displayAwake:true,keyboardIdle:true)
  try await Task.sleep(for:.milliseconds(100));reads=await batteryDevice.reads();assert(reads==failedReads && !batteryModel.connected)
  print("PASS: menu battery refresh is rate limited, skips typing/display sleep and stops after communication failure")
  print("PASS: granting permission never probes, opens or arms Bluetooth")
  print("PASS: live state reading, debounce/latest edit, persistent save, OS mode round trip, offline protection, reconnect, visible unconfirmed save without false disconnect")
 }
}
