import Foundation

/// Everything the engine touches, so tests (and another app) can give their own.
public struct GPTKConfiguration: Sendable {
    public enum LogLevel: Sendable { case info, warning, error }

    public var crossOver: CrossOver
    /// Where the versions are kept: one folder each, named "4.0b3".
    public var library: URL
    /// Searched for Apple's disk images.
    public var downloads: URL
    /// Mounted disks: a toolkit image opened in the Finder is found there.
    public var volumes: URL
    public var images: any DiskImageOpening
    public var signature: SignatureCheck
    /// Asked once a day for the newest version's number.
    public var releases: GPTKReleases
    public var isCrossOverRunning: @Sendable () async -> Bool
    /// Moves a version nobody wants anymore out of the library.
    public var discard: @Sendable (URL) throws -> Void
    public var log: @Sendable (LogLevel, String) -> Void

    /// This Mac's CrossOver, ~/Games/D3DMetal and ~/Downloads.
    public init(crossOver: CrossOver = CrossOver(), log: @escaping @Sendable (LogLevel, String) -> Void = { _, _ in }) {
        self.crossOver = crossOver
        library = URL.homeDirectory.appending(path: "Games/D3DMetal")
        downloads = URL.downloadsDirectory
        volumes = URL(filePath: "/Volumes")
        images = SystemDiskImages()
        signature = .apple
        releases = .macEmu
        isCrossOverRunning = { await crossOver.isRunning() }
        discard = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
        self.log = log
    }
}

/// One copy of D3DMetal in the library.
public struct GPTKBuild: Identifiable, Hashable, Sendable {
    public let version: GPTKVersion
    public let folder: URL
    /// CrossOver's own copy, kept to restore it.
    public let isOriginal: Bool
    /// The CrossOver an original came with, when known.
    public let crossOver: String?
    public var id: String { folder.path }
}

/// What CrossOver has now, and what it could have.
public struct GPTKStatus: Sendable, Equatable {
    public var hasCrossOver = false
    public var crossOverVersion: String?
    /// nil when D3DMetal is missing or incomplete in CrossOver.
    public var installed: GPTKVersion?
    public var original: GPTKBuild?
    /// CrossOver has its own version now, not one from the list.
    public var usesOriginal = false
    /// Apple's builds, newest first, without CrossOver's own copy.
    public var builds: [GPTKBuild] = []
    /// What auto-update keeps in place.
    public var target = GPTKTarget.newest
    /// The newest version Apple has, when the site could be asked.
    public var latestRelease: GPTKVersion?
    public var asksForReleases = true

    public init() {}

    /// A version Apple has that is newer than everything here: the person has to download it.
    public var toDownload: GPTKVersion? {
        guard asksForReleases, let latestRelease else { return nil }
        let have = (builds.map(\.version) + [installed].compactMap(\.self)).max()
        return have.map { latestRelease > $0 } ?? true ? latestRelease : nil
    }

    /// The newest build, when it is newer than what CrossOver has.
    public var update: GPTKBuild? {
        guard let newest = builds.first else { return nil }
        guard let installed else { return newest }
        return newest.version > installed ? newest : nil
    }
}

/// What looking for new versions found.
public struct GPTKScan: Sendable, Equatable {
    public var imported: [GPTKVersion] = []
    /// Images that wait for Apple's license to be accepted.
    public var waitingForLicence: [URL] = []
    /// macOS didn't allow reading Downloads.
    public var downloadsBlocked = false
    public var problems: [String] = []

    public init() {}
}

/// What one background run did.
public enum GPTKAutoResult: Sendable, Equatable {
    case nothing
    case installed(GPTKVersion, replacing: GPTKVersion?)
    /// Ready, but CrossOver or a game is open: the next run tries again.
    case waitingForCrossOver(GPTKVersion)
    case needsAppManagement(GPTKVersion)
    case needsLicence
    /// Apple has a newer version, to download by hand.
    case newRelease(GPTKVersion)
    case downloadsBlocked
    case failed(String)
}

