import Foundation

enum ConnectionChoice: String, Codable, CaseIterable, Sendable {
    case usb, bluetooth
}

struct ReconnectionBackoff: Sendable {
    private(set) var failures = 0
    private(set) var nextAttempt = Date.distantPast
    mutating func reset() { failures = 0; nextAttempt = .distantPast }
    mutating func failed(at now: Date) {
        let delays: [TimeInterval] = [5, 15, 30, 60]
        nextAttempt = now.addingTimeInterval(delays[min(failures, delays.count - 1)])
        failures += 1
    }
}

// Persisted across launches. Small voltage fluctuations never re-arm an alert.
// A reading above 30% establishes a new discharge cycle, including a recharge
// that happened while the app was closed. At <=10%, send only the critical alert.
struct BatteryAlertCycle: Codable, Equatable, Sendable {
    var sent20 = false
    var sent10 = false
    mutating func observe(_ reading: BatteryReading, now: Date) {
        guard let percent = reading.percent,
              now.timeIntervalSince(reading.measuredAt) <= 120 else { return }
        if percent >= 30 { sent20 = false; sent10 = false }
    }
    func pending(_ reading: BatteryReading, now: Date) -> Int? {
        guard let percent = reading.percent, !reading.externalPower,
              now.timeIntervalSince(reading.measuredAt) <= 120 else { return nil }
        if percent <= 10 && !sent10 { return 10 }
        if percent <= 20 && !sent20 { return 20 }
        return nil
    }
    mutating func markSent(_ threshold: Int) {
        sent20 = true
        if threshold == 10 { sent10 = true }
    }
}

struct DailyProfileSchedule: Codable, Equatable, Sendable {
    var enabled = true
    var dayMinute = 9 * 60
    var nightMinute = 20 * 60
    var dayProfileID: UUID?
    var nightProfileID: UUID?
    var valid: Bool {
        (0..<1440).contains(dayMinute) && (0..<1440).contains(nightMinute)
            && dayMinute != nightMinute && dayProfileID != nil && nightProfileID != nil
    }
    struct Occurrence: Equatable, Sendable {
        var key: String
        var profileID: UUID
    }
    func occurrence(at now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard enabled, valid else { return nil }
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let daytime = dayMinute < nightMinute
            ? (minute >= dayMinute && minute < nightMinute)
            : (minute >= dayMinute || minute < nightMinute)
        let boundary = daytime ? dayMinute : nightMinute
        let id = daytime ? dayProfileID! : nightProfileID!
        // Calendar date arithmetic preserves local civil days through DST.
        let today = calendar.startOfDay(for: now)
        let startDay = minute >= boundary ? today : calendar.date(byAdding: .day, value: -1, to: today)!
        let c = calendar.dateComponents([.year, .month, .day], from: startDay)
        let key = "\(calendar.timeZone.identifier)|\(c.year!)-\(c.month!)-\(c.day!)|\(boundary)|\(id.uuidString)"
        return Occurrence(key: key, profileID: id)
    }
}

// A stalled isolated worker is not a permanent disconnection. Recovery is
// bounded and slow: never spin up native HID workers on every timer tick.
struct NativeRecoveryBackoff: Sendable {
    private(set) var failures = 0
    private(set) var nextAttempt = Date.distantPast
    mutating func failed(at now: Date) {
        let delays: [TimeInterval] = [60, 120, 300]
        nextAttempt = now.addingTimeInterval(delays[min(failures, delays.count-1)])
        failures += 1
    }
    mutating func reset() {failures=0;nextAttempt = .distantPast}
}
