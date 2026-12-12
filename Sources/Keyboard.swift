import Foundation
import IOKit.hid

struct Lighting: Codable, Equatable, Sendable {
    var effect: Int = 1
    var brightness: Int = 180
    var speed: Int = 127
    var hue: Int = 18
    var saturation: Int = 220
    var valid: Bool { (0...22).contains(effect) && [brightness,speed,hue,saturation].allSatisfy { (0...255).contains($0) } }
}
struct Effect: Identifiable, Sendable {
    let id: Int
    let name: String
    static let all: [Effect] = ["Cor fixa", "Respiração", "Espiral luminosa", "Ciclo de cores", "Onda horizontal", "Onda vertical", "Chevron arco-íris", "Do centro para fora", "Ondas duplas", "Moinho de cores", "Espiral de cores", "Farol duplo", "Farol arco-íris", "Gotas coloridas", "Chuva de píxeis", "Mapa de calor", "Chuva digital", "Reação ao toque", "Reação ampla", "Reação em rede", "Splash", "Splash de cor"].enumerated().map { Effect(id: $0.offset + 1, name: $0.element) }
    static func name(_ id: Int) -> String { id == 0 ? "Iluminação desligada" : all.first { $0.id == id }?.name ?? "Efeito \(id)" }
    static func usesColor(_ id: Int) -> Bool { [1,2,3,18,19,20,22].contains(id) }
}
enum KeyboardError: LocalizedError {
    case disconnected, access(Int32), timeout, protocolMismatch, unsupported, invalid, bluetoothPermission, displayAsleep, workerFailure, workerTimeout, bluetoothActivationRequired
    var errorDescription: String? {
        switch self {
        case .disconnected: return "Liga o Q1 Pro por USB ou Bluetooth."
        case .access(let code): return "Não foi possível aceder ao teclado (\(code)). Fecha o VIA ou outra app de configuração e tenta novamente."
        case .timeout: return "O teclado não respondeu. Confirma a ligação e larga as teclas antes de tentar novamente."
        case .protocolMismatch: return "A resposta do teclado não é compatível com esta app."
        case .unsupported: return "O firmware não disponibiliza a seleção de sistema pela app."
        case .bluetoothPermission: return "Autoriza Q1 Keychron Controller em Monitorização de Entrada para comunicar por Bluetooth."
        case .displayAsleep: return "O ecrã está em repouso. A ligação será retomada quando o Mac acordar."
        case .workerTimeout: return "A comunicação demorou demasiado e foi interrompida. Usa Atualizar para tentar novamente."
        case .workerFailure: return "O processo de comunicação foi encerrado. A app continua disponível; usa Atualizar para tentar novamente."
        case .bluetoothActivationRequired: return "Liga por USB ou ativa Bluetooth no painel."
        case .invalid: return "Estas definições de iluminação não são válidas."
        }
    }
}

