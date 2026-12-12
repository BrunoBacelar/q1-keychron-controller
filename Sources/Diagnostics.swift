import Foundation

// Operational metadata only. Never receives or records keyboard input.
enum Diagnostics {
    private static let queue = DispatchQueue(label: "pt.bbacelar.q1glass.diagnostics", qos: .utility)
    static func record(_ event: String, operation: String = "", detail: String = "") {
        let at = Date().timeIntervalSince1970
        queue.async {
            let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Q1 Keychron Controller", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let url = directory.appendingPathComponent("events.jsonl")
                let object: [String: Any] = ["at": at, "event": event, "operation": operation, "detail": detail]
                var line = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]); line.append(10)
                var old = (try? Data(contentsOf: url)) ?? Data()
                if old.count > 128 * 1024 { old = Data(old.suffix(64 * 1024)); if let newline = old.firstIndex(of: 10) { old = Data(old.suffix(from: old.index(after: newline))) } }
                old.append(line); try old.write(to: url, options: .atomic)
            } catch { }
        }
    }
}
