import SwiftUI

@main struct MyApp: App {
    @State private var model: AppModel

    init() {
        do {
            // Opened once at launch; the first launch also loads the built-in exercises.
            let database = try AppDatabase.personal()
            _model = State(initialValue: AppModel(personal: database, settings: AppSettings()))
        } catch {
            fatalError("Could not open the database: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                #if DEBUG
                .sampleDataBanner(isShown: model.isShowingSampleData)
                #endif
                // Another database starts every screen afresh.
                .id(model.stores.id)
                .environment(model.stores)
                .environment(model)
                .appliesAppSettings()
                .environment(model.settings)
                // Built-in exercise names follow the language (FR-SE-2).
                .onChange(of: model.settings.language) {
                    model.stores.exercises.setLocale(model.settings.locale)
                }
        }

        #if os(macOS)
        // The standard Mac Settings window (⌘,).
        Settings {
            SettingsView()
                // Redraw the window title in a newly chosen language, and the
                // profile and backup rows for another database.
                .id(SettingsID(language: model.settings.language, stores: model.stores.id))
                .environment(model.stores)
                .environment(model)
                .appliesAppSettings()
                .environment(model.settings)
        }
        #endif
    }
}

#if os(macOS)
private struct SettingsID: Hashable {
    var language: AppLanguage
    var stores: AppStores.ID
}
#endif
