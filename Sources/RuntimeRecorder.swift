import Foundation

enum RuntimeRecorder {
    private static let queue = DispatchQueue(label: "pt.bbacelar.q1glass.runtime", qos: .utility)
    private static var previous: Data?
    static func store(_ status: [String: Any]) {
        queue.async {
            guard let data = try? JSONSerialization.data(withJSONObject: status, options: [.sortedKeys]), data != previous else { return }
            let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Q1 Keychron Controller", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                try data.write(to: directory.appendingPathComponent("runtime.json"), options: .atomic)
                previous = data
            } catch { }
        }
    }
}
