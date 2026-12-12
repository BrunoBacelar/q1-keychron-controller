import Foundation
import ServiceManagement

struct LoginStatus: Sendable { var enabled: Bool; var requiresApproval: Bool }
enum LoginService {
    // ServiceManagement talks to launchd. None of these synchronous XPC calls
    // may run on the AppKit event thread, including simple status queries.
    static func status() async -> LoginStatus {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                let state = SMAppService.mainApp.status
                continuation.resume(returning: LoginStatus(enabled: state == .enabled, requiresApproval: state == .requiresApproval))
            }
        }
    }
    static func setEnabled(_ enabled: Bool) async throws -> LoginStatus {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                do {
                    if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                    let state = SMAppService.mainApp.status
                    continuation.resume(returning: LoginStatus(enabled: state == .enabled, requiresApproval: state == .requiresApproval))
                } catch { continuation.resume(throwing: error) }
            }
        }
    }
}
