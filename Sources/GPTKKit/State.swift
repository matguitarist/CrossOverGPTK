import Foundation

/// What auto-update keeps in CrossOver.
public enum GPTKTarget: Codable, Equatable, Sendable {
    case newest
    /// CrossOver's own: the person restored it, so auto-update leaves it alone.
    case original
    /// An older version the person chose, put back after a CrossOver update.
    case version(GPTKVersion)

    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        self = switch text {
        case "original": .original
        default: GPTKVersion(text).map { .version($0) } ?? .newest
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .newest: try container.encode("newest")
        case .original: try container.encode("original")
        case .version(let version): try container.encode(version.text)
        }
    }
}

/// What must be remembered between launches: state.json in the library folder.
struct GPTKState: Codable, Equatable {
    struct Original: Codable, Equatable {
        var version: GPTKVersion
        /// The folder of the copy, inside the library.
        var folder: String
        /// The CrossOver it came with ("26.3"), when known.
        var crossOver: String?
    }

    struct Image: Codable, Equatable {
        /// Size and date: a file downloaded again is looked at again.
        var stamp: String
        var failures = 0
        var done = false
    }

    var target = GPTKTarget.newest
    var original: Original?
    /// The version last seen in CrossOver, and CrossOver's build then. A difference means CrossOver replaced it.
    var installed: GPTKVersion?
    var crossOverBuild: String?
    /// The one in CrossOver is its own, not one put there by this app: versions alone can be the same.
    var usesOriginal = false
    /// Set just before a swap, so a crash right after isn't taken for a CrossOver update.
    var pending: GPTKVersion?
    var images: [String: Image] = [:]
    var licenceAccepted = false
    /// Raised when importing learns to copy more: the images are looked at again, to complete older copies.
    var importer = GPTKState.currentImporter
    static let currentImporter = 2
    /// The newest version the site told about, and when to ask again.
    var announced: GPTKVersion?
    var askAgain: Date?
    var asksForReleases = true

    init() {}

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        target = try c.decodeIfPresent(GPTKTarget.self, forKey: .target) ?? .newest
        original = try c.decodeIfPresent(Original.self, forKey: .original)
        installed = try c.decodeIfPresent(GPTKVersion.self, forKey: .installed)
        crossOverBuild = try c.decodeIfPresent(String.self, forKey: .crossOverBuild)
        usesOriginal = try c.decodeIfPresent(Bool.self, forKey: .usesOriginal) ?? false
        pending = try c.decodeIfPresent(GPTKVersion.self, forKey: .pending)
        images = try c.decodeIfPresent([String: Image].self, forKey: .images) ?? [:]
        licenceAccepted = try c.decodeIfPresent(Bool.self, forKey: .licenceAccepted) ?? false
        importer = try c.decodeIfPresent(Int.self, forKey: .importer) ?? 1
        announced = try c.decodeIfPresent(GPTKVersion.self, forKey: .announced)
        askAgain = try c.decodeIfPresent(Date.self, forKey: .askAgain)
        asksForReleases = try c.decodeIfPresent(Bool.self, forKey: .asksForReleases) ?? true
    }

    static func load(from library: URL) -> GPTKState {
        let file = library.appending(path: "state.json")
        if let data = try? Data(contentsOf: file) {
            if let state = try? JSONDecoder().decode(GPTKState.self, from: data) { return state }
            // Unreadable: kept beside the new one rather than lost.
            let aside = library.appending(path: "state.unreadable.json")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: file, to: aside)
        }
        return fromScript(in: library)
    }

    func save(to library: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: library.appending(path: "state.json"), options: .atomic)
    }

    /// The first version of this app was a zsh script that kept .original, .seen and .mode in the same folder.
    /// They are only read.
    private static func fromScript(in library: URL) -> GPTKState {
        func read(_ name: String) -> String? {
            (try? String(contentsOf: library.appending(path: name), encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var state = GPTKState()
        if let original = read(".original").flatMap({ GPTKVersion($0) }),
           Payload.quickCheck(library.appending(path: original.text)) != nil {
            state.original = Original(version: original, folder: original.text)
        }
        // Without the original, what the script last saw says nothing: start from what CrossOver has now.
        if state.original != nil { state.installed = read(".seen").flatMap { GPTKVersion($0) } }
        state.usesOriginal = state.original != nil && state.original?.version == state.installed
        if read(".mode") == "original" { state.target = .original }
        return state
    }
}

/// Keeps the app and its background agent from changing CrossOver at the same time.
final class FileLock {
    private let descriptor: Int32

    init?(_ url: URL) {
        let opened = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o644)
        guard opened >= 0 else { return nil }
        guard flock(opened, LOCK_EX | LOCK_NB) == 0 else {
            close(opened)
            return nil
        }
        descriptor = opened
    }

    private var isHeld = true

    func release() {
        guard isHeld else { return }
        isHeld = false
        close(descriptor)
    }

    deinit { release() }
}
