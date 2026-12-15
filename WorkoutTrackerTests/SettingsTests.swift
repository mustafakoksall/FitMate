import Foundation
import SwiftData
import Testing
#if os(macOS)
import AppKit
#endif
@testable import WorkoutTracker

/// FR-SE-1 to FR-SE-4, NFR-6, NFR-9 and section 6.5.
struct PreferenceTests {
    @Test func languageComesFromTheFirstSupportedDeviceLanguage() {
        #expect(AppLanguage.preferred(from: ["tr-TR", "en-US"]) == .turkish)
        #expect(AppLanguage.preferred(from: ["de-DE", "en-GB"]) == .english)
        #expect(AppLanguage.preferred(from: ["fr_FR"]) == .english)
        #expect(AppLanguage.preferred(from: []) == .english)
    }

    @Test @MainActor func settingsAreSavedAndReadBack() throws {
        let suite = "test.settings.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let first = AppSettings(defaults: defaults, systemLanguages: ["en-US"])
        #expect(first.units == .metric) // FR-SE-1: metric by default
        #expect(first.language == .english)
        #expect(first.theme == nil)

        first.adoptSystemThemeIfUnset(.dark)
        first.adoptSystemThemeIfUnset(.light) // only the first launch copies the system
        first.units = .imperial
        first.language = .turkish

        let again = AppSettings(defaults: defaults, systemLanguages: ["en-US"])
        #expect(again.units == .imperial)
        #expect(again.language == .turkish)
        #expect(again.theme == .dark)
        // System-drawn text follows from the next launch.
        #expect(defaults.stringArray(forKey: AppSettings.Keys.appleLanguages) == ["tr"])
    }
}

struct HeightTests {
    @Test func feetAndInchesRoundToATenthAndNeverShowTwelveInches() {
        let tall = FeetAndInches(centimetres: 182.88) // exactly 6 ft
        #expect(tall == FeetAndInches(feet: 6, inches: 0))
        let almost = FeetAndInches(centimetres: UnitConversion.inchesToCm(71.96))
        #expect(almost == FeetAndInches(feet: 6, inches: 0))
        let usual = FeetAndInches(centimetres: 178)
        #expect(usual == FeetAndInches(feet: 5, inches: 10.1))
        #expect(abs(FeetAndInches(feet: 5, inches: 10).centimetres - 177.8) < 1e-9)
    }

    @Test func heightIsTypedInCentimetresWithCommaOrDot() {
        #expect(ProfileRules.height(centimetresText: "178,5") == .success(178.5))
        #expect(ProfileRules.height(centimetresText: " 178.5 ") == .success(178.5))
        #expect(ProfileRules.height(centimetresText: "") == .success(nil))
        #expect(ProfileRules.height(centimetresText: "abc") == .failure(.notNumber))
        #expect(ProfileRules.height(centimetresText: "17") == .failure(.outOfRange))
        #expect(ProfileRules.height(centimetresText: "300") == .failure(.outOfRange))
    }

    @Test func heightIsTypedInFeetAndInches() throws {
        let cm = try ProfileRules.height(feetText: "5", inchesText: "10,5").get()
        #expect(abs((cm ?? 0) - 179.07) < 1e-9)
        #expect(ProfileRules.height(feetText: "6", inchesText: "") == .success(182.88))
        #expect(ProfileRules.height(feetText: "", inchesText: "") == .success(nil))
        #expect(ProfileRules.height(feetText: "5", inchesText: "12") == .failure(.notNumber))
        #expect(ProfileRules.height(feetText: "5.5", inchesText: "0") == .failure(.notNumber))
        #expect(ProfileRules.height(feetText: "1", inchesText: "0") == .failure(.outOfRange))
    }
}

/// FR-SE-4: a height change is also a dated height measurement.
@MainActor
struct ProfileStorageTests {
    let context: ModelContext
    let profiles: SwiftDataProfileRepository

    init() throws {
        context = ModelContext(try ModelContainerFactory.make(inMemory: true))
        profiles = SwiftDataProfileRepository(context: context)
    }

