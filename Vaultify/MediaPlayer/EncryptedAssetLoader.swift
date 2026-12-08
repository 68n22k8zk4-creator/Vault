import AVFoundation
import CryptoKit
import UniformTypeIdentifiers

/// Streams a `.vef` video to AVPlayer, decrypting only the requested byte ranges — the plaintext never
/// touches the disk. Keep the loader alive as long as the asset is used.
final class EncryptedAssetLoader: NSObject, AVAssetResourceLoaderDelegate {
    static let scheme = "vaultify-enc"

    let asset: AVURLAsset
    private let reader: EncryptedFileReader
    private let contentType: String
    private let queue = DispatchQueue(label: "vaultify.asset-loader")
    private static let pieceSize = 512 * 1024

    init(fileURL: URL, uti: String, masterKey: SymmetricKey) throws {
        reader = try EncryptedFileReader(url: fileURL, masterKey: masterKey)
        contentType = uti.isEmpty ? UTType.mpeg4Movie.identifier : uti
        let ext = UTType(uti)?.preferredFilenameExtension ?? "mp4"
        let url = URL(string: "\(Self.scheme)://media/\(UUID().uuidString).\(ext)")!
        asset = AVURLAsset(url: url)
        super.init()
        asset.resourceLoader.setDelegate(self, queue: queue)
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader,
                        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest) -> Bool {
        let total = Int64(reader.plaintextLength)

        if let info = loadingRequest.contentInformationRequest {
            info.contentType = contentType
            info.contentLength = total
            info.isByteRangeAccessSupported = true
        }

        guard let dataRequest = loadingRequest.dataRequest else {
            loadingRequest.finishLoading()
            return true
        }

        let start = dataRequest.currentOffset != 0 ? dataRequest.currentOffset : dataRequest.requestedOffset
        let end: Int64 = dataRequest.requestsAllDataToEndOfResource
            ? total
            : min(total, dataRequest.requestedOffset + Int64(dataRequest.requestedLength))

        var position = start
        do {
            while position < end {
                if loadingRequest.isCancelled { return true }
                let length = Int(min(Int64(Self.pieceSize), end - position))
                let data = try reader.read(offset: UInt64(position), length: length)
                guard !data.isEmpty else { break }
                dataRequest.respond(with: data)
                position += Int64(data.count)
            }
            loadingRequest.finishLoading()
        } catch {
            loadingRequest.finishLoading(with: error)
        }
        return true
    }
}
