import AppTestKit
import GPTKKit
import ServiceManagement
import SwiftUI

enum SMSettings {
    static func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }
}

/// The one window: what CrossOver has, what needs attention, the versions, and auto-update.
struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Form {
            Section { StatusHeader() }
            Notices()
            if model.status.hasCrossOver { Versions() }
            if model.status.hasCrossOver { AutoSection() }
        }
        .formStyle(.grouped)
        .gridArea("main", inset: 0)
        .noInitialFocus()
        .toolbar { toolbar }
        .dropDestination(for: URL.self) { urls, _ in
            let images = urls.filter { $0.pathExtension.lowercased() == "dmg" }
            Task { await model.importImages(images) }
            return !images.isEmpty
        }
        .modifier(Questions())
        // Back from Apple's page or System Settings: a new download or permission shows at once.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if model.hasLoaded, !Store.isOverridden { Task { await model.refresh() } }
        }
        .task {
            await SeedData.fillIfRequested()
            await model.refresh()
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem {
            Button("Get GPTK from Apple", systemImage: "arrow.down.circle") { model.openApplesPage() }
                .help("Open Apple’s download page (Command-D)")
        }
        ToolbarItem {
            Button("Import Disk Image…", systemImage: "square.and.arrow.down") { model.chooseImage() }
                .help("Import a Game Porting Toolkit disk image (Command-O)")
                .disabled(model.isBusy)
        }
        ToolbarItem {
            Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.refresh(askNow: true) } }
                .help("Look for new versions again (Command-R)")
                .disabled(model.isBusy)
        }
    }
}

/// The answer to "is CrossOver up to date?", with the one button that matters.
private struct StatusHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Without a button, the header that leaves no room for one.
        if hasAction { header } else { PageHeader(symbol: symbol, title: title, summary: summary) }
    }

    private var isWorking: Bool { model.work != nil && model.work != .looking }
    private var hasAction: Bool {
        isWorking || model.status.hasCrossOver && (model.status.update != nil || model.status.builds.isEmpty)
    }

    private var header: some View {
        PageHeader(symbol: symbol, title: title, summary: summary) {
            if let work = model.work, isWorking {
                ProgressView().controlSize(.small)
                Text(progress(work)).foregroundStyle(.secondary)
            } else if let update = model.status.update {
                Button("Install \(update.version.title)") { Task { await model.install(update) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isBusy)
            } else {
                Button("Get GPTK from Apple") { model.openApplesPage() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private var symbol: String {
        if !model.status.hasCrossOver { return "questionmark" }
        return model.status.update == nil ? "checkmark" : "arrow.down"
    }

    private var title: String {
        let status = model.status
        guard model.hasLoaded else { return String(localized: "Looking at CrossOver…") }
        guard status.hasCrossOver else { return String(localized: "CrossOver isn’t installed") }
        if let update = status.update { return String(localized: "GPTK \(update.version.title) is ready to install") }
        guard let installed = status.installed else { return String(localized: "D3DMetal is missing from CrossOver") }
        if status.usesOriginal { return String(localized: "CrossOver uses its own D3DMetal \(installed.title)") }
        return String(localized: "CrossOver uses GPTK \(installed.title)")
    }

    private var summary: String {
        let status = model.status
        guard model.hasLoaded else { return "" }
        guard status.hasCrossOver else { return String(localized: "Put CrossOver in the Applications folder, then come back here.") }
        let crossOver = status.crossOverVersion ?? "?"
        guard let installed = status.installed else {
            return String(localized: "Games that use DirectX 11 and 12 won’t start until a version is installed.")
        }
        if status.update != nil { return String(localized: "CrossOver \(crossOver) uses version \(installed.title) now.") }
        if status.builds.isEmpty { return String(localized: "Download the “Evaluation environment for Windows games” from Apple to get a newer one.") }
        if status.asksForReleases, status.latestRelease == installed {
            return String(localized: "CrossOver \(crossOver) has Apple’s newest version.")
        }
        return String(localized: "CrossOver \(crossOver) has the newest version you’ve downloaded.")
    }

    private func progress(_ work: AppModel.Work) -> String {
        switch work {
        case .looking: ""
        case .importing: String(localized: "Importing…")
        case .changing(let version): String(localized: "Installing \(version.title)…")
        }
    }
}

/// What stands in the way, each with the button that fixes it.
private struct Notices: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.needsAppManagement {
            notice("macOS didn’t allow the change to CrossOver",
                   "Turn on CrossOver GPTK in Privacy & Security > App Management, then install again. CrossOver wasn’t changed.",
                   symbol: "lock.shield", button: "Open Settings") { model.openAppManagement() }
        }
        if !model.scan.waitingForLicence.isEmpty {
            notice("A new GPTK is in Downloads", "Accept Apple’s license once to import it.",
                   symbol: "doc.text", button: "Import…") { model.askLicence = model.scan.waitingForLicence }
        }
        if let version = model.status.toDownload, model.status.hasCrossOver {
            notice("GPTK \(version.title) is out",
                   "Download the “Evaluation environment for Windows games” from Apple. This app finds it in Downloads.",
                   symbol: "sparkles", button: "Get It from Apple") { model.openApplesPage() }
        }
        if model.scan.downloadsBlocked {
            notice("macOS is blocking the Downloads folder",
                   "Turn on Downloads for CrossOver GPTK in Files & Folders so new versions are found. You can also drop a disk image on this window.",
                   symbol: "folder.badge.questionmark", button: "Open Settings") { model.openFilesAndFolders() }
        }
        if model.hasOldScript {
            notice("The old CrossOver GPTK script is still running",
                   "It can’t read Downloads, so it never finds new versions. This app takes over its versions and settings.",
                   symbol: "terminal", button: "Replace It") { Task { await model.setAuto(true) } }
        }
    }

    private func notice(_ title: LocalizedStringKey, _ text: LocalizedStringKey, symbol: String,
                        button: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Section {
            LabeledContent {
                Button(button, action: action).disabled(model.isBusy)
            } label: {
                Label {
                    Text(title)
                    Text(text)
                } icon: {
                    Image(systemName: symbol).foregroundStyle(.orange)
                }
            }
        }
    }
}

private struct Versions: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section("Versions") {
            ForEach(model.status.builds) { VersionRow(build: $0) }
            if let original = model.status.original { VersionRow(build: original) }
        }
    }
}