    private func heightMeasurements() throws -> [WorkoutTracker.Measurement] {
        try context.fetch(FetchDescriptor<WorkoutTracker.Measurement>(sortBy: [SortDescriptor(\.takenAt)]))
            .filter { $0.heightCm != nil }
    }

    @Test func heightChangeSavesProfileAndADatedMeasurement() throws {
        let day1 = Date(timeIntervalSince1970: 1_800_000_000)
        let day2 = day1.addingTimeInterval(86_400 * 30)
        try profiles.setHeight(cm: 180, at: day1)
        try profiles.setHeight(cm: 181.5, at: day2)

        #expect(try profiles.values().heightCm == 181.5)
        let records = try heightMeasurements()
        #expect(records.map(\.heightCm) == [180, 181.5])
        #expect(records.map(\.takenAt) == [day1, day2])
        // Only the height is in it: weight and circumferences stay empty.
        #expect(records.allSatisfy { $0.weightKg == nil && $0.waistCm == nil })
    }

    @Test func sameHeightOrClearingAddsNoMeasurement() throws {
        try profiles.setHeight(cm: 180, at: .now)
        try profiles.setHeight(cm: 180, at: .now)
        try profiles.setHeight(cm: nil, at: .now)
        #expect(try profiles.values().heightCm == nil)
        #expect(try heightMeasurements().count == 1)
    }

    @Test func invalidHeightIsRefusedAndChangesNothing() throws {
        try profiles.setHeight(cm: 180, at: .now)
        #expect(throws: RepositoryError.invalidHeight) { try profiles.setHeight(cm: 20, at: .now) }
        #expect(throws: RepositoryError.invalidHeight) { try profiles.setHeight(cm: .nan, at: .now) }
        #expect(try profiles.values().heightCm == 180)
        #expect(try heightMeasurements().count == 1)
    }

    @Test func birthDateAndSexAreEditable() throws {
        let birth = Date(timeIntervalSince1970: 631_152_000)
        try profiles.setBirthDate(birth)
        try profiles.setSex(.female)
        try profiles.setSex(.male)
        #expect(try profiles.values() == ProfileValues(heightCm: nil, birthDate: birth, sex: .male))
    }
}

/// NFR-6 and FR-SE-2: text and numbers follow the app's language, not the device's.
struct LocalizedFormattingTests {
    let turkish = Locale(identifier: "tr")
    let english = Locale(identifier: "en")

    @Test func turkishUsesADecimalCommaAndTurkishWords() {
        #expect(UnitText.weight(kg: 60.54, .metric, locale: turkish) == "60,5 kg")
        #expect(UnitText.load(.bodyweight(addedKg: 0, effectiveKg: nil), .metric, locale: turkish) == "VA")
        #expect(UnitText.height(cm: 178.44, .metric, locale: turkish) == "178,4 cm")
        #expect(String(localized: "Last backup", in: turkish) == "Son yedekleme")
    }

    @Test func englishStaysEnglishWhateverTheDeviceLanguage() {
        #expect(UnitText.weight(kg: 60.54, .metric, locale: english) == "60.5 kg")
        #expect(UnitText.load(.bodyweight(addedKg: 0, effectiveKg: nil), .metric, locale: english) == "BW")
        #expect(String(localized: "Last backup", in: english) == "Last backup")
        #expect(String(localized: "\(3) exercises", in: english) == "3 exercises")
    }

    /// Section 6.5: shown rounded to 0.1, stored unrounded.
    @Test func imperialIsConvertedAndRoundedOnlyForDisplay() {
        #expect(UnitText.weight(kg: 60, .imperial, locale: english) == "132.3 lb")
        #expect(UnitText.weightNumber(kg: 60, .imperial, locale: turkish) == "132,3")
        #expect(UnitText.height(cm: 178, .imperial, locale: english) == "5 ft 10.1 in")
    }
}

