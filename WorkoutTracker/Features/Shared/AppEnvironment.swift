import SwiftUI

extension AppTheme {
    var colorScheme: ColorScheme { self == .dark ? .dark : .light }
}

/// Applies the Settings choices to everything inside a window:
/// - the language, with its dates and decimal separator (FR-SE-2, NFR-6). SwiftUI
///   looks up every `Text("…")` in the String Catalog in this locale, so the
///   app switches language at once, whatever the device's own language is;
/// - the units shown and typed (FR-SE-1);
/// - light or dark (FR-SE-3), with the app's accent colour.
struct AppSettingsEnvironment: ViewModifier {
    @Environment(AppSettings.self) private var settings
    @Environment(\.colorScheme) private var systemScheme

    func body(content: Content) -> some View {
        content
            .environment(\.locale, settings.locale)
            .environment(\.unitSystem, settings.units)
            // The app's accent (AccentColor), tuned for 4.5:1 in both themes
            // (NFR-9), instead of the system blue, which is below that on white.
            .tint(.accent)
            .preferredColorScheme(settings.theme?.colorScheme)
            .onAppear {
                settings.adoptSystemThemeIfUnset(systemScheme == .dark ? .dark : .light)
            }
    }
}

extension View {
    func appliesAppSettings() -> some View {
        modifier(AppSettingsEnvironment())
    }

    /// The filled main button of a screen (see `ProminentButtonStyle`).
    func prominentButton() -> some View {
        buttonStyle(ProminentButtonStyle())
    }
}

/// The app's own filled button. The system's prominent style uses the Mac's
/// accent colour and turns grey in a window in the background, so its label
/// contrast can't be guaranteed. This one always draws `AccentColor` with an
/// `OnAccent` label: at least 4.5:1 in both themes (NFR-9).
struct ProminentButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.semibold)
            .foregroundStyle(Color.onAccent)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color.accent, in: .capsule)
            .opacity(configuration.isPressed ? 0.8 : 1)
            // Disabled buttons are dimmed; WCAG does not ask contrast of them.
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(.capsule)
    }
}

extension String {
    /// Text from the String Catalog in the app's language, for text built in
    /// code (a plain `String(localized:)` would follow the device's language).
    init(localized resource: LocalizedStringResource, in locale: Locale) {
        var resource = resource
        resource.locale = locale
        self.init(localized: resource)
    }
}

/// A section title in `SecondaryText`. The system's grey for section headers is
/// about 3.2:1 on the light grouped background, below WCAG AA (NFR-9).
struct SectionHeader: View {
    var title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title).foregroundStyle(.secondaryText)
    }
}

extension Section where Parent == SectionHeader, Content: View, Footer == EmptyView {
    /// `Section("Title") { … }` with an AA-contrast title.
    init(titled title: LocalizedStringKey, @ViewBuilder content: () -> Content) {
        self.init(content: content, header: { SectionHeader(title) })
    }
}
