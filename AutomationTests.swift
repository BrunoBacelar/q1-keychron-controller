import Foundation
import AppKit
import Combine

final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date
    init(_ date: Date) { self.date = date }
    func now() -> Date { lock.lock(); defer { lock.unlock() }; return date }
    func set(_ value: Date) { lock.lock(); date = value; lock.unlock() }
    func advance(_ seconds: TimeInterval) { set(now().addingTimeInterval(seconds)) }
}
actor AutomationDevice: LightingDevice {
    var value = Lighting(effect: 14, brightness: 253, speed: 127, hue: 0, saturation: 255)
    var mode = 0
    var percent = 60
    var external = false
    var transport = "Bluetooth"
    var failures: [KeyboardError] = []
    var snapshots = 0
    var snapshotDelayMs = 0
    var applied: [Lighting] = []
    var saves = 0
    var saveError: KeyboardError?
    let clock: TestClock
    init(_ clock: TestClock) { self.clock = clock }
    func snapshot(force: Bool) async throws -> DeviceSnapshot {
        snapshots += 1
        if snapshotDelayMs > 0 { try await Task.sleep(for: .milliseconds(snapshotDelayMs)) }
        if !failures.isEmpty { throw failures.removeFirst() }
        return DeviceSnapshot(lighting: value, mode: mode, battery: BatteryReading(percent: percent, millivolts: 3800, externalPower: external, measuredAt: clock.now()), transport: transport, bluetoothControlSupported: true)
    }
    func read() -> Lighting { value }
    func readOS() -> Int { mode }
    func apply(_ new: Lighting, persist: Bool) -> Lighting { value = new; applied.append(new); if persist { saves += 1 }; return new }
    func save() throws { if let saveError {throw saveError}; saves += 1 }
    func setOS(_ new: Int) -> Int { mode = new; return new }
    func fail(_ value: KeyboardError) { failures.append(value) }
    func delay(_ value: Int) { snapshotDelayMs = value }
    func failSave(_ error: KeyboardError?) { saveError = error }
    func setBattery(_ value: Int, externalPower: Bool = false) { percent = value; external = externalPower }
    func setTransport(_ value: String) { transport = value }
    func stats() -> (Int, Int, Int) { (snapshots, applied.count, saves) }
}
actor AutomationPermission {
    var allowed = true
    var failure: KeyboardError?
    var requests: [String] = []
    func call(_ request: WorkerRequest, _ timeout: TimeInterval) throws -> WorkerReply {
        requests.append(request.operation)
        if request.operation == "bt-probe", let failure { throw failure }
        return WorkerReply(ok: true, permission: allowed)
    }
    func deny() { allowed = false }
    func fail(_ value: KeyboardError?) { failure = value }
    func log() -> [String] { requests }
}
actor TestNotifications: BatteryNotifying {
    var thresholds: [Int] = []
    func authorize() -> Bool { true }
    func deliver(threshold: Int, percent: Int) { thresholds.append(threshold) }
    func test() -> Bool { true }
    func log() -> [Int] { thresholds }
}
@main struct AutomationTests {
    static let focus = Profile(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Foco", lighting: Lighting(effect: 1, brightness: 150, speed: 127, hue: 26, saturation: 80))
    static let night = Profile(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Noite", lighting: Lighting(effect: 1, brightness: 35, speed: 70, hue: 170, saturation: 160))
    static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Lisbon")!; return c }
    static func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }
    @MainActor static func defaults(_ choice: String = "bluetooth") throws -> UserDefaults {
        let d = UserDefaults(suiteName: "pt.bbacelar.q1glass.automation-test.\(UUID())")!
        d.set(try JSONEncoder().encode([focus, night]), forKey: LightingModel.profileKey)
        d.set(true, forKey: "bluetoothFirmwareReady")
        d.set(choice, forKey: "preferredConnection.v1")
        d.set(try JSONEncoder().encode(DailyProfileSchedule(enabled: false, dayProfileID: focus.id, nightProfileID: night.id)), forKey: "dailySchedule.v1")
        return d
    }
    @MainActor static func model(_ d: UserDefaults, _ device: AutomationDevice, _ p: AutomationPermission, _ notifications: TestNotifications, _ clock: TestClock) -> LightingModel {
        LightingModel(defaults: d, startPolling: false, device: device, notifier: notifications, clock: { clock.now() }, permissionWorker: { request, timeout in try await p.call(request, timeout) })
    }
    static func settle(_ ms: Int = 150) async throws { try await Task.sleep(for: .milliseconds(ms)) }
    @MainActor static func main() async throws {
        let noon = date("2026-11-11T12:00:00Z")
        var cycle = BatteryAlertCycle()
        func battery(_ percent: Int, _ power: Bool = false, age: TimeInterval = 0) -> BatteryReading { BatteryReading(percent: percent, millivolts: 3500, externalPower: power, measuredAt: noon.addingTimeInterval(-age)) }
        assert(cycle.pending(battery(21), now: noon) == nil)
        assert(cycle.pending(battery(20), now: noon) == 20); cycle.markSent(20)
        cycle.observe(battery(22), now: noon); assert(cycle.pending(battery(19), now: noon) == nil)
        cycle = try JSONDecoder().decode(BatteryAlertCycle.self, from: JSONEncoder().encode(cycle))
        assert(cycle.pending(battery(10), now: noon) == 10); cycle.markSent(10)
        assert(cycle.pending(battery(9), now: noon) == nil)
        assert(cycle.pending(battery(5, true), now: noon) == nil)
        cycle.observe(battery(40, true), now: noon); assert(cycle.pending(battery(20), now: noon) == 20)
        var direct = BatteryAlertCycle(); assert(direct.pending(battery(8), now: noon) == 10); direct.markSent(10)
        assert(direct.pending(battery(15), now: noon) == nil)
        assert(BatteryAlertCycle().pending(battery(5, age: 121), now: noon) == nil)
        var backoff = ReconnectionBackoff()
        for delay: TimeInterval in [5, 15, 30, 60, 60] { backoff.failed(at: noon); assert(backoff.nextAttempt == noon.addingTimeInterval(delay)) }
        backoff.reset(); assert(backoff.failures == 0)
        var schedule = DailyProfileSchedule(dayProfileID: focus.id, nightProfileID: night.id)
        for (time, id) in [("2026-11-11T08:59:00Z", night.id), ("2026-11-11T09:00:00Z", focus.id), ("2026-11-11T19:59:00Z", focus.id), ("2026-11-11T20:00:00Z", night.id)] {
            assert(schedule.occurrence(at: date(time), calendar: calendar)?.profileID == id)
        }
        let beforeMidnight = schedule.occurrence(at: date("2026-11-11T22:00:00Z"), calendar: calendar)!
        assert(schedule.occurrence(at: date("2026-11-12T08:00:00Z"), calendar: calendar) == beforeMidnight)
        assert(schedule.occurrence(at: date("2026-10-25T02:30:00Z"), calendar: calendar)!.key.contains("2026-10-24|1200"))
        schedule.dayMinute = 20 * 60; schedule.nightMinute = 6 * 60
        assert(schedule.occurrence(at: noon, calendar: calendar)?.profileID == night.id)
        assert(schedule.occurrence(at: date("2026-11-11T22:00:00Z"), calendar: calendar)?.profileID == focus.id)
        schedule.nightMinute = schedule.dayMinute; assert(schedule.occurrence(at: noon) == nil)
        print("PASS: persisted once-per-discharge alerts, critical threshold jumps, recharge hysteresis, stale/powered readings, backoff, local-time schedule boundaries, midnight and DST")

        let clock = TestClock(noon), d = try defaults(), device = AutomationDevice(clock), p = AutomationPermission(), notices = TestNotifications()
        let m = model(d, device, p, notices, clock); m.startAutomations(); try await settle()
        assert(m.connected && m.bluetoothActive && m.preferredConnection == .bluetooth)
        var log = await p.log(); assert(log == ["permission"])
        let center = NotificationCenter()
        let lifecycle = WorkspaceLifecycle(center: center, onSleep: { m.systemWillSleep() }, onWake: { m.systemDidWake() })
        center.post(name: NSWorkspace.willSleepNotification, object: nil); try await settle()
        var stats = await device.stats(); let initialReads = stats.0
        m.poll(now: clock.now(), displayAwake: true, keyboardIdle: true); try await settle()
        stats = await device.stats(); assert(stats.0 == initialReads)
        clock.advance(10)
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        center.post(name: NSWorkspace.screensDidWakeNotification, object: nil); try await settle()
        stats = await device.stats(); assert(m.connected && stats.0 == initialReads + 1 && m.lastWakeAt != nil)
        _ = lifecycle
        let reloaded = model(d, AutomationDevice(clock), AutomationPermission(), notices, clock)
        reloaded.startAutomations(); try await settle(); assert(reloaded.connected && reloaded.preferredConnection == .bluetooth)
        await device.setTransport("USB"); m.deactivateBluetooth(); try await settle()
        assert(m.connected && m.preferredConnection == .usb && d.string(forKey: "preferredConnection.v1") == "usb")
        let usbPermission = AutomationPermission(), usbDevice = AutomationDevice(clock); await usbDevice.setTransport("USB")
        let usbReload = model(d, usbDevice, usbPermission, notices, clock); usbReload.startAutomations(); try await settle()
        log = await usbPermission.log(); assert(usbReload.connected && log.isEmpty)
        let slowDevice = AutomationDevice(clock); await slowDevice.delay(200)
        let sleepingModel = model(try defaults(), slowDevice, AutomationPermission(), notices, clock)
        sleepingModel.refresh(force: true); try await settle(30); sleepingModel.systemWillSleep(); try await settle(250)
        assert(!sleepingModel.connected)
        print("PASS: stale in-flight reads cannot revive a sleeping connection")
        print("PASS: automatic BT launch/relaunch, actual workspace sleep/wake observer wiring, duplicate wake suppression, saved USB selection never opens Bluetooth")

        let retryD = try defaults(), retryDevice = AutomationDevice(clock), retryP = AutomationPermission()
        await retryDevice.fail(.disconnected)
        let retry = model(retryD, retryDevice, retryP, notices, clock); retry.startAutomations(); try await settle()
        assert(!retry.connected)
        clock.advance(4); retry.poll(now: clock.now(), displayAwake: true, keyboardIdle: true); try await settle()
        stats = await retryDevice.stats(); assert(stats.0 == 1)
        clock.advance(1); retry.poll(now: clock.now(), displayAwake: true, keyboardIdle: true); try await settle()
        assert(retry.connected)
        let fatalP = AutomationPermission(), fatalDevice = AutomationDevice(clock)
        await fatalDevice.fail(.workerTimeout); await fatalDevice.fail(.workerTimeout)
        let fatal = model(try defaults(), fatalDevice, fatalP, notices, clock); fatal.startAutomations(); try await settle()
        assert(fatal.automationSuspended && !fatal.connected)
        let count = await fatalP.log().count
        clock.advance(59); fatal.poll(now: clock.now(), displayAwake: true, keyboardIdle: true); try await settle()
        log = await fatalP.log(); assert(log.count == count)
        clock.advance(1); fatal.poll(now: clock.now(), displayAwake: true, keyboardIdle: true); try await settle()
        assert(fatal.automationSuspended && !fatal.connected)
        let secondCount = await fatalP.log().count
        clock.advance(119); fatal.poll(now: clock.now(), displayAwake: true, keyboardIdle: true); try await settle()
        log = await fatalP.log(); assert(log.count == secondCount)
        clock.advance(1); fatal.poll(now: clock.now(), displayAwake: true, keyboardIdle: true); try await settle()
        assert(fatal.connected && !fatal.automationSuspended)
        let deniedP = AutomationPermission(); await deniedP.deny()
        let denied = model(try defaults(), AutomationDevice(clock), deniedP, notices, clock); denied.startAutomations(); try await settle()
        log = await deniedP.log(); assert(denied.permissionRequired && log == ["permission"])
        print("PASS: unavailable BT retries only after backoff; native worker timeouts recover automatically after bounded60/120sec cooldowns; denied access never probes a device")

        let delayedD = try defaults(), delayedDevice = AutomationDevice(clock), delayedPermission = AutomationPermission()
        let delayed = model(delayedD, delayedDevice, delayedPermission, notices, clock); delayed.startAutomations(); try await settle()
        await delayedDevice.fail(.timeout); delayed.refresh(force: true); try await settle()
        assert(delayed.connected && delayed.bluetoothActive && delayed.telemetryDelayed && !delayed.connecting)
        let delayedReads = await delayedDevice.stats().0
        clock.advance(14); delayed.poll(now: clock.now(), displayAwake: true, keyboardIdle: true); try await settle()
        stats = await delayedDevice.stats(); assert(stats.0 == delayedReads)
        clock.advance(1); delayed.poll(now: clock.now(), displayAwake: true, keyboardIdle: true); try await settle()
        assert(delayed.connected && !delayed.telemetryDelayed)
        log = await delayedPermission.log(); assert(log == ["permission"])
        var publishedChanges = 0
        let subscription = delayed.objectWillChange.sink { publishedChanges += 1 }
        for _ in 0..<12 { delayed.refresh(); try await settle(10) }
        assert(publishedChanges == 0, "Cached state should not redraw the UI")
        _ = subscription
        await delayedDevice.failSave(.timeout)
        var edited = delayed.lighting; edited.brightness = 99; delayed.edit(edited); try await settle(1500)
        assert(delayed.connected && delayed.telemetryDelayed && !delayed.busy)
        delayed.refresh(); try await settle(); assert(delayed.telemetryDelayed && delayed.lighting.brightness == 99)
        await delayedDevice.failSave(nil); delayed.refresh(force: true); try await settle()
        assert(delayed.connected && !delayed.telemetryDelayed)
        await delayedDevice.fail(.disconnected); delayed.refresh(force: true); try await settle(); assert(!delayed.connected)
        clock.advance(5); delayed.poll(now: clock.now(), displayAwake: true, keyboardIdle: true); try await settle(); assert(delayed.connected)
        print("PASS: lost read/save replies never falsely disconnect or disable the app; retry after15sec; cached polls do not redraw UI; real removal reconnects")

        let alertsD = try defaults(), alertsDevice = AutomationDevice(clock), alertsSink = TestNotifications()
        await alertsDevice.setBattery(20)
        let alerts = model(alertsD, alertsDevice, AutomationPermission(), alertsSink, clock); alerts.startAutomations(); try await settle()
        for _ in 0..<3 { alerts.refresh(force: true); try await settle() }
        var sent = await alertsSink.log(); assert(sent == [20])
        await alertsDevice.setBattery(10); alerts.refresh(force: true); try await settle(); sent = await alertsSink.log(); assert(sent == [20, 10])
        let alertsReload = model(alertsD, alertsDevice, AutomationPermission(), alertsSink, clock); alertsReload.startAutomations(); try await settle()
        sent = await alertsSink.log(); assert(sent == [20, 10])
        await alertsDevice.setBattery(40, externalPower: true); alertsReload.refresh(force: true); try await settle()
        await alertsDevice.setBattery(20); alertsReload.refresh(force: true); try await settle(); sent = await alertsSink.log(); assert(sent == [20, 10, 20])
        print("PASS: real model notification path sends 20/10 once, survives relaunch and re-arms after recharge")

        clock.set(noon)
        let scheduleD = try defaults(), scheduledDevice = AutomationDevice(clock)
        let scheduled = model(scheduleD, scheduledDevice, AutomationPermission(), notices, clock); scheduled.startAutomations(); try await settle()
        let enabled = DailyProfileSchedule(dayProfileID: focus.id, nightProfileID: night.id)
        assert(scheduled.saveSchedule(enabled)); try await settle(1500)
        assert(scheduled.lighting == focus.lighting && scheduled.lastAutomaticProfile == "Foco")
        stats = await scheduledDevice.stats(); let applied = stats.1
        scheduled.evaluateSchedule(now: noon, calendar: calendar); try await settle(); stats = await scheduledDevice.stats(); assert(stats.1 == applied)
        var manual = focus.lighting; manual.brightness = 77; scheduled.edit(manual); try await settle(1500)
        scheduled.evaluateSchedule(now: noon, calendar: calendar); try await settle(); assert(scheduled.lighting.brightness == 77)
        let manualReload = model(scheduleD, scheduledDevice, AutomationPermission(), notices, clock)
        manualReload.startAutomations(); try await settle()
        assert(manualReload.lighting.brightness == 77)
        clock.set(date("2026-11-11T20:01:00Z")); scheduled.evaluateSchedule(now: clock.now(), calendar: calendar); try await settle(1500)
        assert(scheduled.lighting == night.lighting && scheduled.lastAutomaticProfile == "Noite")
        scheduled.systemWillSleep(); clock.set(date("2026-11-12T10:00:00Z")); scheduled.systemDidWake(); try await settle(1700)
        assert(scheduled.lighting == focus.lighting && scheduled.lastAutomaticProfile == "Foco")
        let loadedSchedule = model(scheduleD, AutomationDevice(clock), AutomationPermission(), notices, clock)
        assert(loadedSchedule.schedule == enabled)
        print("PASS: scheduled Foco/Noite actually applied and saved by the model, no repeated slot writes, manual override across relaunch, next boundary, wake catch-up and settings persistence")
        let freshDefaults = try defaults(); freshDefaults.removeObject(forKey: "dailySchedule.v1")
        let fresh = model(freshDefaults, AutomationDevice(clock), AutomationPermission(), notices, clock)
        assert(fresh.schedule.enabled && freshDefaults.data(forKey: "dailySchedule.v1") != nil)
        fresh.renameProfile(focus, name: "Estudo")
        let renamed = model(freshDefaults, AutomationDevice(clock), AutomationPermission(), notices, clock)
        assert(renamed.schedule.dayProfileID == focus.id && renamed.profiles.contains(where: { $0.name == "Estudo" }))
        print("PASS: initial schedule persists stable profile IDs through profile renames and app relaunch")
        print("ALL AUTOMATION TESTS PASSED")
    }
}
