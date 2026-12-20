import SwiftUI

@main
struct MyStocksApp: App {
    @State private var settings: AppSettings
    @State private var store: PortfolioStore
    @State private var settingsSelection = SettingsSelection()

    init() {
        let settings = AppSettings()
        let store = PortfolioStore(settings: settings)
        store.start()
        _settings = State(initialValue: settings)
        _store = State(initialValue: store)
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView()
                .environment(store)
                .environment(settings)
                .environment(settingsSelection)
        } label: {
            MenuBarLabel(store: store, settings: settings)
        }
        .menuBarExtraStyle(.window)

        // A Settings scene rather than a plain window: only there does a TabView get the standard
        // toolbar style tabs, with icons and a window title that follows the selected tab.
        Settings {
            SettingsView()
                .environment(store)
                .environment(settings)
                .environment(settingsSelection)
        }
    }
}
