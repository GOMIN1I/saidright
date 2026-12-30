import Foundation
import SaidrightCore

/// Runs one language model in the helper program from the app bundle. It listens on this Mac
/// only, answers nobody without a key made for this run, and is gone after a few idle minutes,
/// so its memory is only used while it is needed.
actor LocalModelServer {
    enum Failure: Error { case helperMissing, modelMissing, notStarting, badAnswer(Int) }

    private struct Running {
        let process: Process
        /// The helper ends when this pipe closes, which also happens if Saidright quits or crashes.
        let lifeline: Pipe
        let model: LocalModel
        let port: Int
        let key: String
    }

    private var running: Running?
    private var starting: (model: LocalModel, task: Task<Running, Error>)?
    private var idle: Task<Void, Never>?
    private var active = 0
    private let idleSeconds: Double

    init(idleSeconds: Double = ProcessInfo.processInfo.physicalMemory > 12_000_000_000 ? 300 : 60) { self.idleSeconds = idleSeconds }

    nonisolated static var helper: URL? {
        let url = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/saidright-text")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    nonisolated static func file(_ model: LocalModel) -> URL { Paths.models.appendingPathComponent(model.id).appendingPathComponent(model.file) }
    /// The file only gets its final name after its checksum was right.
    nonisolated static func installed(_ model: LocalModel) -> URL? {
        let url = file(model)
        return helper != nil && FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Loads the model while the person still speaks.
    /// `prompt` is a request whose beginning the next real one shares, so it is already read.
    func prepare(_ model: LocalModel, prompt: Data? = nil) async {
        if let prompt { _ = try? await complete(prompt, model: model) } else { _ = try? await ready(model); scheduleStop() }
    }

    func complete(_ body: Data, model: LocalModel, timeout: TimeInterval = 60) async throws -> Data {
        active += 1
        defer { active -= 1; scheduleStop() }
        let server = try await ready(model)
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(server.port)/v1/chat/completions")!, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(server.key)", forHTTPHeaderField: "Authorization")
        request.httpBody = body
        let (data, response) = try await Self.session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure.badAnswer(status) }
        return data
    }

    func stop() {
        idle?.cancel()
        guard let server = running else { return }
        running = nil
        Self.end(server)
    }

    // MARK: Process

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:] // never through a proxy
        return URLSession(configuration: configuration)
    }()

    private func ready(_ model: LocalModel) async throws -> Running {
        idle?.cancel()
        if let server = running, server.model == model, server.process.isRunning { return server }
        if let starting, starting.model == model { return try await starting.task.value }
        stop()
        let task = Task { try await Self.launch(model) }
        starting = (model, task)
        defer { starting = nil }
        let server = try await task.value
        running = server
        return server
    }

    private func scheduleStop() {
        guard active == 0 else { return }
        idle?.cancel()
        idle = Task { [idleSeconds] in
            try? await Task.sleep(for: .seconds(idleSeconds))
            guard !Task.isCancelled else { return }
            self.stopIfIdle()
        }
    }

    private func stopIfIdle() { if active == 0 { stop() } }

    private static func end(_ server: Running) {
        try? server.lifeline.fileHandleForWriting.close()
    }

    private static func launch(_ model: LocalModel) async throws -> Running {
        guard let helper else { throw Failure.helperMissing }
        guard let file = installed(model) else { throw Failure.modelMissing }
        guard let port = freePort() else { throw Failure.notStarting }
        let key = UUID().uuidString + UUID().uuidString
        let process = Process(), lifeline = Pipe()
        // The shell ends together with the helper, and ends the helper when the pipe closes.
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", #"exec 3<&0; "$@" </dev/null 3<&- & h=$!; (cat <&3 >/dev/null; kill $h) 2>/dev/null & wait $h"#, "saidright-text", helper.path,
                             "--model", file.path, "--host", "127.0.0.1", "--port", String(port), "--ctx-size", String(model.contextSize), "--parallel", "1",
                             "--gpu-layers", "99", "--ubatch-size", "256", "--cache-ram", "0", "--no-slots", "--no-ui", "--offline", "--log-disable"]
        // The key goes through the environment, so it does not show in the list of processes.
        process.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory(), "TMPDIR": NSTemporaryDirectory(), "LLAMA_API_KEY": key]
        process.standardInput = lifeline
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let started = Date()
        try process.run()
        let server = Running(process: process, lifeline: lifeline, model: model, port: port, key: key)
        var health = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/health")!, timeoutInterval: 1)
        health.cachePolicy = .reloadIgnoringLocalCacheData
        while Date().timeIntervalSince(started) < 60, process.isRunning, !Task.isCancelled {
            if let (_, response) = try? await session.data(for: health), (response as? HTTPURLResponse)?.statusCode == 200 {
                Log.info("local model ready in \(String(format: "%.2f", Date().timeIntervalSince(started)))s")
                return server
            }
            try? await Task.sleep(for: .milliseconds(40))
        }
        end(server)
        Log.error("local model did not start")
        throw Failure.notStarting
    }

    /// A port nobody uses right now, chosen by the system.
    private static func freePort() -> Int? {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ok = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) == 0 && getsockname(fd, $0, &size) == 0 }
        }
        return ok ? Int(UInt16(bigEndian: address.sin_port)) : nil
    }
}

/// Lets the editor and the language tips use the model in the app like any other text service.
struct LocalModelTransport: HTTPTransport {
    let server: LocalModelServer
    let model: LocalModel

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let data = try await server.complete(request.httpBody ?? Data(), model: model, timeout: request.timeoutInterval)
            return (data, HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        } catch LocalModelServer.Failure.modelMissing, LocalModelServer.Failure.helperMissing {
            throw ProviderError.modelUnavailable(model.name)
        } catch LocalModelServer.Failure.badAnswer(let status) {
            throw ProviderError.server(status)
        } catch LocalModelServer.Failure.notStarting {
            throw ProviderError.server(503)
        }
    }
}
