import AppKit
import GPTKKit
import LogKit
import LogKitUI
import Observation
import UniformTypeIdentifiers

@Observable
final class AppModel {
    enum Work: Equatable { case looking, importing, changing(GPTKVersion) }

    private(set) var status = GPTKStatus()
    private(set) var scan = GPTKScan()
    private(set) var hasLoaded = false
    private(set) var work: Work?
    private(set) var auto = AutoUpdate.Status.off
    private(set) var hasOldScript = false
    /// macOS refused the last change to CrossOver.
    var needsAppManagement = false
    /// The alert's text.
    var problem: String?
    /// Waits for "Quit and Install".
    var quitBefore: GPTKBuild?
    /// Images that wait for "Accept and Import".
    var askLicence: [URL] = []
    var settingsTab = SettingsTab.general
    var language = AppLanguage.atLaunch { didSet { language.apply() } }

    @ObservationIgnored let config: GPTKConfiguration
    @ObservationIgnored let manager: GPTKManager
    @ObservationIgnored let log: LogStore
    /// Both logs, read again as the app and the agent write them.
    @ObservationIgnored let logViewer: LogViewerModel

    static let applesPage = URL(string: "https://developer.apple.com/download/all/?q=Evaluation%20environment%20for%20Windows%20games")!

    init() {
        log = LogStore(fileURL: Store.logURL(auto: false))
        config = Store.configuration(log: log, source: "App")
        manager = GPTKManager(config)
        logViewer = LogViewerModel(file: LogFileSource(files: [
            .init(String(localized: "App"), url: Store.logURL(auto: false)),
            .init(String(localized: "Auto-update"), url: Store.logURL(auto: true)),
        ], parser: LogKitFormat.parser))
    }

    var isBusy: Bool { work != nil }
    var canRestore: Bool { status.original != nil && !status.usesOriginal }
    var library: URL { config.library }

    func isInstalled(_ build: GPTKBuild) -> Bool {
        build.version == status.installed && build.isOriginal == status.usesOriginal
    }

    // MARK: Looking

    /// `askNow`: the person asked, so the site is asked again too.
    func refresh(askNow: Bool = false) async {
        guard work == nil else { return }
        work = .looking
        do { scan = try await manager.refresh() } catch { problem = error.localizedDescription }
        await reload()
        hasLoaded = true
        work = nil
        // Last, with everything usable meanwhile: the site can take a while to answer.
        await manager.checkRelease(now: askNow)
        await reload()
    }

    private func reload() async {
        status = await manager.status()
        if !Store.isOverridden { auto = AutoUpdate.status }
        hasOldScript = OldScript.isActive
    }

    // MARK: Importing

    func chooseImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.diskImage]
        panel.message = String(localized: "Choose Apple’s “Evaluation environment for Windows games” disk image.")
        panel.prompt = String(localized: "Import")
        guard panel.runModal() == .OK, let image = panel.url else { return }
        Task { await importImages([image]) }
    }

    func importImages(_ images: [URL], acceptingLicence: Bool = false) async {
        guard work == nil, !images.isEmpty else { return }
        work = .importing
        defer { work = nil }
        for image in images {
            do {
                try await manager.importImage(image, acceptingLicence: acceptingLicence)
                scan.waitingForLicence.removeAll { $0 == image }
            } catch GPTKError.licenceNotAccepted {
                askLicence.append(image)
            } catch {
                problem = error.localizedDescription
            }
        }
        await reload()
    }

    /// "Accept and Import": the answer is kept for the images that come later.
    func acceptLicence() {
        let images = askLicence
        askLicence = []
        Task { await importImages(images, acceptingLicence: true) }
    }

    // MARK: Changing CrossOver

    func installNewest() {
        guard let update = status.update else { return }
        Task { await install(update) }
    }

    func restoreOriginal() {
        guard let original = status.original else { return }
        Task { await install(original) }
    }

    func install(_ build: GPTKBuild) async {
        guard work == nil else { return }
        work = .changing(build.version)
        defer { work = nil }
        do {
            try await manager.install(build)
            needsAppManagement = false
        } catch GPTKError.crossOverRunning {
            quitBefore = build
        } catch GPTKError.appManagementDenied {
            needsAppManagement = true
        } catch {
            problem = error.localizedDescription
        }
        await reload()
    }

    /// Asks CrossOver to quit, waits until its games are gone too, then installs. Nothing is forced to quit.
    func quitAndInstall(_ build: GPTKBuild) async {
        guard work == nil else { return }
        work = .changing(build.version)
        if let sample = Store.sample {
            sample.running.isOn = false
        } else {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: CrossOver.bundleID) { app.terminate() }
        }
        var closed = false
        for _ in 0..<60 {
            closed = await !config.isCrossOverRunning()
            if closed { break }
            try? await Task.sleep(for: .milliseconds(500))
        }
        work = nil
        if closed { await install(build) } else { problem = GPTKError.crossOverStillRunning.localizedDescription }
    }

    func remove(_ build: GPTKBuild) async {
        do { try await manager.remove(build) } catch { problem = error.localizedDescription }
        await reload()
    }

    // MARK: Auto-update

    func setAuto(_ on: Bool) async {
        if Store.isOverridden { auto = on ? .on : .off; return }
        do {
            if on { try await OldScript.remove() }
            try await AutoUpdate.set(on)
        } catch {
            problem = error.localizedDescription
        }
        await reload()
        // macOS can say no at first and wait for the person's OK in Login Items.
        if on, auto == .off { auto = .needsApproval }
    }

    func setAsksForReleases(_ on: Bool) async {
        do { try await manager.setAsksForReleases(on) } catch { problem = error.localizedDescription }
        await reload()
        if on { await refresh(askNow: true) }
    }

    // MARK: Opening things

    func openApplesPage() { NSWorkspace.shared.open(Self.applesPage) }
    func showLibrary() { NSWorkspace.shared.open(library) }
    func openLoginItems() { SMSettings.openLoginItems() }
    func openAppManagement() { openPrivacy("Privacy_AppBundles") }
    func openFilesAndFolders() { openPrivacy("Privacy_FilesAndFolders") }

    private func openPrivacy(_ page: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(page)") else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: Pretend states, for snapshots

    func pretend(downloadsBlocked: Bool = false, oldScript: Bool = false, noCrossOver: Bool = false) {
        guard Store.isOverridden else { return }
        scan.downloadsBlocked = downloadsBlocked
        hasOldScript = oldScript
        status.hasCrossOver = !noCrossOver
    }
}
