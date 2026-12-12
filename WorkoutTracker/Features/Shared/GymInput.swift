import SwiftUI

// NFR-5: one-handed use at the gym. Number fields open a number keypad on
// iPhone, and buttons get tap targets of at least 44 × 44 points.

enum NumberKeypad {
    /// 0–9 only, for reps, minutes and seconds.
    case whole
    /// 0–9 with a decimal separator, for weights and distances.
    case decimal
}

extension View {
    func numberKeypad(_ keypad: NumberKeypad) -> some View {
        #if os(iOS)
        keyboardType(keypad == .whole ? .numberPad : .decimalPad)
        #else
        self
        #endif
    }

    /// At least 44 × 44 pt, and the whole frame reacts to taps.
    func gymTapTarget() -> some View {
        frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// A number field sized for thumbs: large text, centred, at least 44 pt tall.
struct GymNumberField: View {
    var title: LocalizedStringKey
    @Binding var text: String
    var prompt: String?
    var keypad: NumberKeypad
    var width: CGFloat = 72

    var body: some View {
        // The prompt is the hint (or empty); the field's name is shown beside it.
        // The hint is real information (NFR-5), so it gets readable text, not the pale placeholder grey (NFR-9).
        TextField(title, text: $text, prompt: Text(verbatim: prompt ?? "").foregroundStyle(.secondaryText))
            .labelsHidden()
            .numberKeypad(keypad)
            .multilineTextAlignment(.center)
            .font(.title3.monospacedDigit())
            .textFieldStyle(.roundedBorder)
            .frame(width: width)
            .frame(minHeight: 44)
    }
}