private struct VersionRow: View {
    @Environment(AppModel.self) private var model
    let build: GPTKBuild

    var body: some View {
        LabeledContent {
            if model.isInstalled(build) {
                Tag(String(localized: "In use"), symbol: "checkmark")
            } else {
                Button(build.isOriginal ? "Restore" : "Install") { Task { await model.install(build) } }
                    .disabled(model.isBusy)
                    .help(build.isOriginal ? "Put back the version CrossOver came with" : "Put this version in CrossOver")
            }
        } label: {
            Text(verbatim: build.isOriginal ? "D3DMetal \(build.version.title)" : "GPTK \(build.version.title)")
            Text(source)
        }
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([build.folder]) }
            if model.isInstalled(build) {
                Button("Install Again") { Task { await model.install(build) } }
                    .disabled(model.isBusy)
            }
            if !build.isOriginal {
                Button("Move to Trash") { Task { await model.remove(build) } }
                    .disabled(model.isBusy)
            }
        }
    }

    private var source: String {
        guard build.isOriginal else { return String(localized: "From Apple’s Game Porting Toolkit") }
        guard let crossOver = build.crossOver else { return String(localized: "Came with CrossOver") }
        return String(localized: "Came with CrossOver \(crossOver)")
    }
}

private struct AutoSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle(isOn: Binding(get: { model.auto != .off }, set: { on in Task { await model.setAuto(on) } })) {
                Text("Keep GPTK in CrossOver")
                Text(explanation)
            }
            if model.auto == .needsApproval {
                LabeledContent {
                    Button("Open Login Items") { model.openLoginItems() }
                } label: {
                    Label("Allow CrossOver GPTK in Login Items to turn this on.", systemImage: "exclamationmark.triangle")
                }
            }
        }
    }

    private var explanation: String {
        switch model.status.target {
        case .newest:
            String(localized: "Installs new versions from Downloads, and puts GPTK back after a CrossOver update. Waits until CrossOver is closed.")
        case .version(let version):
            String(localized: "Puts \(version.title) back after a CrossOver update, because you chose it. Install the newest version to follow new ones again.")
        case .original:
            String(localized: "Paused while CrossOver uses its own version. Install a GPTK version to start again.")
        }
    }
}

/// The alerts and questions of the window.
private struct Questions: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        content
            .alert("CrossOver GPTK", isPresented: Binding(get: { model.problem != nil }, set: { if !$0 { model.problem = nil } })) {
                Button("OK") { model.problem = nil }
            } message: {
                Text(model.problem ?? "")
            }
            .alert("Quit CrossOver to install?", isPresented: Binding(get: { model.quitBefore != nil }, set: { if !$0 { model.quitBefore = nil } }),
                   presenting: model.quitBefore) { build in
                Button("Quit and Install") { Task { await model.quitAndInstall(build) } }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("CrossOver or a game is open. Save your game first.")
            }
            .alert("Accept Apple’s license?", isPresented: Binding(get: { !model.askLicence.isEmpty }, set: { if !$0 { model.askLicence = [] } }),
                   presenting: model.askLicence.first) { image in
                Button("Accept and Import") { model.acceptLicence() }
                Button("Read It First") { NSWorkspace.shared.open(image) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("The Game Porting Toolkit comes with a license agreement from Apple. Read It First opens the disk image, which shows it. Your answer is kept for later versions.")
            }
    }
}
