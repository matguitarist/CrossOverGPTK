import Foundation
import ProcessKit
import Testing
@testable import GPTKKit

/// macOS's own tools on images made here, and Apple's signature on this Mac's library when it has one.
@Suite struct SystemTests {
    @Test func opensARealImageAndClosesIt() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "GPTKKitTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appending(path: "source")
        try GPTKSample.writePayload("4.0b4", to: source.appending(path: "redist/lib/external"))
        let image = root.appending(path: "Evaluation environment.dmg")
        try await Shell.run("/usr/bin/hdiutil", ["create", "-quiet", "-srcfolder", source.path, "-volname", "Test", image.path]).check()
        let images = SystemDiskImages()
        #expect(await images.hasLicence(image) == false)
        let folder = try await images.attach(image, acceptingLicence: false)
        #expect(Payload.quickCheck(folder.appending(path: "redist/lib/external")) == GPTKVersion("4.0b4"))
        await images.detach(folder)
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func aFileThatIsNoImageSaysSo() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "GPTKKitTests-\(UUID().uuidString).dmg")
        try Data("not an image".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        await #expect(throws: GPTKError.self) { try await SystemDiskImages().attach(file, acceptingLicence: false) }
    }

    @Test func anythingNotApplesIsRefused() throws {
        #expect(SignatureCheck.apple.isValid(URL(filePath: "/bin/ls")))
        let folder = FileManager.default.temporaryDirectory.appending(path: "GPTKKitTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try GPTKSample.writePayload("4.0b4", to: folder)
        #expect(!SignatureCheck.apple.isValid(folder.appending(path: Payload.framework)))
        #expect(!SignatureCheck.apple.isValid(folder.appending(path: Payload.library)))
    }

    /// Only reads. Skipped on a Mac without a library.
    @Test func applesBuildsPass() throws {
        let library = URL.homeDirectory.appending(path: "Games/D3DMetal")
        for name in (try? FileManager.default.contentsOfDirectory(atPath: library.path)) ?? [] {
            guard let version = GPTKVersion(name) else { continue }
            #expect(try Payload.validate(library.appending(path: name), name: name, signature: .apple) == version)
        }
    }
}
