import CryptoKit
import Foundation

/// Downloads one model file in several parts at once, continues where an interrupted download
/// stopped, checks the SHA-256 and only then gives the file its final name.
public enum ModelDownload {
    public enum Failure: Error, Equatable { case network, checksum, disk }

    /// Small enough that a slow line shows progress soon and an interruption loses little.
    static let pieceSize: Int64 = 2 << 20
    static let connections = 8

    public static func fetch(_ url: URL, size: Int64, sha256: String, to destination: URL, session: URLSession = .init(configuration: .ephemeral), pause: Duration = .milliseconds(300), progress: @escaping @Sendable (Double) -> Void, verifying: @escaping @Sendable () -> Void) async throws {
        let fm = FileManager.default
        try? fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let partial = Partial(file: destination.appendingPathExtension("partial"), sha256: sha256, size: size)
        try await partial.open()
        let missing = await partial.missing
        progress(await partial.fraction)
        do {
            try await withThrowingTaskGroup(of: Void.self) { group in
                var queue = missing.makeIterator()
                func next() -> Bool {
                    guard let index = queue.next() else { return false }
                    group.addTask {
                        let start = Int64(index) * pieceSize, end = min(size, start + pieceSize)
                        let data = try await piece(url, start: start, end: end, session: session, pause: pause)
                        progress(try await partial.write(data, index: index))
                    }
                    return true
                }
                for _ in 0..<connections { if !next() { break } }
                while try await group.next() != nil { _ = next() }
            }
        } catch {
            await partial.close()
            throw Task.isCancelled || error is CancellationError ? CancellationError() : error
        }
        await partial.close()
        verifying()
        guard try digest(of: partial.file) == sha256 else {
            await partial.discard()
            throw Failure.checksum
        }
        try Task.checkCancellation()
        try? fm.removeItem(at: destination)
        do { try fm.moveItem(at: partial.file, to: destination) } catch { throw Failure.disk }
        await partial.discard()
    }

    private static func piece(_ url: URL, start: Int64, end: Int64, session: URLSession, pause: Duration) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.setValue("bytes=\(start)-\(end - 1)", forHTTPHeaderField: "Range")
        for attempt in 0..<6 {
            try Task.checkCancellation()
            if let (data, response) = try? await session.data(for: request), (response as? HTTPURLResponse)?.statusCode == 206, Int64(data.count) == end - start { return data }
            try await Task.sleep(for: pause * (1 << attempt))
        }
        throw Failure.network
    }

    /// Reads in parts: a model is larger than what should be in memory at once.
    static func digest(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = SHA256()
        while let part = try autoreleasepool(invoking: { try handle.read(upToCount: 8 << 20) }), !part.isEmpty { hash.update(data: part) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The unfinished file and, next to it, the list of parts it already has.
    private actor Partial {
        nonisolated let file: URL
        private let list: URL
        private let sha256: String
        private let size: Int64
        private var done: Set<Int> = []
        private var handle: FileHandle?

        init(file: URL, sha256: String, size: Int64) {
            self.file = file
            list = file.appendingPathExtension("json")
            self.sha256 = sha256
            self.size = size
        }

        private struct State: Codable { var sha256: String; var done: [Int] }
        private var count: Int { Int((size + pieceSize - 1) / pieceSize) }
        var missing: [Int] { (0..<count).filter { !done.contains($0) } }
        var fraction: Double { count == 0 ? 1 : Double(done.count) / Double(count) }

        func open() throws {
            // Parts of another version of the model are worth nothing.
            if let data = try? Data(contentsOf: list), let state = try? JSONDecoder().decode(State.self, from: data), state.sha256 == sha256, FileManager.default.fileExists(atPath: file.path) {
                done = Set(state.done)
            } else {
                discard()
                guard FileManager.default.createFile(atPath: file.path, contents: nil) else { throw Failure.disk }
            }
            handle = try? FileHandle(forWritingTo: file)
            if handle == nil { throw Failure.disk }
        }

        func write(_ data: Data, index: Int) throws -> Double {
            do {
                try handle?.seek(toOffset: UInt64(index) * UInt64(pieceSize))
                try handle?.write(contentsOf: data)
                done.insert(index)
                try JSONEncoder().encode(State(sha256: sha256, done: done.sorted())).write(to: list, options: .atomic)
            } catch { throw Failure.disk }
            return fraction
        }

        func close() { try? handle?.synchronize(); try? handle?.close(); handle = nil }
        func discard() { for url in [file, list] { try? FileManager.default.removeItem(at: url) } }
    }
}
