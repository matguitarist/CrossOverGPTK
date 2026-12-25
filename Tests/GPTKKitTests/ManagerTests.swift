import Foundation
import ProcessKit
import Testing
@testable import GPTKKit

/// Every test has its own pretend CrossOver in the temporary folder.
@Suite struct ManagerTests {
    let sample: GPTKSample
    let manager: GPTKManager

    init() throws {
        sample = try GPTKSample(root: FileManager.default.temporaryDirectory.appending(path: "GPTKKitTests-\(UUID().uuidString)"))
        try sample.installCrossOver("26.3", build: "26.3.0.1", d3dMetal: "3.0")
        manager = GPTKManager(sample.configuration())
    }

    private func version(_ text: String) -> GPTKVersion { GPTKVersion(text)! }
    private func maker() -> String { (try? String(contentsOf: sample.crossOver.payload.appending(path: "libd3dshared.dylib"), encoding: .utf8)) ?? "" }
    private func leftovers() -> [String] {
        [sample.crossOver.payload.deletingLastPathComponent(), sample.library].flatMap {
            ((try? FileManager.default.contentsOfDirectory(atPath: $0.path)) ?? []).filter { $0.hasPrefix(".gptk") || $0.hasPrefix(".importing") }
        }
    }

    @Test func importsFromDownloadsAndInstalls() async throws {
        try sample.addImage("4.0b4", name: "Evaluation_environment_for_Windows_games_4.0_beta_4.dmg")
        let scan = try await manager.refresh()
        #expect(scan.imported == [version("4.0b4")])
        var status = await manager.status()
        #expect(status.installed == version("3.0"))
        let update = try #require(status.update)
        try await manager.install(update)
        status = await manager.status()
        #expect(status.installed == version("4.0b4"))
        #expect(status.update == nil)
        #expect(status.target == .newest)
        #expect(status.original?.version == version("3.0"))
        #expect(status.original?.crossOver == "26.3")
        #expect(leftovers().isEmpty)
        #expect(try await manager.refresh().imported.isEmpty)
    }

