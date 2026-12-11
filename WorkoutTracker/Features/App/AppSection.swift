import Foundation

/// The app's top-level sections: tabs on iPhone, sidebar rows on Mac.
enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case workout, calendar, library, body, stats

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .workout: "Workout"
        case .calendar: "Calendar"
        case .library: "Library"
        case .body: "Body"
        case .stats: "Stats"
        }
    }

    var systemImage: String {
        switch self {
        case .workout: "figure.strengthtraining.traditional"
        case .calendar: "calendar"
        case .library: "books.vertical"
        case .body: "figure.arms.open"
        case .stats: "chart.xyaxis.line"
        }
    }
}
