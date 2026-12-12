import Foundation
import UserNotifications

protocol BatteryNotifying: Sendable {
    func authorize() async -> Bool
    func deliver(threshold: Int, percent: Int) async throws
    func test() async throws -> Bool
}
struct SystemBatteryNotifications: BatteryNotifying {
    // Kept lazy: command-line HID workers never initialize a notification center.
    private var center: UNUserNotificationCenter { .current() }
    func authorize() async -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional: return true
        case .notDetermined: return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        default: return false
        }
    }
    func deliver(threshold: Int, percent: Int) async throws {
        let content = UNMutableNotificationContent()
        content.title = tr(threshold == 10 ? "Q1 Pro: bateria muito baixa" : "Q1 Pro: bateria baixa")
        content.body = tr("O teclado está com \(percent)% de bateria. Liga-o por cabo para carregar.")
        content.sound = .default
        try await center.add(UNNotificationRequest(identifier: "q1glass.battery.\(threshold).\(UUID().uuidString)", content: content, trigger: nil))
    }
    func test() async throws -> Bool {
        let id = "q1glass.test.\(UUID().uuidString)"
        let content = UNMutableNotificationContent()
        content.title = tr("Q1 Keychron Controller — aviso de teste")
        content.body = tr("Os avisos de bateria estão prontos. Receberás um aviso aos 20% e outro aos 10%.")
        content.sound = .default
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        for _ in 0..<10 {
            if await center.deliveredNotifications().contains(where: { $0.request.identifier == id }) { return true }
            try await Task.sleep(for: .milliseconds(200))
        }
        return false
    }
}
