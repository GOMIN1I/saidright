import CryptoKit
import Foundation
import Testing
@testable import SaidrightCore

/// Serves one file by ranges, and can stop working after a number of parts.
private final class RangeServer: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var allowed = Int.max
    nonisolated(unsafe) static var served: [Int] = []
    static let lock = NSLock()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let range = request.value(forHTTPHeaderField: "Range")!.dropFirst(6).split(separator: "-").map { Int($0)! }
        let ok = Self.lock.withLock { () -> Bool in
            guard Self.served.count < Self.allowed else { return false }
            Self.served.append(range[0])
            return true
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: ok ? 206 : 503, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        if ok { client?.urlProtocol(self, didLoad: Self.body[range[0]...range[1]]) }
        client?.urlProtocolDidFinishLoading(self)
    }

    static func reset(_ data: Data, allowed: Int = .max) { lock.withLock { body = data; self.allowed = allowed; served = [] } }
    static var session: URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RangeServer.self]
        return URLSession(configuration: configuration)
    }
}

@Suite(.serialized) struct ModelDownloadTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("download-" + UUID().uuidString)
    let data = Data((0..<(3 * Int(ModelDownload.pieceSize) + 12_345)).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) })
    var sha: String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    var target: URL { folder.appendingPathComponent("model.gguf") }

    private func fetch(sha256: String? = nil) async throws {
        try await ModelDownload.fetch(URL(string: "https://example.com/m")!, size: Int64(data.count), sha256: sha256 ?? sha, to: target, session: RangeServer.session, pause: .milliseconds(1), progress: { _ in }, verifying: {})
    }

    @Test func partsBecomeTheSameFile() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        RangeServer.reset(data)
        try await fetch()
        #expect(try Data(contentsOf: target) == data)
        #expect(RangeServer.served.count == 4)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["model.gguf"])
    }

    @Test func anInterruptedDownloadGoesOnWhereItStopped() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        RangeServer.reset(data, allowed: 2)
        await #expect(throws: ModelDownload.Failure.network) { try await fetch() }
        #expect(!FileManager.default.fileExists(atPath: target.path))
        RangeServer.reset(data)
        try await fetch()
        #expect(RangeServer.served.count == 2)
        #expect(try Data(contentsOf: target) == data)
    }

    @Test func aDamagedFileIsNeverInstalled() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        RangeServer.reset(data)
        await #expect(throws: ModelDownload.Failure.checksum) { try await fetch(sha256: String(repeating: "0", count: 64)) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}
