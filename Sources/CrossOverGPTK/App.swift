import AppKit
import AppShellUpdates
import AppTestKit
import GPTKKit
import LogKit
import LogKitUI
import SwiftUI

// CrossOverGPTK
//   CrossOverGPTK                      the app, for this Mac's CrossOver
//   CrossOverGPTK --auto               one background run, then quit (the login agent, AutoUpdate.swift)
//   APP_STORE=<file> CrossOverGPTK     a pretend CrossOver next to <file> (in /tmp); the real one is never touched
//   APP_SNAPSHOT=<dir> CrossOverGPTK   save a PNG of every state in light and dark mode, then quit (tools/snap.sh)
//   APP_SEED=1 CrossOverGPTK           with APP_STORE: a pretend CrossOver with a few versions
//   CrossOverGPTK --selftest           run the self-test on a pretend CrossOver and quit with 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> CrossOverGPTK      run with another accent

@main
enum Main {
    static func main() {
        if CommandLine.arguments.contains("--auto") {
            // The agent has no pretend mode: it must never run from a test.
            guard !Store.isOverridden else { exit(1) }
            Task { exit(await AutoUpdate.run()) }
            RunLoop.main.run()
        } else {
            CrossOverGPTKApp.main()
        }
    }
}

struct CrossOverGPTKApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    static let name = "CrossOver GPTK"
    static let repository = "matguitarist/CrossOverGPTK"

    init() {
        ThemeStore.configure(brand: AccentOption(id: "brand", name: Self.name,
                                                 shades: .init(light: 0xFFB454, base: 0xE07A10, deep: 0xA85400)))
    }

    var body: some Scene {
        Window(Self.name, id: "main") {
            ContentView()
                .environment(model)
                .whatsNew(app: Self.name, repository: Self.repository)
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 480, minHeight: 420)
        }
        .defaultSize(width: 560, height: 600)
        .commands {
            StandardCommands(app: Self.name, repository: Self.repository,
                             updates: AppUpdates(isAvailable: AppUpdater.shared.isAvailable) { AppUpdater.shared.checkForUpdates() },
                             log: .window("log"), logShortcut: KeyboardShortcut("l"))
            CommandGroup(replacing: .newItem) {
                Button("Import Disk Image…") { model.chooseImage() }
                    .keyboardShortcut("o")
                    .disabled(model.isBusy)
                Button("Get GPTK from Apple") { model.openApplesPage() }
                    .keyboardShortcut("d")
                Button("Show Versions in Finder") { model.showLibrary() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
            }
            CommandMenu("CrossOver") {
                Button("Install Newest Version") { model.installNewest() }
                    .keyboardShortcut("i")
                    .disabled(model.status.update == nil || model.isBusy)
                Button("Restore CrossOver’s Own Version") { model.restoreOriginal() }
                    .keyboardShortcut("z", modifiers: [.command, .option])
                    .disabled(!model.canRestore || model.isBusy)
                Divider()
                Button("Refresh") { Task { await model.refresh(askNow: true) } }
                    .keyboardShortcut("r")
                    .disabled(model.isBusy)
            }
        }

        Window("Log", id: "log") {
            LogViewer(model: model.logViewer, options: LogViewerOptions(
                emptyTitle: String(localized: "Nothing Yet"),
                emptyMessage: String(localized: "Every version imported, installed or restored is written here, by the app and by auto-update.")))
                .themed()
                .frame(minWidth: 560, minHeight: 320)
        }
        .defaultSize(width: 760, height: 480)
        .commandsRemoved()  // opened from the Help menu, not listed under Window

        Settings {
            SettingsView()
                .environment(model)
                .themed()
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        _ = AppUpdater.shared
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

/// Where things are. With APP_STORE set, everything is a pretend CrossOver in a folder next to it.
enum Store {
    static var isOverridden: Bool { TestRun.isTestRun() }

    /// The pretend Mac. nil in the real app. Exits with 1 when APP_STORE isn't in /tmp.
    static let sample: GPTKSample? = {
        guard let store = TestRun.store() else { return nil }
        do { return try GPTKSample(root: store.deletingPathExtension().appendingPathExtension("mac")) } catch {
            print("couldn't make the pretend CrossOver: \(error)")
            exit(1)
        }
    }()

    /// The app and the agent each write their own file: two programs can't share one that rotates.
    static func logURL(auto: Bool) -> URL {
        let name = auto ? "Auto-update.log" : "CrossOverGPTK.log"
        if let sample { return sample.root.appending(path: name) }
        return LogStore.defaultFileURL(app: "CrossOverGPTK").deletingLastPathComponent().appending(path: name)
    }

    static func configuration(log: LogStore, source: String) -> GPTKConfiguration {
        let post: @Sendable (GPTKConfiguration.LogLevel, String) -> Void = { level, message in
            let kind: LogLevel = switch level {
            case .info: .info
            case .warning: .warning
            case .error: .error
            }
            log.post(kind, message, source: source)
        }
        return sample?.configuration(log: post) ?? GPTKConfiguration(log: post)
    }
}
