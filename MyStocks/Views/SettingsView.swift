import AppKit
import Observation
import ServiceManagement
import SwiftUI

/// Which tab the Settings window is showing.
enum SettingsTab: String, Hashable {
    case general, data, about
}

/// Lets the panel open Settings on a particular tab.
///
/// The window is built once and reused, so the tab can't be passed in when it opens. It has to be
/// state the window is already watching.
@MainActor
@Observable
final class SettingsSelection {
    var tab: SettingsTab = .general
}

/// The Settings window, opened from the gear menu.
struct SettingsView: View {
    @Environment(SettingsSelection.self) private var selection

    var body: some View {
        @Bindable var current = selection
        TabView(selection: $current.tab) {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
            DataSettings()
                .tabItem { Label("Data", systemImage: "externaldrive") }
                .tag(SettingsTab.data)
            AboutSettings()
                .tabItem { Label("About", systemImage: "info.circle") }
                .tag(SettingsTab.about)
        }
        // A TabView of Forms has no height of its own, so without this the window shrinks to almost nothing.
        .frame(width: 500, height: 470)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @Environment(PortfolioStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @State private var launchAtLogin = false
    @State private var launchNeedsApproval = false
    @State private var launchError: String?

    var body: some View {
        @Bindable var prefs = settings

        Form {
            Section("Menu Bar") {
                Picker("Show", selection: $prefs.menuBarMode) {
                    ForEach(MenuBarMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                if prefs.menuBarMode == .symbol {
                    Picker("Symbol", selection: $prefs.pinnedSymbol) {
                        Text("First in the list").tag("")
                        ForEach(store.holdings) { holding in
                            Text(holding.symbol).tag(holding.symbol)
                        }
                    }
                    Toggle("Show the symbol name", isOn: $prefs.showSymbolInMenuBar)
                }
                if prefs.menuBarMode != .iconOnly {
                    Toggle("Show an up or down arrow before the amount", isOn: $prefs.showTrendIcon)
                    Toggle("Show today's change", isOn: $prefs.showChangeInMenuBar)
                    Toggle("Color the arrow and change green or red", isOn: $prefs.colorMenuBar)
                }
            }

            Section("Prices") {
                Picker("Refresh every", selection: $prefs.refreshInterval) {
                    Text("30 seconds").tag(30.0)
                    Text("1 minute").tag(60.0)
                    Text("2 minutes").tag(120.0)
                    Text("5 minutes").tag(300.0)
                    Text("15 minutes").tag(900.0)
                }
                Picker("Row badge shows", selection: $prefs.pillMode) {
                    ForEach(PillMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
            }

            Section("Startup") {
                Toggle("Launch at login", isOn: Binding(
                    get: { launchAtLogin },
                    set: { setLaunchAtLogin($0) }
                ))
                if launchNeedsApproval {
                    HStack {
                        Text("Allow MyStocks in System Settings to finish turning this on.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button("Open Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let launchError {
                    Label(launchError, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: refreshLoginItem)
        .onChange(of: prefs.refreshInterval) { store.restartTimer() }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        launchError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchError = "Couldn't change the login item: \(error.localizedDescription)"
        }
        refreshLoginItem()
    }

    /// macOS keeps this, not the app, so it's read back after every change and whenever Settings opens.
    private func refreshLoginItem() {
        let status = SMAppService.mainApp.status
        launchAtLogin = status == .enabled || status == .requiresApproval
        launchNeedsApproval = status == .requiresApproval
    }
}

// MARK: - Data

private struct DataSettings: View {
    @Environment(PortfolioStore.self) private var store
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var prefs = settings

        Form {
            Section {
                Toggle("Sync watchlist from the Stocks app", isOn: $prefs.syncStocksWatchlist)
                if prefs.syncStocksWatchlist {
                    Toggle("Show symbols you don't own", isOn: $prefs.showWatchOnly)
                    watchlistStatusRow
                }
            } header: {
                Text("Stocks App")
            } footer: {
                Text("Adds the symbols from your Apple Stocks watchlist (synced through iCloud). Shares, costs and notes stay in MyStocks. Prices always come live from Yahoo Finance.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Portfolio File") {
                if store.isDemo {
                    Label("Demo mode: made-up data. Your portfolio file isn't read or changed.", systemImage: "theatermasks")
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Location") {
                    Text(Paths.display(store.dataFileURL))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .textSelection(.enabled)
                }
                HStack {
                    Button("Open in Editor") { store.openDataFile() }
                    Button("Show in Finder") { store.revealDataFile() }
                }
                if let error = store.dataFileError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: prefs.syncStocksWatchlist) { store.watchlistSyncSettingChanged() }
    }

    @ViewBuilder
    private var watchlistStatusRow: some View {
        switch store.watchlistStatus {
        case .disabled:
            EmptyView()
        case .synced(let count):
            HStack {
                Label("Found \(count) symbols", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Spacer()
                Button("Sync Now") { Task { await store.syncWatchlist() } }
            }
        case .notFound:
            Label("No Stocks data yet. Open the Stocks app once, then come back.", systemImage: "questionmark.circle")
                .foregroundStyle(.secondary)
        case .noPermission:
            VStack(alignment: .leading, spacing: 8) {
                Label("macOS is blocking access to the Stocks data. Turn on Full Disk Access for MyStocks, then quit and reopen it.", systemImage: "lock.fill")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Open Full Disk Access…") { Links.openFullDiskAccessSettings() }
                    Button("Try Again") { Task { await store.syncWatchlist() } }
                }
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        }
    }
}

// MARK: - About

private struct AboutSettings: View {
    var body: some View {
        Form {
            Section {
                HStack {
                    if let icon = NSApp.applicationIconImage {
                        Image(nsImage: icon)
                            .resizable()
                            .frame(width: 64, height: 64)
                            .accessibilityLabel("\(AboutInfo.name) icon")
                    }

                    VStack(alignment: .leading, spacing: 5) {
                        Text(AboutInfo.name)
                            .font(.system(size: 18, weight: .semibold))
                        Text("Version \(AboutInfo.version) (\(AboutInfo.build))")
                            .foregroundStyle(.secondary)
                    }
                }

                Text(AboutInfo.appInfo)

                LabeledContent {
                    AboutLink("Carlos E. Torres", destination: AboutInfo.authorURL)
                } label: {
                    Label("Author", systemImage: "person.circle.fill")
                }
                LabeledContent {
                    AboutLink("Visit website", destination: AboutInfo.appURL)
                } label: {
                    Label("More info", systemImage: "info.circle.fill")
                }
                LabeledContent {
                    AboutLink("Get in touch", destination: AboutInfo.contactURL)
                } label: {
                    Label("Questions, bugs, suggestions?", systemImage: "questionmark.circle.fill")
                }
                LabeledContent {
                    AboutLink("Support the author", destination: AboutInfo.supportURL)
                } label: {
                    Label("Love the app?", systemImage: "heart.fill")
                        .foregroundStyle(.red)
                }
            } footer: {
                VStack(spacing: 4) {
                    Text(AboutInfo.disclaimer)
                    Text("© \(Date.now.formatted(.dateTime.year())) \(AboutInfo.copyrightHolder)")
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            }
        }
        .formStyle(.grouped)
    }
}

/// A link that shows the pointing hand while the pointer is over it.
private struct AboutLink: View {
    let title: String
    let destination: URL

    init(_ title: String, destination: URL) {
        self.title = title
        self.destination = destination
    }

    var body: some View {
        Link(title, destination: destination)
            .onHover { hovering in
                if hovering {
                    NSCursor.pointingHand.push()
                } else {
                    NSCursor.pop()
                }
            }
    }
}