    @Test func restoresCrossOversOwnCopy() async throws {
        try sample.addToLibrary("4.0b4")
        _ = try await manager.refresh()
        try await manager.install(try #require(await manager.status().update))
        #expect(maker().contains("4.0b4 Apple"))
        try await manager.restoreOriginal()
        #expect(maker().contains("3.0 CrossOver 26.3.0.1"))
        #expect(await manager.status().target == .original)
        #expect(await manager.runAuto() == .nothing)
    }

    @Test func autoPutsItBackAfterACrossOverUpdate() async throws {
        try sample.addToLibrary("4.0b4")
        #expect(await manager.runAuto() == .installed(version("4.0b4"), replacing: version("3.0")))
        try sample.installCrossOver("26.4", build: "26.4.0.1", d3dMetal: "3.0")
        #expect(await manager.runAuto() == .installed(version("4.0b4"), replacing: version("3.0")))
        let status = await manager.status()
        #expect(status.original?.crossOver == "26.4")
        let originals = try FileManager.default.contentsOfDirectory(atPath: sample.library.appending(path: "Originals").path)
        #expect(originals == ["CrossOver 26.4 (26.4.0.1)"])
    }

    /// The script missed this: CrossOver ships the version that was already installed.
    @Test func aCrossOverUpdateWithTheSameVersionIsItsOwnCopy() async throws {
        try sample.addToLibrary("4.0b4")
        _ = await manager.runAuto()
        try sample.installCrossOver("27.0", build: "27.0.0.1", d3dMetal: "4.0b4")
        #expect(await manager.runAuto() == .nothing)
        let original = try #require(await manager.status().original)
        #expect(original.version == version("4.0b4"))
        #expect(original.crossOver == "27.0")
    }

    @Test func autoNeverGoesBackToAnOlderVersion() async throws {
        try sample.addToLibrary("4.0b4")
        _ = await manager.runAuto()
        try sample.installCrossOver("27.0", build: "27.0.0.1", d3dMetal: "4.0")
        #expect(await manager.runAuto() == .nothing)
        #expect(await manager.status().installed == version("4.0"))
    }

    @Test func anOlderVersionThePersonChoseStays() async throws {
        try sample.addToLibrary("4.0b3")
        try sample.addToLibrary("4.0b4")
        _ = await manager.runAuto()
        let older = try #require(await manager.status().builds.last)
        try await manager.install(older)
        #expect(await manager.status().target == .version(version("4.0b3")))
        #expect(await manager.runAuto() == .nothing)
        try sample.installCrossOver("26.4", build: "26.4.0.1", d3dMetal: "3.0")
        #expect(await manager.runAuto() == .installed(version("4.0b3"), replacing: version("3.0")))
    }

    @Test func waitsWhileCrossOverRuns() async throws {
        try sample.addToLibrary("4.0b4")
        sample.running.isOn = true
        #expect(await manager.runAuto() == .waitingForCrossOver(version("4.0b4")))
        #expect(maker().contains("3.0"))
        sample.running.isOn = false
        #expect(await manager.runAuto() == .installed(version("4.0b4"), replacing: version("3.0")))
    }

    @Test func aRefusedChangeLeavesCrossOverAsItWas() async throws {
        try sample.addToLibrary("4.0b4")
        let folder = sample.crossOver.payload.deletingLastPathComponent().path
        _ = try await manager.refresh()
        chmod(folder, 0o555)
        defer { chmod(folder, 0o755) }
        let build = try #require(await manager.status().update)
        await #expect(throws: GPTKError.notWritable(sample.crossOver.payload.path)) { try await manager.install(build) }
        #expect(maker().contains("3.0 CrossOver"))
        #expect(await manager.status().installed == version("3.0"))
    }

    @Test func macOSsProtectionIsNamed() {
        let wrapped = CocoaError(.fileWriteNoPermission, userInfo: [NSUnderlyingErrorKey: GPTKError.posix(EPERM)])
        #expect(GPTKError.changing(URL(filePath: "/x"), wrapped) == .appManagementDenied)
    }

    @Test func aDamagedVersionIsNeverInstalled() async throws {
        try sample.addToLibrary("4.0b4")
        _ = try await manager.refresh()
        let build = try #require(await manager.status().update)
        try Data("tampered".utf8).write(to: build.folder.appending(path: "libd3dshared.dylib"))
        await #expect(throws: GPTKError.notFromApple("4.0b4")) { try await manager.install(build) }
        #expect(maker().contains("3.0"))
    }

    @Test func aFakeImageIsRefused() async throws {
        try sample.addImage("9.0 tampered", name: "Evaluation environment for Windows games 9.dmg")
        let scan = try await manager.refresh()
        #expect(scan.imported.isEmpty && scan.problems.count == 1)
        #expect(await manager.runAuto() == .nothing)
        #expect(await manager.status().builds.isEmpty)
    }

    @Test func aPartialCopyIsNotAVersionAndIsReplaced() async throws {
        let folder = sample.library.appending(path: "4.0b4")
        try sample.addToLibrary("4.0b4")
        try FileManager.default.removeItem(at: folder.appending(path: "D3DMetal.framework/Versions/A/D3DMetal"))
        #expect(await manager.status().builds.isEmpty)
        try sample.addImage("4.0b4", name: "Evaluation environment for Windows games.dmg")
        #expect(try await manager.refresh().imported == [version("4.0b4")])
        #expect(await manager.status().builds.count == 1)
    }

    @Test func aBrokenImageIsTriedAgainAndAnewWhenItChanges() async throws {
        let name = "Evaluation environment for Windows games.dmg"
        try sample.addImage("broken", name: name)
        for _ in 0..<3 { #expect(try await manager.refresh().problems.count == 1) }
        #expect(try await manager.refresh().problems.isEmpty)
        try sample.addImage("4.0b4 whole", name: name)
        #expect(try await manager.refresh().imported == [version("4.0b4")])
    }

    @Test func theWholeToolkitsImageIsOpenedToo() async throws {
        try sample.addImage("nested 4.0b4", name: "Game_Porting_Toolkit_4.0_beta_4.dmg")
        #expect(try await manager.refresh().imported == [version("4.0b4")])
    }

    @Test func aMountedToolkitIsFound() async throws {
        let volume = sample.volumes.appending(path: "Evaluation environment for Windows games")
        try GPTKSample.writePayload("4.0b4", to: volume.appending(path: "redist/lib/external"))
        #expect(try await manager.refresh().imported == [version("4.0b4")])
    }

    @Test func theLicenseIsAskedOnce() async throws {
        let image = try sample.addImage("license 4.0b4", name: "Evaluation environment for Windows games.dmg")
        #expect(try await manager.refresh().waitingForLicence.map(\.lastPathComponent) == [image.lastPathComponent])
        #expect(await manager.runAuto() == .needsLicence)
        await #expect(throws: GPTKError.licenceNotAccepted) { try await manager.importImage(image) }
        #expect(try await manager.importImage(image, acceptingLicence: true).version == version("4.0b4"))
        try sample.addImage("license 4.0b5", name: "Evaluation environment for Windows games 5.dmg")
        #expect(try await manager.refresh().imported == [version("4.0b5")])
    }

    @Test func aBlockedDownloadsFolderIsSaid() async throws {
        chmod(sample.downloads.path, 0)
        defer { chmod(sample.downloads.path, 0o755) }
        #expect(try await manager.refresh().downloadsBlocked)
        #expect(await manager.runAuto() == .downloadsBlocked)
    }

    @Test func aCrashAfterTheSwapIsNotTakenForAnUpdate() async throws {
        try sample.addToLibrary("4.0b4")
        _ = try await manager.refresh()
        var state = GPTKState.load(from: sample.library)
        state.pending = version("4.0b4")
        try state.save(to: sample.library)
        try FileManager.default.removeItem(at: sample.crossOver.payload)
        try GPTKSample.writePayload("4.0b4", to: sample.crossOver.payload)
        _ = try await manager.refresh()
        #expect(await manager.status().original?.version == version("3.0"))
    }

    @Test func aMissingD3DMetalCanBeInstalled() async throws {
        try sample.addToLibrary("4.0b4")
        _ = try await manager.refresh()
        try FileManager.default.removeItem(at: sample.crossOver.payload)
        #expect(await manager.status().installed == nil)
        try await manager.install(try #require(await manager.status().update))
        #expect(await manager.status().installed == version("4.0b4"))
    }

    /// 4.0 beta 4 brought CrossArchitecture.framework next to the two known parts.
    @Test func everyPartIsCopied() async throws {
        try sample.addImage("4.0b4 libnew.dylib", name: "Evaluation environment for Windows games.dmg")
        #expect(await manager.runAuto() == .installed(version("4.0b4"), replacing: version("3.0")))
        #expect(FileManager.default.fileExists(atPath: sample.crossOver.payload.appending(path: "libnew.dylib").path))
        try await manager.restoreOriginal()
        #expect(!FileManager.default.fileExists(atPath: sample.crossOver.payload.appending(path: "libnew.dylib").path))
    }

    @Test func aNewPartMustBeApplesToo() async throws {
        try sample.addImage("4.0b4 libnew.dylib fake", name: "Evaluation environment for Windows games.dmg")
        #expect(try await manager.refresh().problems.count == 1)
        #expect(await manager.status().builds.isEmpty)
    }

    @Test func anIncompleteOlderImportIsCompleted() async throws {
        try sample.addImage("4.0b4 libnew.dylib", name: "Evaluation environment for Windows games.dmg")
        _ = try await manager.refresh()
        let part = sample.library.appending(path: "4.0b4/libnew.dylib")
        try FileManager.default.removeItem(at: part)
        // As the first importer left it: marked as done, with no importer number.
        let file = sample.library.appending(path: "state.json")
        var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        json["importer"] = nil
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        #expect(try await manager.refresh().imported.isEmpty)
        #expect(FileManager.default.fileExists(atPath: part.path))
    }

    @Test func tellsAboutAVersionToDownload() async throws {
        try sample.addToLibrary("4.0b4")
        try sample.announce("4.0 beta 5")
        #expect(await manager.runAuto() == .installed(version("4.0b4"), replacing: version("3.0")))
        #expect(await manager.status().toDownload == version("4.0b5"))
        #expect(await manager.runAuto() == .newRelease(version("4.0b5")))
        try sample.addImage("4.0b5", name: "Evaluation environment for Windows games.dmg")
        #expect(await manager.runAuto() == .installed(version("4.0b5"), replacing: version("4.0b4")))
        #expect(await manager.status().toDownload == nil)
    }

    @Test func asksOnceADayAndOnlyWhenWanted() async throws {
        try sample.announce("4.0 beta 4")
        _ = try await manager.refresh()
        try sample.announce("4.0 beta 5")
        _ = try await manager.refresh()
        #expect(await manager.status().latestRelease == version("4.0b4"))
        _ = try await manager.refresh(askNow: true)
        #expect(await manager.status().latestRelease == version("4.0b5"))
        try await manager.setAsksForReleases(false)
        try sample.announce("4.0 beta 6")
        _ = try await manager.refresh(askNow: true)
        #expect(await manager.status().latestRelease == version("4.0b5"))
        #expect(await manager.status().toDownload == nil)
    }

    /// The site being down, or changing, is never a problem for the rest.
    @Test func aSiteThatSaysNothingChangesNothing() async throws {
        try sample.addToLibrary("4.0b4")
        #expect(await manager.runAuto() == .installed(version("4.0b4"), replacing: version("3.0")))
        try sample.announce("soon")
        _ = try await manager.refresh(askNow: true)
        #expect(await manager.status().latestRelease == nil)
        #expect(await manager.runAuto() == .nothing)
    }

    @Test func aRemovedVersionStaysAway() async throws {
        try sample.addImage("4.0b4", name: "Evaluation environment for Windows games.dmg")
        _ = try await manager.refresh()
        try await manager.remove(try #require(await manager.status().builds.first))
        #expect(await manager.status().builds.isEmpty)
        #expect(try await manager.refresh().imported.isEmpty)
    }

    @Test func theScriptsFilesCarryOver() async throws {
        try sample.addToLibrary("3.0")
        try sample.addToLibrary("4.0b3")
        try FileManager.default.removeItem(at: sample.crossOver.payload)
        try GPTKSample.writePayload("4.0b3", to: sample.crossOver.payload)
        for (name, value) in [("original", "3.0"), ("seen", "4.0b3"), ("mode", "gptk")] {
            try Data((value + "\n").utf8).write(to: sample.library.appending(path: "." + name))
        }
        _ = try await manager.refresh()
        let status = await manager.status()
        #expect(status.original?.version == version("3.0"))
        #expect(status.builds.map(\.version) == [version("4.0b3")])
        #expect(!FileManager.default.fileExists(atPath: sample.library.appending(path: "Originals").path))
    }

    @Test func onlyOneChangeAtATime() async throws {
        _ = try await manager.refresh()
        let lock = try #require(FileLock(sample.library.appending(path: ".lock")))
        await #expect(throws: GPTKError.busy) { try await manager.refresh() }
        lock.release()
        _ = try await manager.refresh()
    }

    @Test func extensionsDontCountAsRunning() {
        let app = sample.crossOver.app.path
        func process(_ path: String) -> RunningProcess { RunningProcess(pid: 1, path: app + path, arguments: []) }
        #expect(sample.crossOver.isRunning(in: [process("/Contents/MacOS/CrossOver")]))
        #expect(sample.crossOver.isRunning(in: [process("/Contents/SharedSupport/CrossOver/bin/wineserver")]))
        #expect(!sample.crossOver.isRunning(in: [process("/Contents/PlugIns/Preview.appex/Contents/MacOS/Preview")]))
    }
}
