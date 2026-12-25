import AppKit
import GPTKKit
import LogKit
import ProcessKit
import ServiceManagement
import UserNotifications

/// Auto-update: a login agent (Resources/LaunchAgents, registered with SMAppService) that starts this same
/// app with --auto. It runs as the app itself, so what the person allows the app (Downloads, App Management)
/// counts for it too: the reason this isn't a script anymore.
enum AutoUpdate {
    static let plistName = "com.mathieuares.crossovergptk.auto.plist"

    enum Status: Equatable { case off, on, needsApproval }

    static var status: Status {
        guard !Store.isOverridden else { return .off }
        switch SMAppService.agent(plistName: plistName).status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return .off
        }
    }

    /// Registers or removes the agent. Turning it on asks to send notifications first.
    static func set(_ on: Bool) async throws {
        guard !Store.isOverridden else { return }
        let service = SMAppService.agent(plistName: plistName)
        if on {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            try service.register()
        } else {
            try await service.unregister()
        }
    }

    // MARK: One background run

    static func run() async -> Int32 {
        let log = LogStore(fileURL: Store.logURL(auto: true))
        defer { log.flushFile() }
        let config = Store.configuration(log: log, source: "Auto-update")
        // CrossOver is being replaced right now: let its update finish.
        if let changed = try? FileManager.default.attributesOfItem(atPath: config.crossOver.infoPlist.path)[.modificationDate] as? Date,
           abs(changed.timeIntervalSinceNow) < 60 {
            try? await Task.sleep(for: .seconds(20))
        }
        let result = await GPTKManager(config).runAuto()
        if let notice = notice(for: result) {
            if notice.key == nil || notice.key != UserDefaults.standard.string(forKey: noticeKey) {
                await post(notice)
                UserDefaults.standard.set(notice.key, forKey: noticeKey)
            }
        } else if result == .nothing {
            UserDefaults.standard.removeObject(forKey: noticeKey)
        }
        if case .failed = result { return 1 }
        return 0
    }

    private static let noticeKey = "auto.lastNotice"

    struct Notice: Equatable {
        /// The same problem is told once, not every 15 minutes. nil always tells.
        var key: String?
        var title: String
        var body: String
    }

    static func notice(for result: GPTKAutoResult) -> Notice? {
        switch result {
        case .nothing, .waitingForCrossOver: nil
        case .installed(let version, let old):
            Notice(key: nil, title: String(localized: "CrossOver now uses GPTK \(version.title)"),
                   body: old.map { String(localized: "It replaced version \($0.title).") } ?? "")
        case .needsAppManagement(let version):
            Notice(key: "management \(version)", title: String(localized: "GPTK \(version.title) is ready to install"),
                   body: String(localized: "macOS needs your permission to change CrossOver. Open CrossOver GPTK to finish."))
        case .needsLicence:
            Notice(key: "license", title: String(localized: "A new GPTK is in Downloads"),
                   body: String(localized: "Open CrossOver GPTK to accept Apple’s license and import it."))
        case .newRelease(let version):
            Notice(key: "release \(version)", title: String(localized: "GPTK \(version.title) is out"),
                   body: String(localized: "Open CrossOver GPTK to get it from Apple."))
        case .downloadsBlocked:
            Notice(key: "downloads", title: String(localized: "CrossOver GPTK can’t look in Downloads"),
                   body: String(localized: "Open CrossOver GPTK to allow it."))
        case .failed(let reason):
            Notice(key: "failed \(reason)", title: String(localized: "GPTK couldn’t be updated"), body: reason)
        }
    }

    private static func post(_ notice: Notice) async {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        let request = UNNotificationRequest(identifier: "auto", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

/// The first version of this app, a zsh script, and its own agent. macOS never let it read Downloads.
enum OldScript {
    private static let label = "local.crossover-gptk"
    private static var agent: URL { URL.homeDirectory.appending(path: "Library/LaunchAgents/\(label).plist") }

    static var isActive: Bool { !Store.isOverridden && FileManager.default.fileExists(atPath: agent.path) }

    /// Stops its agent and moves the agent's file to the Trash. The old app itself is left where it is.
    static func remove() async throws {
        guard isActive else { return }
        _ = try? await Shell.run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"], timeout: .seconds(20))
        try FileManager.default.trashItem(at: agent, resultingItemURL: nil)
    }
}
