import Foundation

/// Errors surfaced by the libarchive wrapper.
///
/// `libarchive` reports failures through an integer status plus a message on the
/// handle; `ArchiveError.from(_:handle:)` turns that pair into something the UI
/// can present, and separates the two cases that need distinct handling in the
/// interface: a missing password and a wrong one.
enum ArchiveError: LocalizedError, Equatable {
    /// The archive could not be opened at all (missing file, unknown format).
    case openFailed(String)
    /// A read failed part-way through.
    case readFailed(String)
    /// A write failed part-way through.
    case writeFailed(String)
    /// The archive is encrypted and no password was supplied.
    case passwordRequired
    /// A password was supplied but did not decrypt the archive.
    case wrongPassword
    /// A password was supplied and the read failed, but the format gave no reason.
    ///
    /// 7-Zip answers a bad passphrase with "Damaged 7-Zip archive", which is the
    /// same thing it says about a genuinely corrupt file. Claiming either one is
    /// a guess, so the message says both and lets the user decide which to try.
    case wrongPasswordOrDamaged
    /// The requested output format is not supported for writing.
    case unsupportedFormat(String)
    /// A password was supplied for a format libarchive cannot encrypt.
    ///
    /// Distinct from `unsupportedFormat` because the archive itself is writable —
    /// it is only the encryption that cannot be honoured, and silently dropping it
    /// would hand the user a plaintext archive they believe is protected.
    case encryptionUnsupported(String)
    /// An entry path would escape the destination directory (zip-slip).
    case unsafeEntryPath(String)
    /// An operation was asked to work on a selection that resolved to nothing.
    case emptySelection
    /// The archive can be read but not written — a wrapper archive's contents.
    case readOnlyArchive
    /// The user cancelled a long-running operation.
    case cancelled

    var errorDescription: String? {
        switch self {
        case .openFailed(let m):       return String(localized: "Arşiv açılamadı: \(m)")
        case .readFailed(let m):       return String(localized: "Okuma hatası: \(m)")
        case .writeFailed(let m):      return String(localized: "Yazma hatası: \(m)")
        case .passwordRequired:        return String(localized: "Bu arşiv şifreli. Parola gerekiyor.")
        case .wrongPassword:           return String(localized: "Parola yanlış.")
        case .wrongPasswordOrDamaged:
            return String(localized: "Arşiv okunamadı: parola yanlış olabilir, ya da dosya bozuk.")
        case .unsupportedFormat(let f): return String(localized: "\(f) biçimi yazma için desteklenmiyor.")
        case .encryptionUnsupported(let f):
            return String(localized: "\(f) biçimi şifreli yazmayı desteklemiyor. Şifreli arşiv için ZIP (AES-256) kullanın.")
        case .unsafeEntryPath(let p):  return String(localized: "Güvensiz dosya yolu engellendi: \(p)")
        case .emptySelection:          return String(localized: "Seçili öğe bulunamadı, işlem yapılmadı.")
        case .readOnlyArchive:
            return String(localized: "Adları gizlenmiş arşivler düzenlenemiyor. Yeni bir arşiv oluşturun.")
        case .cancelled:               return String(localized: "İşlem iptal edildi.")
        }
    }

    /// Reads the human-readable message libarchive left on `handle`.
    static func message(_ handle: OpaquePointer?) -> String {
        guard let handle, let cString = archive_error_string(handle) else {
            return String(localized: "bilinmeyen hata")
        }
        return String(cString: cString)
    }
}
