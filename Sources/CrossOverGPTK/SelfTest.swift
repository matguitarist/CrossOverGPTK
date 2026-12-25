import AppTestKit
import Foundation
import GPTKKit

/// Self-test for agents: drives the app's model on a pretend CrossOver, prints PASS or FAIL per check, and
/// quits with 0 or 1 (tools/selftest.sh). The engine's own rules are in Tests/GPTKKitTests.
extension SelfTest {
    static func runIfRequested(model: AppModel) {
        run(refusal: "set APP_STORE to a file in /tmp so the test runs on a pretend CrossOver", allowed: Store.sample != nil) {
            guard let sample = Store.sample else { return }
            do { try await checks(model, sample) } catch { check("the pretend CrossOver works", false, "\(error)") }
        }
    }

    private static func checks(_ model: AppModel, _ sample: GPTKSample) async throws {
        check("without CrossOver, the app says so", !model.status.hasCrossOver && model.hasLoaded)
        try sample.installCrossOver("26.3", build: "1", d3dMetal: "3.0")
        await model.refresh()
        check("CrossOver's own version is shown and kept", model.status.usesOriginal && model.status.original?.version.text == "3.0")

        try sample.addImage("license 4.0b3", name: "Evaluation environment for Windows games 3.dmg")
        await model.refresh()
        check("a new image waits for Apple's license", model.scan.waitingForLicence.count == 1 && model.status.builds.isEmpty)
        model.askLicence = model.scan.waitingForLicence
        model.acceptLicence()
        await check("accepting it imports the version", within: .seconds(5)) { model.status.update?.version.text == "4.0b3" && !model.isBusy }
        check("the notice goes away", model.scan.waitingForLicence.isEmpty)

        guard let first = model.status.update else { return }
        sample.running.isOn = true
        await model.install(first)
        check("an open CrossOver asks to quit first", model.quitBefore == first && model.status.installed?.text == "3.0")
        model.quitBefore = nil
        await model.quitAndInstall(first)
        check("Quit and Install installs it", model.isInstalled(first) && model.status.update == nil)

        try sample.addImage("license 4.0b4", name: "Evaluation environment for Windows games 4.dmg")
        await model.refresh()
        check("the next version is imported without asking again", model.status.update?.version.text == "4.0b4")
        if let update = model.status.update { await model.install(update) }
        check("the newest version is installed", model.status.installed?.text == "4.0b4")

        await model.install(first)
        check("an older version can be chosen", model.status.target == .version(first.version) && model.isInstalled(first))
        if let original = model.status.original { await model.install(original) }
        check("CrossOver's own version can be restored", model.status.usesOriginal && !model.canRestore)

        await model.remove(first)
        check("a version can be removed", model.status.builds.map(\.version.text) == ["4.0b4"])

        let bad = try sample.addImage("empty", name: "Other.dmg")
        await model.importImages([bad])
        check("an image with no GPTK explains itself", model.problem?.contains("Other.dmg") == true)
        model.problem = nil

        try sample.announce("4.0 beta 5")
        await model.refresh(askNow: true)
        check("a version only Apple has is announced", model.status.toDownload?.title == "4.0 beta 5")
        await model.setAsksForReleases(false)
        check("the check for new versions can be turned off", model.status.toDownload == nil && !model.status.asksForReleases)

        await model.setAuto(true)
        check("the pretend app never registers its agent", AutoUpdate.status == .off && model.auto == .on)
        let version = first.version
        check("auto-update tells what it did", AutoUpdate.notice(for: .installed(version, replacing: nil))?.title.contains("4.0") == true)
        check("auto-update stays quiet when nothing happened",
              AutoUpdate.notice(for: .nothing) == nil && AutoUpdate.notice(for: .waitingForCrossOver(version)) == nil)
        check("the same problem has the same key, so it's told once",
              AutoUpdate.notice(for: .downloadsBlocked)?.key != nil
              && AutoUpdate.notice(for: .downloadsBlocked) == AutoUpdate.notice(for: .downloadsBlocked))

        model.log.flushFile()
        let written = (try? String(contentsOf: Store.logURL(auto: false), encoding: .utf8)) ?? ""
        check("the log has every change", written.contains("Imported GPTK 4.0b4") && written.contains("CrossOver now uses D3DMetal 4.0b4"))
    }
}
