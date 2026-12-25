import AppShellUpdates
import GPTKKit
import SwiftUI

/// The Settings window (Command-Comma): one tab per topic, each a grouped Form that sizes to its content.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .appearance: AppearanceSettings()
            case .updates: UpdatesSection()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
    }
}

/// The Settings tabs. Snapshot mode walks through every case.
enum SettingsTab: String, CaseIterable, Identifiable {
    case general, appearance, updates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .appearance: String(localized: "Appearance")
        case .updates: String(localized: "Updates")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .updates: "arrow.triangle.2.circlepath"
        }
    }
}

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section("Language") { LanguagePicker(selection: $model.language) }
        Section("Versions") {
            Toggle(isOn: Binding(get: { model.status.asksForReleases }, set: { on in Task { await model.setAsksForReleases(on) } })) {
                Text("Check for new GPTK versions")
                Text("Asks \(GPTKReleases.site) once a day which version is the newest. Downloads always come from Apple.")
            }
            LabeledContent {
                Button("Show in Finder") { model.showLibrary() }
            } label: {
                Text("Versions folder")
                Text(verbatim: (model.library.path as NSString).abbreviatingWithTildeInPath)
            }
        }
    }
}
