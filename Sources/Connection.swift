import Foundation
actor ConnectionCache {
    var latest:DeviceSnapshot?
    private var occupied=false
    private var waiters:[CheckedContinuation<Void,Never>]=[]
    private var circuitOpen=false
    func acquire() async {if !occupied{occupied=true;return};await withCheckedContinuation{waiters.append($0)}}
    func release(){if waiters.isEmpty{occupied=false}else{waiters.removeFirst().resume()}}
    func trip(){circuitOpen=true}
    func reset(){circuitOpen=false}
    var blocked:Bool{circuitOpen}
    func store(_ value:DeviceSnapshot){latest=value}
}
final class KeyboardConnection: LightingDevice, @unchecked Sendable {
    private let cache=ConnectionCache()
    private func call(_ request:WorkerRequest,timeout:TimeInterval=7) async throws -> WorkerReply {
        await cache.acquire();defer{Task{await cache.release()}}
        try Task.checkCancellation()
        guard !(await cache.blocked) else{throw KeyboardError.workerTimeout}
        do{return try await WorkerProcess.call(request,timeout:timeout)}
        catch KeyboardError.workerTimeout {await cache.trip();await BluetoothGate.shared.disable();throw KeyboardError.workerTimeout}
        catch KeyboardError.workerFailure {await cache.trip();await BluetoothGate.shared.disable();throw KeyboardError.workerFailure}
        catch is CancellationError {throw CancellationError()}
        catch {throw error}
    }
    func snapshot(force:Bool) async throws -> DeviceSnapshot {
        if force {await cache.reset()}
        guard !(await cache.blocked) else{throw KeyboardError.workerTimeout}
        let btEnabled=await BluetoothGate.shared.enabled
        if btEnabled {
            // Never generate Bluetooth reports from the background poll timer.
            if !force {
                guard let value=await BluetoothGate.shared.cached() else{throw KeyboardError.bluetoothActivationRequired}
                return value
            }
            let reply=try await call(WorkerRequest(operation:"bt-snapshot"))
            guard let value=reply.snapshot else{throw KeyboardError.protocolMismatch}
            await BluetoothGate.shared.store(value);await cache.store(value);return value
        }
        do {
            let reply=try await call(WorkerRequest(operation:"usb-snapshot"),timeout:3)
            guard let value=reply.snapshot else{throw KeyboardError.protocolMismatch}
            await cache.store(value);return value
        }catch KeyboardError.disconnected {throw KeyboardError.bluetoothActivationRequired}
    }
    func read() async throws -> Lighting {try await snapshot(force:false).lighting}
    func readOS() async throws -> Int {try await snapshot(force:false).mode}
    func apply(_ value:Lighting,persist:Bool) async throws -> Lighting {
        guard value.valid else{throw KeyboardError.invalid}
        guard !(await cache.blocked) else{throw KeyboardError.workerTimeout}
        let bt=await BluetoothGate.shared.enabled
        let reply=try await call(WorkerRequest(operation:bt ? "bt-apply" : "usb-apply",lighting:value,persist:bt ? false : persist))
        guard let snapshot=reply.snapshot else{throw KeyboardError.protocolMismatch}
        await cache.store(snapshot);if bt{await BluetoothGate.shared.store(snapshot);if persist{try await save()}}
        return snapshot.lighting
    }
    func setOS(_ mode:Int) async throws -> Int {
        guard [0,2].contains(mode) else{throw KeyboardError.invalid}
        guard !(await cache.blocked) else{throw KeyboardError.workerTimeout}
        let bt=await BluetoothGate.shared.enabled
        let reply=try await call(WorkerRequest(operation:bt ? "bt-mode" : "usb-mode",mode:mode))
        guard let snapshot=reply.snapshot else{throw KeyboardError.protocolMismatch}
        await cache.store(snapshot);if bt{await BluetoothGate.shared.store(snapshot)}
        return snapshot.mode
    }
    func save() async throws {
        guard !(await cache.blocked) else{throw KeyboardError.workerTimeout}
        let bt=await BluetoothGate.shared.enabled
        let reply=try await call(WorkerRequest(operation:bt ? "bt-save" : "usb-save"))
        if let value=reply.snapshot{await cache.store(value);if bt{await BluetoothGate.shared.store(value)}}
    }
}
