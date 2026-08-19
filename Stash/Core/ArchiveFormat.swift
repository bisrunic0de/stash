import Foundation

/// An output format the writer can produce.
///
/// libarchive can *read* far more formats than it can write — RAR in particular
/// is read-only for everyone, since the compression algorithm is proprietary and
/// RARLAB's unrar licence forbids deriving a compressor from it. This enum
/// therefore only lists what we can legitimately create.
enum ArchiveFormat: String, CaseIterable, Identifiable {
    case zip
    case sevenZip
    case tarGz
    case tarXz
    case tarZst

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .zip:      return "ZIP"
        case .sevenZip: return "7z"
        case .tarGz:    return "TAR.GZ"
        case .tarXz:    return "TAR.XZ"
        case .tarZst:   return "TAR.ZST"
        }
    }

    var fileExtension: String {
        switch self {
        case .zip:      return "zip"
        case .sevenZip: return "7z"
        case .tarGz:    return "tar.gz"
        case .tarXz:    return "tar.xz"
        case .tarZst:   return "tar.zst"
        }
    }

    /// Only ZIP supports encrypted *writing* through libarchive (WinZip AES-256).
    ///
    /// libarchive's 7-Zip writer has no encryption support, though its reader
    /// decrypts AES-256 fine. Producing encrypted `.7z` would mean bundling the
    /// 7-Zip binary, which we avoid to stay sandbox- and App Store-friendly.
    var supportsEncryption: Bool { self == .zip }

    var summary: String {
        switch self {
        case .zip:      return "Her yerde açılır. AES-256 şifreleme destekler."
        case .sevenZip: return "En iyi sıkıştırma oranı. Şifreleme yok."
        case .tarGz:    return "Unix standardı, hızlı."
        case .tarXz:    return "Unix standardı, küçük çıktı, yavaş."
        case .tarZst:   return "Modern, hem hızlı hem küçük."
        }
    }
}

/// How hard the compressor should work. Mapped per-format in `ArchiveWriter`.
enum CompressionLevel: Int, CaseIterable, Identifiable {
    case store = 0
    case fast = 1
    case normal = 6
    case maximum = 9

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .store:   return "Saklama (sıkıştırma yok)"
        case .fast:    return "Hızlı"
        case .normal:  return "Normal"
        case .maximum: return "En iyi"
        }
    }
}
