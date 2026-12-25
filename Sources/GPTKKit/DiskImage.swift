import Foundation
import ProcessKit

/// Opens Apple's disk images. Tests use their own.
public protocol DiskImageOpening: Sendable {
    /// True when the image asks to accept a license before it opens.
    func hasLicence(_ image: URL) async -> Bool
    /// Attaches the image read-only, out of the Finder's sight, and returns the folder it shows up in.
    func attach(_ image: URL, acceptingLicence: Bool) async throws -> URL
    func detach(_ folder: URL) async
}

/// macOS's own tools: diskutil, then hdiutil where diskutil can't.
public struct SystemDiskImages: DiskImageOpening {
    public init() {}

    public func hasLicence(_ image: URL) async -> Bool {
        guard let output = try? await Shell.run("/usr/bin/hdiutil", ["imageinfo", "-plist", image.path], timeout: .seconds(60)),
              output.succeeded,
              let info = try? PropertyListSerialization.propertyList(from: output.stdout, format: nil) as? [String: Any],
              let properties = info["Properties"] as? [String: Any],
              let licence = properties["Software License Agreement"] as? Bool else { return true }  // unknown: ask
        return licence
    }

    public func attach(_ image: URL, acceptingLicence: Bool) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gptk-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The license is shown through a pager, then a Y is expected.
        var options = Shell.Options(environment: ["PAGER": "/bin/cat"], timeout: .seconds(180))
        if acceptingLicence { options.input = .data(Data("Y\n".utf8)) }
        let commands = [
            ("/usr/sbin/diskutil", ["image", "attach", "--readOnly", "--nobrowse", "--mountPoint", folder.path, image.path]),
            ("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-mountpoint", folder.path, image.path]),
        ]
        var reason = ""
        for (tool, arguments) in commands {
            do {
                let output = try await Shell.run(tool, arguments, options: options)
                if output.succeeded, isMountPoint(folder) { return folder }
                reason = output.message
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                reason = error.localizedDescription
            }
        }
        try? FileManager.default.removeItem(at: folder)
        // Only the last line: a license before it would fill the message.
        throw GPTKError.cannotOpenImage(image.lastPathComponent, reason.split(whereSeparator: \.isNewline).last.map(String.init) ?? "")
    }

    public func detach(_ folder: URL) async {
        let ejected = try? await Shell.run("/usr/sbin/diskutil", ["eject", folder.path], timeout: .seconds(60))
        if ejected?.succeeded != true {
            _ = try? await Shell.run("/usr/bin/hdiutil", ["detach", "-force", folder.path], timeout: .seconds(60))
        }
        // rmdir, never a recursive delete: if the image is still there, its files aren't touched.
        rmdir(folder.path)
    }

    private func isMountPoint(_ folder: URL) -> Bool {
        var here = stat(), parent = stat()
        guard stat(folder.path, &here) == 0, stat(folder.deletingLastPathComponent().path, &parent) == 0 else { return false }
        return here.st_dev != parent.st_dev
    }
}

/// Which files in Downloads are worth opening.
enum ImageNames {
    static func isGPTK(_ name: String) -> Bool {
        let words = name.lowercased().replacing("_", with: " ").replacing("-", with: " ")
        guard words.hasSuffix(".dmg") else { return false }
        return (words.contains("evaluation") && words.contains("environment")) || words.contains("game porting toolkit")
    }

    /// A mounted volume of the toolkit, by its name.
    static func isGPTKVolume(_ name: String) -> Bool { isGPTK(name + ".dmg") }
}
