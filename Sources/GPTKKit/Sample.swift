import Foundation

/// A pretend CrossOver, library and Downloads folder in /tmp, for tests, snapshots and the self-test.
public struct GPTKSample: Sendable {
    public let root: URL
    public let running = Flag()

    /// A switch tests can flip while the engine runs.
    public final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        public init() {}
        public var isOn: Bool {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    /// Starts from nothing: whatever was at `root` is deleted, so it must be in /tmp or the temporary folder.
    public init(root: URL) throws {
        let path = root.resolvingSymlinksInPath().path
        let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path
        precondition(["/tmp/", "/private/tmp/", temporary + "/"].contains { path.hasPrefix($0) }, "a sample lives in /tmp")
        self.root = root
        try? FileManager.default.removeItem(at: root)
        for folder in [library, downloads, volumes] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    public var crossOver: CrossOver { CrossOver(app: root.appending(path: "CrossOver.app")) }
    public var library: URL { root.appending(path: "D3DMetal") }
    public var downloads: URL { root.appending(path: "Downloads") }
    public var volumes: URL { root.appending(path: "Volumes") }

    public func configuration(log: @escaping @Sendable (GPTKConfiguration.LogLevel, String) -> Void = { _, _ in }) -> GPTKConfiguration {
        var config = GPTKConfiguration(crossOver: crossOver, log: log)
        config.library = library
        config.downloads = downloads
        config.volumes = volumes
        config.images = PretendImages()
        config.signature = PretendImages.signature
        config.releases = GPTKReleases { [root] in try Data(contentsOf: root.appending(path: "release.html")) }
        config.isCrossOverRunning = { [running] in running.isOn }
        config.discard = { try FileManager.default.removeItem(at: $0) }
        return config
    }

    /// Installs or updates the pretend CrossOver, with its own D3DMetal.
    public func installCrossOver(_ version: String, build: String, d3dMetal: String) throws {
        let app = crossOver.app
        try? FileManager.default.removeItem(at: app)
        try Self.writePayload(d3dMetal, to: crossOver.payload, maker: "CrossOver \(build)")
        let info = ["CFBundleShortVersionString": version, "CFBundleVersion": build]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: crossOver.infoPlist)
    }

    public func addToLibrary(_ version: String) throws {
        try Self.writePayload(version, to: library.appending(path: version))
    }

    /// What the pretend site says is the newest version.
    public func announce(_ title: String) throws {
        let page = """
            <html><script type="application/ld+json">{"@type":"WebSite","name":"Sample"}</script>
            <script type="application/ld+json">
            {"@type":"SoftwareApplication","name":"Game Porting Toolkit","softwareVersion":"\(title)"}
            </script></html>
            """
        try Data(page.utf8).write(to: root.appending(path: "release.html"))
    }

    /// A pretend disk image. What's in it is one word: a version, "broken" or "empty"; "license" before it asks for one.
    @discardableResult
    public func addImage(_ contents: String, name: String, in folder: URL? = nil) throws -> URL {
        let image = (folder ?? downloads).appending(path: name)
        try Data(contents.utf8).write(to: image)
        return image
    }

    /// The same layout as Apple's: links in the framework, and the version in its Info.plist.
    public static func writePayload(_ version: String, to folder: URL, maker: String = "Apple") throws {
        let files = FileManager.default
        let framework = folder.appending(path: "D3DMetal.framework")
        let resources = framework.appending(path: "Versions/A/Resources")
        try files.createDirectory(at: resources, withIntermediateDirectories: true)
        try Data("D3DMetal \(version) \(maker)".utf8).write(to: framework.appending(path: "Versions/A/D3DMetal"))
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleShortVersionString": version], format: .xml, options: 0)
            .write(to: resources.appending(path: "Info.plist"))
        try files.createSymbolicLink(atPath: framework.appending(path: "Versions/Current").path, withDestinationPath: "A")
        try files.createSymbolicLink(atPath: framework.appending(path: "D3DMetal").path, withDestinationPath: "Versions/Current/D3DMetal")
        try files.createSymbolicLink(atPath: framework.appending(path: "Resources").path, withDestinationPath: "Versions/Current/Resources")
        try Data("libd3dshared \(version) \(maker)".utf8).write(to: folder.appending(path: "libd3dshared.dylib"))
    }
}

/// "Disk images" that are small text files, read by GPTKSample's rules.
struct PretendImages: DiskImageOpening {
    /// A file with "tampered" in it has a bad signature.
    static let signature = SignatureCheck { url in
        let file = url.pathExtension == "framework" ? url.appending(path: "D3DMetal") : url
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        return !text.contains("tampered")
    }

    private func words(_ image: URL) -> [String] {
        ((try? String(contentsOf: image, encoding: .utf8)) ?? "").split(separator: " ").map(String.init)
    }

    func hasLicence(_ image: URL) async -> Bool { words(image).first == "license" }

    func attach(_ image: URL, acceptingLicence: Bool) async throws -> URL {
        var words = words(image)
        if words.first == "license" {
            guard acceptingLicence else { throw GPTKError.licenceNotAccepted }
            words.removeFirst()
        }
        let what = words.first ?? "broken"
        guard what != "broken" else { throw GPTKError.cannotOpenImage(image.lastPathComponent, "") }
        let folder = FileManager.default.temporaryDirectory.appending(path: "gptk-pretend-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if what == "nested" {
            try Data(words.dropFirst().joined(separator: " ").utf8)
                .write(to: folder.appending(path: "Evaluation environment for Windows games.dmg"))
        } else if what != "empty" {
            try GPTKSample.writePayload(what, to: folder.appending(path: "redist/lib/external"),
                                        maker: words.contains("tampered") ? "tampered" : "Apple")
            // A part Apple added later.
            if let extra = words.first(where: { $0.hasSuffix(".dylib") }) {
                try Data((words.contains("fake") ? "tampered" : "extra").utf8)
                    .write(to: folder.appending(path: "redist/lib/external/\(extra)"))
            }
        }
        return folder
    }

    func detach(_ folder: URL) async { try? FileManager.default.removeItem(at: folder) }
}