/// Finds, imports, installs and restores D3DMetal. Every change to CrossOver is one atomic exchange of two
/// folders: it has a complete D3DMetal before, during and after.
public actor GPTKManager {
    private let config: GPTKConfiguration
    private var crossOver: CrossOver { config.crossOver }
    private var library: URL { config.library }
    private let files = FileManager.default

    /// An image that can't be opened is tried this many times, until the file changes.
    private static let attempts = 3
    private static let stagingPrefix = ".gptk-staging-"
    private static let importPrefix = ".importing-"

    public init(_ config: GPTKConfiguration = GPTKConfiguration()) { self.config = config }

    // MARK: Looking

    public func status() -> GPTKStatus {
        let state = GPTKState.load(from: library)
        var status = GPTKStatus()
        status.hasCrossOver = crossOver.isInstalled
        status.crossOverVersion = crossOver.version
        status.installed = crossOver.installed
        status.original = originalBuild(state)
        status.usesOriginal = state.usesOriginal
        status.builds = builds(state)
        status.target = state.target
        status.latestRelease = state.announced
        status.asksForReleases = state.asksForReleases
        return status
    }

    /// Notices a CrossOver update, then imports the new versions it finds. Changes only the library.
    public func refresh() async throws -> GPTKScan {
        let lock = try await takeLock()
        defer { lock.release() }
        var state = GPTKState.load(from: library)
        do { try sync(&state) } catch {
            config.log(.warning, "Couldn't keep a copy of CrossOver's D3DMetal: \(error.localizedDescription)")
        }
        return try await scan(&state)
    }

    /// Asks for the newest version's number once a day, or `now`. On its own, never part of an import or an
    /// install: a slow site must not hold up either. Nothing it does is worth an error.
    public func checkRelease(now: Bool = false) async {
        guard let answer = await askForRelease(now: now), let lock = try? await takeLock() else { return }
        defer { lock.release() }
        var state = GPTKState.load(from: library)
        if let version = answer.version { state.announced = version }
        state.askAgain = answer.askAgain
        try? state.save(to: library)
    }

    private func askForRelease(now: Bool) async -> (version: GPTKVersion?, askAgain: Date)? {
        let state = GPTKState.load(from: library)
        guard state.asksForReleases, now || (state.askAgain ?? .distantPast) <= .now else { return nil }
        do {
            guard let version = GPTKReleases.version(in: try await config.releases.page()) else {
                config.log(.warning, "\(GPTKReleases.site) didn't say which GPTK is the newest")
                return (nil, .now + 86_400)
            }
            if version != state.announced { config.log(.info, "The newest GPTK is \(version), says \(GPTKReleases.site)") }
            return (version, .now + 86_400)
        } catch {
            // Offline, most likely.
            config.log(.warning, "Couldn't ask \(GPTKReleases.site) for the newest GPTK: \(error.localizedDescription)")
            return (nil, .now + 3600)
        }
    }

    public func setAsksForReleases(_ on: Bool) async throws {
        let lock = try await takeLock()
        defer { lock.release() }
        var state = GPTKState.load(from: library)
        state.asksForReleases = on
        state.askAgain = nil
        try state.save(to: library)
    }

    private func builds(_ state: GPTKState) -> [GPTKBuild] {
        let names = (try? files.contentsOfDirectory(atPath: library.path)) ?? []
        return names.compactMap { name -> GPTKBuild? in
            guard name != state.original?.folder, let named = GPTKVersion(name) else { return nil }
            let folder = library.appending(path: name)
            guard Payload.quickCheck(folder) == named else { return nil }
            return GPTKBuild(version: named, folder: folder, isOriginal: false, crossOver: nil)
        }
        .sorted { $0.version > $1.version }
    }

    private func originalBuild(_ state: GPTKState) -> GPTKBuild? {
        guard let original = state.original else { return nil }
        let folder = library.appending(path: original.folder)
        guard Payload.quickCheck(folder) != nil else { return nil }
        return GPTKBuild(version: original.version, folder: folder, isOriginal: true, crossOver: original.crossOver)
    }

    // MARK: Following CrossOver

    /// When CrossOver was updated or reinstalled, the D3DMetal in it is its own: keep a copy to restore.
    private func sync(_ state: inout GPTKState) throws {
        guard let current = crossOver.installed else { return }
        let build = crossOver.build
        if state.pending == current {
            // The app stopped between the swap and saving it: this one is ours.
            state.installed = current
            state.crossOverBuild = build
            state.usesOriginal = false
            state.pending = nil
            try state.save(to: library)
            return
        }
        let updated = state.crossOverBuild != nil && state.crossOverBuild != build
        if state.installed != current || updated {
            let version = crossOver.version
            let name = ["CrossOver", version ?? "", build.map { "(\($0))" } ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
            let folder = "Originals/\(name)"
            let target = library.appending(path: folder)
            // A half-finished CrossOver update doesn't pass this, and is looked at again next time.
            _ = try Payload.validate(crossOver.payload, name: "CrossOver", signature: config.signature, isOriginal: true)
            try keep(crossOver.payload, at: target, isOriginal: true)
            let previous = state.original?.folder
            state.original = .init(version: current, folder: folder, crossOver: version)
            state.usesOriginal = true
            state.installed = current
            state.crossOverBuild = build
            state.pending = nil
            try state.save(to: library)
            config.log(.info, "\(name) has its own D3DMetal \(current); a copy is kept")
            // The copy of an older CrossOver can't be of use anymore.
            if let previous, previous != folder, previous.hasPrefix("Originals/") {
                try? files.removeItem(at: library.appending(path: previous))
            }
        } else if state.crossOverBuild == nil || state.pending != nil {
            state.crossOverBuild = build
            state.pending = nil
            try state.save(to: library)
        }
    }

    // MARK: Importing

    private func scan(_ state: inout GPTKState) async throws -> GPTKScan {
        if state.importer < GPTKState.currentImporter {
            state.images = [:]
            state.importer = GPTKState.currentImporter
            try state.save(to: library)
        }
        var result = GPTKScan()
        var images: [URL] = []
        do {
            images = try files.contentsOfDirectory(at: config.downloads, includingPropertiesForKeys: nil)
        } catch CocoaError.fileReadNoPermission {
            result.downloadsBlocked = true
            config.log(.warning, "macOS doesn't allow reading \(config.downloads.path)")
        } catch {
            config.log(.warning, "Couldn't read \(config.downloads.path): \(error.localizedDescription)")
        }
        // An image the person opened in the Finder.
        for name in (try? files.contentsOfDirectory(atPath: config.volumes.path)) ?? [] where ImageNames.isGPTKVolume(name) {
            let volume = config.volumes.appending(path: name)
            let payload = volume.appending(path: "redist/lib/external")
            if files.fileExists(atPath: payload.path) {
                do {
                    let (version, isNew) = try add(payload, name: name)
                    if isNew { result.imported.append(version) }
                } catch {
                    result.problems.append(error.localizedDescription)
                    config.log(.error, "Couldn't import \(name): \(error.localizedDescription)")
                }
            }
            images += (try? files.contentsOfDirectory(at: volume, includingPropertiesForKeys: nil)) ?? []
        }

        for image in images.sorted(by: { $0.path < $1.path }) where ImageNames.isGPTK(image.lastPathComponent) {
            guard let stamp = stamp(of: image) else { continue }
            var record = state.images[image.path] ?? .init(stamp: stamp)
            if record.stamp != stamp { record = .init(stamp: stamp) }
            guard !record.done, record.failures < Self.attempts else { continue }
            if !state.licenceAccepted, await config.images.hasLicence(image) {
                result.waitingForLicence.append(image)
                continue
            }
            do {
                let (version, isNew) = try await open(image, acceptingLicence: state.licenceAccepted)
                if isNew { result.imported.append(version) }
                record.done = true
            } catch let error as GPTKError {
                result.problems.append(error.localizedDescription)
                // Nothing in it for us: that won't change until the file does.
                if case .noGPTKInImage = error { record.done = true } else { record.failures += 1 }
                config.log(.error, "Couldn't import \(image.lastPathComponent): \(error.localizedDescription)")
            }
            state.images[image.path] = record
            try state.save(to: library)
        }
        return result
    }

    /// Imports an image the person chose. Returns its version, and whether it's new here.
    @discardableResult
    public func importImage(_ image: URL, acceptingLicence: Bool = false) async throws -> (version: GPTKVersion, isNew: Bool) {
        let lock = try await takeLock()
        defer { lock.release() }
        var state = GPTKState.load(from: library)
        if acceptingLicence, !state.licenceAccepted {
            state.licenceAccepted = true
            try state.save(to: library)
            config.log(.info, "Apple's Game Porting Toolkit license was accepted")
        }
        if !state.licenceAccepted, await config.images.hasLicence(image) { throw GPTKError.licenceNotAccepted }
        let found = try await open(image, acceptingLicence: state.licenceAccepted)
        if let stamp = stamp(of: image) {
            state.images[image.path] = .init(stamp: stamp, done: true)
            try state.save(to: library)
        }
        return found
    }

    /// Remembers that Apple's license was accepted, for the images found from now on.
    public func acceptLicence() async throws {
        let lock = try await takeLock()
        defer { lock.release() }
        var state = GPTKState.load(from: library)
        state.licenceAccepted = true
        try state.save(to: library)
        config.log(.info, "Apple's Game Porting Toolkit license was accepted")
    }

    private func open(_ image: URL, acceptingLicence: Bool, nested: Bool = false) async throws -> (version: GPTKVersion, isNew: Bool) {
        let name = image.lastPathComponent
        let mounted = try await config.images.attach(image, acceptingLicence: acceptingLicence)
        let result: Result<(version: GPTKVersion, isNew: Bool), any Error>
        do {
            let payload = mounted.appending(path: "redist/lib/external")
            if files.fileExists(atPath: payload.path) {
                result = .success(try add(payload, name: name))
            } else if !nested, let inner = try files.contentsOfDirectory(at: mounted, includingPropertiesForKeys: nil)
                .first(where: { ImageNames.isGPTK($0.lastPathComponent) }) {
                // The whole toolkit's image holds the evaluation environment's.
                result = .success(try await open(inner, acceptingLicence: acceptingLicence, nested: true))
            } else {
                throw GPTKError.noGPTKInImage(name)
            }
        } catch {
            result = .failure(error)
        }
        await config.images.detach(mounted)
        do { return try result.get() } catch let error as GPTKError { throw error } catch {
            throw GPTKError.failed(error.localizedDescription)
        }
    }

    /// Copies a D3DMetal into the library, under its version's name. A damaged copy there is replaced.
    private func add(_ payload: URL, name: String) throws -> (version: GPTKVersion, isNew: Bool) {
        let version = try Payload.validate(payload, name: name, signature: config.signature)
        let target = library.appending(path: version.text)
        let isNew = (try? Payload.validate(target, name: name, signature: config.signature)) != version
        let missing = Payload.parts(in: payload).subtracting(Payload.parts(in: target))
        if !isNew, missing.isEmpty { return (version, false) }
        try keep(payload, at: target)
        config.log(.info, isNew ? "Imported GPTK \(version) from \(name)"
            : "Completed GPTK \(version) from \(name): \(missing.sorted().joined(separator: ", "))")
        return (version, isNew)
    }

    /// Copies beside the target, checks the copy, and only then gives it its name: an interrupted copy
    /// never looks like a version.
    private func keep(_ payload: URL, at target: URL, isOriginal: Bool = false) throws {
        let parent = target.deletingLastPathComponent()
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        removeLeftovers(in: parent, prefix: Self.importPrefix)
        let staging = parent.appending(path: Self.importPrefix + UUID().uuidString)
        defer { try? files.removeItem(at: staging) }
        try Payload.copy(from: payload, to: staging)
        _ = try Payload.validate(staging, name: target.lastPathComponent, signature: config.signature, isOriginal: isOriginal)
        if files.fileExists(atPath: target.path) { try files.removeItem(at: target) }
        try files.moveItem(at: staging, to: target)
    }

    /// Moves a version to the Trash. CrossOver keeps the copy it has.
    public func remove(_ build: GPTKBuild) async throws {
        let lock = try await takeLock()
        defer { lock.release() }
        // Paths, not URLs: the same folder's URL can end with a slash or not.
        guard !build.isOriginal, build.folder.deletingLastPathComponent().standardizedFileURL.path == library.standardizedFileURL.path else { return }
        try config.discard(build.folder)
        // Not brought back by the image it came from, which stays marked as done.
        config.log(.info, "Removed GPTK \(build.version) from the library")
    }

    // MARK: Changing CrossOver

    /// Puts a version in CrossOver. Auto-update then keeps the newest, or this one if it's older.
    public func install(_ build: GPTKBuild) async throws {
        let lock = try await takeLock()
        defer { lock.release() }
        var state = GPTKState.load(from: library)
        try sync(&state)
        let target: GPTKTarget = if build.isOriginal { .original }
            else if let newest = builds(state).first, newest.version > build.version { .version(build.version) }
            else { .newest }
        try await swap(to: build, target: target, state: &state)
    }

    /// Puts back the D3DMetal CrossOver came with. Auto-update then leaves it alone.
    public func restoreOriginal() async throws {
        guard let original = originalBuild(GPTKState.load(from: library)) else { throw GPTKError.noOriginal }
        try await install(original)
    }

    private func swap(to build: GPTKBuild, target: GPTKTarget, state: inout GPTKState) async throws {
        guard crossOver.isInstalled else { throw GPTKError.crossOverMissing }
        if await config.isCrossOverRunning() { throw GPTKError.crossOverRunning }
        let version = try Payload.validate(build.folder, name: build.version.text, signature: config.signature, isOriginal: build.isOriginal)
        let payload = crossOver.payload
        let parent = payload.deletingLastPathComponent()
        removeLeftovers(in: parent, prefix: Self.stagingPrefix)
        let staging = parent.appending(path: Self.stagingPrefix + UUID().uuidString)
        let before = crossOver.installed
        do {
            try Payload.copy(from: build.folder, to: staging)
            _ = try Payload.validate(staging, name: version.text, signature: config.signature, isOriginal: build.isOriginal)
            // Copying took a moment: a game started meanwhile would lose its files.
            if await config.isCrossOverRunning() { throw GPTKError.crossOverRunning }
            state.pending = version
            try state.save(to: library)
            try Self.exchange(staging, payload)
        } catch {
            try? files.removeItem(at: staging)
            state.pending = nil
            try? state.save(to: library)
            let reason = GPTKError.changing(payload, error)
            config.log(.error, "Couldn't put D3DMetal \(version) in CrossOver: \(reason.localizedDescription)")
            throw reason
        }
        // The staging folder now holds what CrossOver had.
        try? files.removeItem(at: staging)
        state.installed = version
        state.crossOverBuild = crossOver.build
        state.pending = nil
        state.target = target
        state.usesOriginal = build.isOriginal
        try state.save(to: library)
        config.log(.info, "CrossOver now uses D3DMetal \(version) (was \(before?.text ?? "none"))")
    }

    /// Both folders trade places in one step of the file system.
    private static func exchange(_ staging: URL, _ payload: URL) throws {
        let exists = FileManager.default.fileExists(atPath: payload.path)
        let flags = UInt32(exists ? RENAME_SWAP : RENAME_EXCL)
        guard renamex_np(staging.path, payload.path, flags) == 0 else { throw GPTKError.posix(errno) }
    }

    // MARK: In the background

    /// One run of auto-update: import what's new, then put the wanted version in CrossOver if it's newer.
    public func runAuto() async -> GPTKAutoResult {
        guard crossOver.isInstalled else { return .nothing }
        do {
            let scan = try await refresh()
            let status = status()
            guard let wanted = Self.wanted(status) else {
                if !scan.waitingForLicence.isEmpty { return .needsLicence }
                if scan.downloadsBlocked { return .downloadsBlocked }
                await checkRelease()
                return self.status().toDownload.map { .newRelease($0) } ?? .nothing
            }
            do {
                let lock = try await takeLock()
                defer { lock.release() }
                var state = GPTKState.load(from: library)
                try sync(&state)
                try await swap(to: wanted, target: state.target, state: &state)
                return .installed(wanted.version, replacing: status.installed)
            } catch GPTKError.crossOverRunning {
                return .waitingForCrossOver(wanted.version)
            } catch GPTKError.appManagementDenied {
                return .needsAppManagement(wanted.version)
            }
        } catch GPTKError.busy {
            return .nothing
        } catch {
            config.log(.error, "Auto-update: \(error.localizedDescription)")
            return .failed(error.localizedDescription)
        }
    }

    /// What auto-update would install now. Never something older than what CrossOver has.
    static func wanted(_ status: GPTKStatus) -> GPTKBuild? {
        switch status.target {
        case .original: return nil
        case .newest: return status.update
        case .version(let version):
            guard let build = status.builds.first(where: { $0.version == version }) else { return nil }
            guard let installed = status.installed else { return build }
            return version > installed ? build : nil
        }
    }

    // MARK: Helpers

    private func takeLock() async throws -> FileLock {
        try files.createDirectory(at: library, withIntermediateDirectories: true)
        let url = library.appending(path: ".lock")
        for _ in 0..<20 {
            if let lock = FileLock(url) { return lock }
            try await Task.sleep(for: .milliseconds(250))
        }
        throw GPTKError.busy
    }

    private func removeLeftovers(in folder: URL, prefix: String) {
        for name in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(prefix) {
            try? files.removeItem(at: folder.appending(path: name))
        }
    }

    private func stamp(of file: URL) -> String? {
        var info = stat()
        guard stat(file.path, &info) == 0 else { return nil }
        return "\(info.st_size)|\(info.st_mtimespec.tv_sec)"
    }
}
