import AppKit
import AppTestKit
import GPTKKit
import SwiftUI

/// Screenshot mode for agents (tools/snap.sh): every state of the window and every Settings tab, light and dark.
/// APP_SNAPSHOT_PAGES=update,settings limits them. Never runs against the real CrossOver.
enum Snapshot {
    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        guard let run = SnapshotRun.requested(layoutData: { GridProbes.shared.layoutData(window: $0) }) else { return }
        Task {
            await run.start()
            await run.shoot("update", show: {}, hide: {})
            await run.shoot("notices", show: {
                model.pretend(downloadsBlocked: true, oldScript: true)
                model.needsAppManagement = true
            }, hide: {
                model.pretend()
                model.needsAppManagement = false
            })
            await run.shoot("quit", show: { model.quitBefore = model.status.update }, hide: { model.quitBefore = nil })
            await run.shoot("license", show: { model.askLicence = [URL(filePath: "/tmp/sample.dmg")] }, hide: { model.askLicence = [] })
            await run.shoot("nocrossover", show: { model.pretend(noCrossOver: true) }, hide: { model.pretend() })
            if let newest = model.status.update { await model.install(newest) }
            await model.setAuto(true)
            await run.shoot("current", show: {}, hide: {})
            await run.shoot("release", show: {
                try? Store.sample?.announce("4.0 beta 5")
                await model.refresh(askNow: true)
            }, hide: {})
            await run.shootSettings(tabs: SettingsTab.allCases.map(\.rawValue), open: { openSettings() },
                                    select: { tab in if let tab = SettingsTab(rawValue: tab) { model.settingsTab = tab } })
            run.finish()
        }
    }
}

/// APP_SEED=1: CrossOver 26.3 with 4.0 beta 3 in use, and beta 4 just downloaded.
enum SeedData {
    static func fillIfRequested() async {
        guard TestRun.isSeeded(), let sample = Store.sample else { return }
        do {
            try sample.installCrossOver("26.3", build: "26.3.0.39832", d3dMetal: "3.0")
            try sample.announce("4.0 beta 4")
            try sample.addToLibrary("4.0b2")
            try sample.addToLibrary("4.0b3")
            let manager = GPTKManager(sample.configuration())
            _ = try await manager.refresh()
            if let build = await manager.status().update { try await manager.install(build) }
            try sample.addImage("4.0b4", name: "Evaluation_environment_for_Windows_games_4.0_beta_4.dmg")
        } catch {
            print("seed failed: \(error)")
        }
    }
}
