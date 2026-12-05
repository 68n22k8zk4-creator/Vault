import Foundation
import CryptoKit
import Security

/// A fresh temporary folder per test, removed afterwards.
final class TempFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("VaultifyTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func file(_ name: String) -> URL { url.appendingPathComponent(name) }

    deinit { try? FileManager.default.removeItem(at: url) }
}

func randomData(_ count: Int) -> Data {
    var data = Data(count: count)
    guard count > 0 else { return data }
    data.withUnsafeMutableBytes { buffer in
        _ = SecRandomCopyBytes(kSecRandomDefault, count, buffer.baseAddress!)
    }
    return data
}

func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }

/// Flips one bit of a file at `offset`.
func flipBit(in url: URL, at offset: UInt64) throws {
    let handle = try FileHandle(forUpdating: url)
    defer { try? handle.close() }
    try handle.seek(toOffset: offset)
    guard let byte = try handle.read(upToCount: 1)?.first else { return }
    try handle.seek(toOffset: offset)
    try handle.write(contentsOf: Data([byte ^ 0x01]))
}
