import Foundation

/// What can go wrong, in words for people. The words are in the app's own catalog (bundle: .main).
public enum GPTKError: LocalizedError, Equatable, Sendable {
    case crossOverMissing
    case crossOverRunning
    case crossOverStillRunning
    /// macOS (Privacy & Security > App Management) refused the change.
    case appManagementDenied
    case notWritable(String)
    /// Not a complete D3DMetal: a missing file, an interrupted copy.
    case incomplete(String)
    /// Changed, damaged, or not made by Apple.
    case notFromApple(String)
    case noGPTKInImage(String)
    case cannotOpenImage(String, String)
    case licenceNotAccepted
    case noOriginal
    case busy
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .crossOverMissing: String(localized: "CrossOver isn’t in the Applications folder.", bundle: .main)
        case .crossOverRunning: String(localized: "CrossOver or a game is open. Close it first.", bundle: .main)
        case .crossOverStillRunning: String(localized: "CrossOver or a game is still open. Close it, then try again.", bundle: .main)
        case .appManagementDenied: String(localized: "macOS didn’t allow a change to CrossOver. Turn this app on in Privacy & Security > App Management, then try again.", bundle: .main)
        case .notWritable(let path): String(localized: "You don’t have permission to change “\(path)”.", bundle: .main)
        case .incomplete(let name): String(localized: "“\(name)” isn’t a complete copy of D3DMetal.", bundle: .main)
        case .notFromApple(let name): String(localized: "“\(name)” is damaged or isn’t signed by Apple, so it wasn’t used.", bundle: .main)
        case .noGPTKInImage(let name): String(localized: "“\(name)” has no Game Porting Toolkit in it. Choose the “Evaluation environment for Windows games” disk image.", bundle: .main)
        case .cannotOpenImage(let name, let reason): String(localized: "“\(name)” couldn’t be opened. \(reason)", bundle: .main)
        case .licenceNotAccepted: String(localized: "Apple’s license for the Game Porting Toolkit hasn’t been accepted yet.", bundle: .main)
        case .noOriginal: String(localized: "There’s no copy of CrossOver’s own D3DMetal to restore. Reinstall CrossOver to get it back.", bundle: .main)
        case .busy: String(localized: "Another copy of this app is changing CrossOver. Try again in a moment.", bundle: .main)
        case .failed(let reason): reason
        }
    }

    /// Turns a file error inside CrossOver into the reason behind it. EPERM is macOS's App Management
    /// protection; EACCES is an ordinary permission.
    static func changing(_ url: URL, _ error: any Error) -> GPTKError {
        if let known = error as? GPTKError { return known }
        switch posixCode(error) {
        case EPERM: return .appManagementDenied
        case EACCES: return .notWritable(url.path)
        default: return .failed(error.localizedDescription)
        }
    }

    static func posixCode(_ error: any Error) -> Int32? {
        var current: NSError? = error as NSError
        while let next = current {
            if next.domain == NSPOSIXErrorDomain { return Int32(next.code) }
            current = next.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return nil
    }

    static func posix(_ code: Int32) -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
}
