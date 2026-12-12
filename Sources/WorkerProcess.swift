import Foundation
import Darwin

struct WorkerRequest: Codable, Sendable {
    var operation: String
    var lighting: Lighting?
    var mode: Int?
    var persist: Bool = false
}
struct WorkerReply: Codable, Sendable {
    var ok: Bool
    var snapshot: DeviceSnapshot?
    var permission: Bool?
    var error: String?
    var message: String?
}
private final class ProcessCompletion: @unchecked Sendable {
    private let lock=NSLock()
    private var completed=false
    private let continuation: CheckedContinuation<Data,Error>
    init(_ continuation:CheckedContinuation<Data,Error>){self.continuation=continuation}
    var pending:Bool {lock.lock();defer{lock.unlock()};return !completed}
    func finish(_ result:Result<Data,Error>){lock.lock();guard !completed else{lock.unlock();return};completed=true;lock.unlock();continuation.resume(with:result)}
}
enum WorkerProcess {
    static func execute(executable:URL,arguments:[String],input:Data?=nil,timeout:TimeInterval) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            let completion=ProcessCompletion(continuation)
            let process=Process(), output=Pipe(), errors=Pipe(), stdin=Pipe()
            process.executableURL=executable;process.arguments=arguments
            process.standardOutput=output;process.standardError=errors;process.standardInput=stdin
            _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            errors.fileHandleForReading.readabilityHandler = { handle in
                if handle.availableData.isEmpty { handle.readabilityHandler = nil }
            }
            process.terminationHandler={ p in
                DispatchQueue.global(qos:.userInitiated).async {
                    let data=output.fileHandleForReading.readDataToEndOfFile()
                    if p.terminationStatus==0 {completion.finish(.success(data))}
                    else{completion.finish(.failure(KeyboardError.workerFailure))}
                }
            }
            // Deadline covers launch, stdin and pipe collection, even if a child
            // has exited but an inherited pipe is still open elsewhere.
            DispatchQueue.global(qos:.userInitiated).asyncAfter(deadline:.now()+timeout) {
                guard completion.pending else { return }
                completion.finish(.failure(KeyboardError.workerTimeout))
                if process.isRunning { kill(process.processIdentifier,SIGKILL) }
            }
            DispatchQueue.global(qos:.userInitiated).async {
                guard completion.pending else { return }
                do {
                    try process.run()
                    guard completion.pending else { if process.isRunning {kill(process.processIdentifier,SIGKILL)};return }
                    if let input {try stdin.fileHandleForWriting.write(contentsOf:input)}
                    try? stdin.fileHandleForWriting.close()

                }catch{completion.finish(.failure(error))}
            }
        }
    }
    static func call(_ request:WorkerRequest,timeout:TimeInterval=7) async throws -> WorkerReply {
        guard let executable=Bundle.main.executableURL else{throw KeyboardError.workerFailure}
        let data=try JSONEncoder().encode(request)
        let start = ProcessInfo.processInfo.systemUptime
        let replyData: Data
        do {
            replyData=try await execute(executable:executable,arguments:["--hid-worker"],input:data,timeout:timeout)
        } catch {
            Diagnostics.record("worker.error", operation: request.operation, detail: "\(String(format: "%.2f", ProcessInfo.processInfo.systemUptime-start))s \(error.localizedDescription)")
            throw error
        }
        Diagnostics.record("worker.reply", operation: request.operation, detail: String(format: "%.2fs", ProcessInfo.processInfo.systemUptime-start))
        let reply=try JSONDecoder().decode(WorkerReply.self,from:replyData)
        guard reply.ok else {
            Diagnostics.record("device.error", operation: request.operation, detail: reply.error ?? "unknown")
            switch reply.error {
            case "permission":throw KeyboardError.bluetoothPermission
            case "disconnected":throw KeyboardError.disconnected
            case "unsupported":throw KeyboardError.unsupported
            case "timeout":throw KeyboardError.timeout
            case "access":throw KeyboardError.access(-1)
            default:throw KeyboardError.workerFailure
            }
        }
        return reply
    }
}
