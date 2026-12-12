import SwiftUI

/// A body-fat estimate as list rows (FR-BM-3, section 6.4): the value marked
/// as an estimate with the date each input came from, or which input is
/// missing, or that the profile needs a sex.
struct BodyFatRows: View {
    var estimate: BodyFatEstimate

    @Environment(\.locale) private var locale

    var body: some View {
        switch estimate.result {
        case nil:
            Label {
                Text("Set your sex in Settings to calculate body fat. It chooses the formula.")
            } icon: {
                Image(systemName: "person.crop.circle.badge.questionmark")
            }
        case .percent(let percent):
            LabeledContent {
                Text(verbatim: UnitText.bodyFat(percent, locale: locale))
                    .font(.title3.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Body fat")
                    Text("Estimate, US Navy method")
                        .font(.footnote)
                        .foregroundStyle(.secondaryText)
                }
            }
            .accessibilityElement(children: .combine)
            ForEach(BodyFatInput.allCases.filter { estimate.inputDates[$0] != nil }, id: \.self) { input in
                if let date = estimate.inputDates[input] {
                    LabeledContent {
                        Text(date, format: .dateTime.day().month().year())
                            .foregroundStyle(.secondaryText)
                    } label: {
                        Text("\(Text(input.label)) from")
                    }
                    .font(.subheadline)
                }
            }
        case .missing(let inputs):
            Label {
                Text("Body fat needs \(BodyText.list(inputs, locale: locale)). Add them in a measurement.")
            } icon: {
                Image(systemName: "exclamationmark.circle")
            }
            .foregroundStyle(.warning)
        case .invalid:
            Label {
                Text("These measurements can't give a body-fat value. Check that the waist is larger than the neck.")
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .foregroundStyle(.warning)
        }
    }
}