#if os(macOS)
/// NFR-9: the app's own text colours meet WCAG AA (4.5:1) in both themes,
/// on every background they are drawn on.
@MainActor
struct ContrastTests {
    static let lightBackgrounds: [UInt32] = [0xFFFFFF, 0xF2F2F7, 0xECECEC, 0xE5E5EA]
    static let darkBackgrounds: [UInt32] = [0x000000, 0x1C1C1E, 0x1E1E1E, 0x2C2C2E, 0x323232, 0x3A3A3C]

    @Test(arguments: ["AccentColor", "SecondaryText", "Danger", "Warning"])
    func textColourMeetsAAOnEveryBackground(name: String) throws {
        for (appearance, backgrounds) in [(NSAppearance.Name.aqua, Self.lightBackgrounds), (.darkAqua, Self.darkBackgrounds)] {
            let colour = try Self.luminance(named: name, appearance)
            for background in backgrounds {
                let ratio = Self.ratio(colour, Self.luminance(hex: background))
                #expect(ratio >= 4.5, "\(name) on \(String(background, radix: 16)) in \(appearance.rawValue): \(ratio)")
            }
        }
    }

    /// Calendar markers are graphics, so WCAG 1.4.11 asks 3:1 against every background.
    @Test(arguments: ["MarkerWeight", "MarkerCardio", "MarkerMeasurement"])
    func markerColourMeetsGraphicsContrast(name: String) throws {
        for (appearance, backgrounds) in [(NSAppearance.Name.aqua, Self.lightBackgrounds), (.darkAqua, Self.darkBackgrounds)] {
            let colour = try Self.luminance(named: name, appearance)
            for background in backgrounds {
                let ratio = Self.ratio(colour, Self.luminance(hex: background))
                #expect(ratio >= 3, "\(name) on \(String(background, radix: 16)) in \(appearance.rawValue): \(ratio)")
            }
        }
    }

    /// Labels drawn on filled backgrounds: the prominent button and swipe actions.
    @Test(arguments: [("OnAccent", "AccentColor"), ("White", "DangerFill"), ("White", "NeutralFill")])
    func labelMeetsAAOnItsFill(label: String, fill: String) throws {
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let text = label == "White" ? 1.0 : try Self.luminance(named: label, appearance)
            let ratio = Self.ratio(text, try Self.luminance(named: fill, appearance))
            #expect(ratio >= 4.5, "\(label) on \(fill) in \(appearance.rawValue): \(ratio)")
        }
    }

    /// Body map graphics need 3:1: muscles on the body, the selected muscle on the
    /// body, and the ring around it on the other muscles.
    @Test func bodyMapColoursMeetAA() throws {
        for (appearance, ring) in [(NSAppearance.Name.aqua, 0.0), (.darkAqua, 1.0)] {
            let outline = try Self.luminance(named: "BodyMapOutline", appearance)
            let region = try Self.luminance(named: "BodyMapRegion", appearance)
            let accent = try Self.luminance(named: "AccentColor", appearance)
            #expect(Self.ratio(region, outline) >= 3)
            #expect(Self.ratio(accent, outline) >= 3)
            #expect(Self.ratio(ring, region) >= 3)
        }
    }

    // WCAG 2.x relative luminance and contrast ratio.
    static func ratio(_ a: Double, _ b: Double) -> Double {
        (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    static func channel(_ c: Double) -> Double {
        c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }

    static func luminance(r: Double, g: Double, b: Double) -> Double {
        0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
    }

    static func luminance(hex: UInt32) -> Double {
        luminance(r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255, b: Double(hex & 0xFF) / 255)
    }

    static func luminance(named name: String, _ appearance: NSAppearance.Name) throws -> Double {
        let colour = try #require(NSColor(named: name, bundle: .main), "No colour \(name) in the asset catalog")
        var rgb: NSColor?
        try #require(NSAppearance(named: appearance)).performAsCurrentDrawingAppearance {
            rgb = colour.usingColorSpace(.sRGB)
        }
        let c = try #require(rgb)
        return luminance(r: Double(c.redComponent), g: Double(c.greenComponent), b: Double(c.blueComponent))
    }
}
#endif
