import Foundation

enum VaultError: LocalizedError {
    case storageUnavailable(String)
    case databaseUnavailable(String)
    case keystoreMissing
    case keystoreCorrupted
    case wrongPIN
    case vaultLocked
    case cryptoFailure(String)
    case fileCorrupted
    case unsupportedFormat
    case insufficientSpace(needed: Int64, available: Int64)

    var errorDescription: String? {
        switch self {
        case .storageUnavailable(let detail): return L10n.Errors.storage(detail)
        case .databaseUnavailable(let detail): return L10n.Errors.database(detail)
        case .keystoreMissing: return L10n.Errors.keystoreMissing
        case .keystoreCorrupted: return L10n.Errors.keystoreCorrupted
        case .wrongPIN: return L10n.Errors.wrongPIN
        case .vaultLocked: return L10n.Errors.vaultLocked
        case .cryptoFailure(let detail): return L10n.Errors.crypto(detail)
        case .fileCorrupted: return L10n.Errors.fileCorrupted
        case .unsupportedFormat: return L10n.Errors.unsupportedFormat
        case .insufficientSpace(let needed, let available):
            return L10n.Errors.insufficientSpace(DiskSpace.format(needed), DiskSpace.format(available))
        }
    }
}
