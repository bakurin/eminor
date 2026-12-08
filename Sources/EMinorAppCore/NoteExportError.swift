#if os(macOS)
    import Foundation

    /// Why writing an export failed. The note itself is never touched by a failed export.
    public enum NoteExportError: Error, Equatable {
        /// The destination is inside the notes folder, where exports are never written.
        case insideNotesFolder
        /// The destination cannot be written because of its permissions or a read-only volume.
        case noPermission
        /// The volume of the destination is full.
        case noSpace
        /// Any other failure.
        case failed

        /// Maps a file system error to the case that tells the user what to do about it.
        init(_ error: any Error) {
            if let cocoaError = error as? CocoaError {
                switch cocoaError.code {
                case .fileWriteNoPermission, .fileWriteVolumeReadOnly:
                    self = .noPermission
                case .fileWriteOutOfSpace:
                    self = .noSpace
                default:
                    self = .failed
                }
                return
            }
            let nsError = error as NSError
            guard nsError.domain == NSPOSIXErrorDomain else {
                self = .failed
                return
            }
            switch POSIXErrorCode(rawValue: Int32(truncatingIfNeeded: nsError.code)) {
            case .EACCES, .EPERM, .EROFS:
                self = .noPermission
            case .ENOSPC, .EDQUOT:
                self = .noSpace
            default:
                self = .failed
            }
        }
    }
#endif
