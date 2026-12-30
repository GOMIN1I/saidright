import Foundation

/// Reads a 16-bit mono WAV that another part of the app is still writing. Its header does not
/// have the final size yet, so everything after the start of the `data` chunk counts as audio.
public enum GrowingWAV {
    public static func samples(of url: URL) -> [Float] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return samples(in: data)
    }

    public static func samples(in data: Data) -> [Float] {
        guard data.count > 44, data.prefix(4) == Data("RIFF".utf8) else { return [] }
        let bytes = [UInt8](data)
        var offset = 12
        while offset + 8 <= bytes.count {
            let isAudio = bytes[offset ..< offset + 4].elementsEqual("data".utf8)
            if isAudio {
                let start = offset + 8, count = (bytes.count - start) / 2
                return (0 ..< count).map { i in
                    Float(Int16(bitPattern: UInt16(bytes[start + 2 * i]) | UInt16(bytes[start + 2 * i + 1]) << 8)) / 32_768
                }
            }
            let size = (0 ..< 4).reduce(0) { $0 | Int(bytes[offset + 4 + $1]) << (8 * $1) }
            offset += 8 + size + size % 2
        }
        return []
    }
}
