import Foundation
import ProcessKit

/// CrossOver.app, and the folder in it that holds D3DMetal.
public struct CrossOver: Sendable, Equatable {
    public static let bundleID = "com.codeweavers.CrossOver"

    public let app: URL

    public init(app: URL = URL(filePath: "/Applications/CrossOver.app")) { self.app = app }

    /// The folder that is swapped.
    public var payload: URL { app.appending(path: "Contents/SharedSupport/CrossOver/lib64/apple_gptk/external") }
    public var infoPlist: URL { app.appending(path: "Contents/Info.plist") }

    public var isInstalled: Bool { FileManager.default.fileExists(atPath: payload.deletingLastPathComponent().path) }
    /// "26.3"
    public var version: String? { info("CFBundleShortVersionString") }
    /// "26.3.0.39832": changes with every update, even one that keeps the version.
    public var build: String? { info("CFBundleVersion") }
    public var installed: GPTKVersion? { Payload.quickCheck(payload) }

    private func info(_ key: String) -> String? {
        guard let data = try? Data(contentsOf: infoPlist),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return info[key] as? String
    }

    /// True while CrossOver, its Wine server or a game runs. Its Finder and Spotlight extensions don't count:
    /// macOS keeps those alive on its own.
    public func isRunning(in processes: [RunningProcess]) -> Bool {
        let folders = ["Contents/MacOS/", "Contents/SharedSupport/"].map { app.path + "/" + $0 }
        return processes.contains { process in folders.contains { process.path.hasPrefix($0) } }
    }

    public func isRunning() async -> Bool { isRunning(in: await ProcessList.snapshot()) }
}