// Opens only the vendor-specific VIA interface, never the typing interface.
// Writes are restricted to RGB channel 3 and the validated Mac/Windows bridge.
final class ReportStorage {
    let bytes = UnsafeMutablePointer<UInt8>.allocate(capacity: 64)
    deinit { bytes.deallocate() }
}
final class HIDSession {
    let manager: IOHIDManager
    let device: IOHIDDevice
    private let reportStorage = ReportStorage()
    private var buffer: UnsafeMutablePointer<UInt8> { reportStorage.bytes }
    private var opened = false
    var received: [UInt8]?
    var expected: [UInt8] = []
    let runLoop: CFRunLoop
    init(matchVendor: Int = 0x3434, opener: (IOHIDDevice) -> IOReturn = { IOHIDDeviceOpen($0, IOOptionBits(kIOHIDOptionsTypeNone)) }) throws {
        manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let match: [String: Any] = [kIOHIDVendorIDKey: matchVendor, kIOHIDProductIDKey: 0x0611,
            kIOHIDPrimaryUsagePageKey: 0xff60, kIOHIDPrimaryUsageKey: 0x61, kIOHIDTransportKey: "USB"]
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>, let found = devices.first else {
            throw KeyboardError.disconnected
        }
        device = found
        runLoop = CFRunLoopGetCurrent()
        let result = opener(found)
        guard result == kIOReturnSuccess else { throw KeyboardError.access(result) }
        opened = true
        IOHIDDeviceRegisterInputReportCallback(found, buffer, 64, { context, result, _, _, _, report, length in
            guard let context, result == kIOReturnSuccess, length == 32 else { return }
            let session = Unmanaged<HIDSession>.fromOpaque(context).takeUnretainedValue()
            let bytes = Array(UnsafeBufferPointer(start: report, count: length))
            if bytes.starts(with: session.expected) || bytes[0] == 0xff { session.received = bytes }
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(found, runLoop, CFRunLoopMode.defaultMode.rawValue)
    }
    deinit {
        if opened {
            IOHIDDeviceUnscheduleFromRunLoop(device, runLoop, CFRunLoopMode.defaultMode.rawValue)
            IOHIDDeviceRegisterInputReportCallback(device, buffer, 64, nil, nil)
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        }
    }
    func request(_ command: [UInt8], prefix: [UInt8]? = nil) throws -> [UInt8] {
        guard !command.isEmpty, command.count <= 32,
              (command[0] == 0xad && command.count == 2 && command[1] == 0) || command[0] == 1 || (command[0] == 2 && command.count == 2 && command[1] == 4) ||
              ([7,8,9].contains(command[0]) && command.count >= 2 && command[1] == 3) ||
              (command[0] == 0xac && ((command.count == 2 && command[1] == 0) || (command.count == 3 && command[1] == 1 && [0,2].contains(command[2])))) else { throw KeyboardError.invalid }
        // Drain old reports before assigning the next expected response.
        while CFRunLoopRunInMode(.defaultMode, 0.001, true) == .handledSource {}
        expected = prefix ?? Array(command.prefix(command[0] == 9 ? 2 : command[0] == 1 ? 1 : 3))
        received = nil
        let packet = command + Array(repeating: UInt8(0), count: 32-command.count)
        let result = packet.withUnsafeBufferPointer { IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0, $0.baseAddress!, $0.count) }
        guard result == kIOReturnSuccess else { throw KeyboardError.access(result) }
        let deadline = Date().addingTimeInterval(0.65)
        while received == nil && Date() < deadline { CFRunLoopRunInMode(.defaultMode, 0.01, true) }
        guard let reply = received else { throw KeyboardError.timeout }
        if reply[0] == 0xff { throw KeyboardError.unsupported }
        return reply
    }
    func snapshot() throws -> DeviceSnapshot {
        let reply=try request([0xad,0],prefix:[0xad,0])
        guard reply[2]==2 else{throw KeyboardError.unsupported}
        return try GlassWire.snapshot(Array(reply[3..<18]),transport:"USB")
    }
    func readOS() throws -> Int {
        let reply = try request([0xac,0],prefix:[0xac,0])
        guard reply[2] == 1, [0,2].contains(reply[3]) else { throw KeyboardError.protocolMismatch }
        return Int(reply[3])
    }
    func setOS(_ mode:Int) throws -> Int {
        guard [0,2].contains(mode) else { throw KeyboardError.invalid }
        let reply = try request([0xac,1,UInt8(mode)],prefix:[0xac,1])
        guard reply[2] == 1, reply[3] == UInt8(mode) else { throw KeyboardError.protocolMismatch }
        return try readOS()
    }
    func checkProtocol() throws {
        let p = try request([1], prefix: [1]); guard p[1] == 0 && p[2] == 12 else { throw KeyboardError.protocolMismatch }
    }
    func read() throws -> Lighting {
        let b = try request([8,3,1])[3]
        let e = try request([8,3,2])[3]
        let s = try request([8,3,3])[3]
        let c = try request([8,3,4])
        let value = Lighting(effect: Int(e), brightness: Int(b), speed: Int(s), hue: Int(c[3]), saturation: Int(c[4]))
        guard value.valid else { throw KeyboardError.protocolMismatch }; return value
    }
    func apply(_ value: Lighting, persist: Bool = false) throws -> Lighting {
        guard value.valid else { throw KeyboardError.invalid }
        var current = try read()
        let parametersDiffer = current.brightness != value.brightness || current.hue != value.hue || current.saturation != value.saturation || current.speed != value.speed
        // The firmware ignores HSV while disabled and raises very low brightness
        // when enabled. Select/enable the effect first, then set its parameters.
        if value.effect > 0 && current.effect != value.effect {
            _ = try request([7,3,2,UInt8(value.effect)])
            current = try read()
        } else if value.effect == 0 && current.effect == 0 && parametersDiffer {
            _ = try request([7,3,2,1]); current = try read()
        }
        if current.brightness != value.brightness {
            // This firmware uses scale8(value,255), i.e. floor(value*255/256).
            // Invert that conversion and never rewrite an unchanged brightness.
            let encoded = min(255, value.brightness + 1)
            _ = try request([7,3,1,UInt8(encoded)])
        }
        if current.speed != value.speed { _ = try request([7,3,3,UInt8(value.speed)]) }
        if current.hue != value.hue || current.saturation != value.saturation {
            _ = try request([7,3,4,UInt8(value.hue),UInt8(value.saturation)])
        }
        if value.effect == 0 && current.effect != 0 { _ = try request([7,3,2,0]) }
        if persist { _ = try request([9,3]) }
        return try read()
    }
}
protocol LightingDevice: Sendable {
    func read() async throws -> Lighting
    func apply(_ value: Lighting, persist: Bool) async throws -> Lighting
    func save() async throws
    func readOS() async throws -> Int
    func setOS(_ mode: Int) async throws -> Int
    func snapshot(force: Bool) async throws -> DeviceSnapshot
}
extension LightingDevice {
    func snapshot(force: Bool) async throws -> DeviceSnapshot {
        let light=try await read();let mode=(try? await readOS()) ?? 0
        return DeviceSnapshot(lighting:light,mode:mode,battery:.unknown,transport:"USB")
    }
}
final class KeyboardUSB: LightingDevice, @unchecked Sendable {
    private let queue = DispatchQueue(label: "pt.bbacelar.q1glass.usb", qos: .userInitiated)
    func snapshot(force:Bool) async throws -> DeviceSnapshot {try await run {try $0.snapshot()}}
    func read() async throws -> Lighting { try await run { s in try s.checkProtocol(); return try s.read() } }
    func apply(_ value: Lighting, persist: Bool = false) async throws -> Lighting { try await run { s in try s.checkProtocol(); return try s.apply(value, persist: persist) } }
    func readOS() async throws -> Int { try await run { try $0.readOS() } }
    func setOS(_ mode:Int) async throws -> Int { try await run { try $0.setOS(mode) } }
    func save() async throws { let _: Bool = try await run { s in try s.checkProtocol(); _ = try s.request([9,3]); return true } }
    private func run<T: Sendable>(_ work: @escaping @Sendable (HIDSession) throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do { let session = try HIDSession(); let result = try work(session); continuation.resume(returning: result) }
                catch { continuation.resume(throwing: error) }
            }
        }
    }
}
