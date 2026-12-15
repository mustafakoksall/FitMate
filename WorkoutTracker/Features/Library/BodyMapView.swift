import SwiftUI

/// What the body map shows; kept by the screen around it, so scrolling the map
/// out of view never resets it.
struct BodyMapOptions: Equatable {
    var view: BodyView = .front
    /// The figure picked with the toggle; nil follows the profile (FR-EX-1).
    var chosenSex: Sex?

    func sex(profile: Sex?) -> Sex { chosenSex ?? profile ?? .male }
}

/// The clickable body map (FR-EX-1, FR-EX-2): a front/back switch, a male/female
/// toggle, and the figure. Tapping a muscle selects it; tapping it again clears it.
struct BodyMapView: View {
    @Binding var selection: MuscleRegion?
    @Binding var options: BodyMapOptions

    @Environment(ProfileStore.self) private var profile

    private var sex: Sex { options.sex(profile: profile.values.sex) }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Picker("View", selection: $options.view) {
                    ForEach(BodyView.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                // Only changes the drawing, never the sex stored in the profile.
                Picker("Figure", selection: Binding(get: { sex }, set: { options.chosenSex = $0 })) {
                    ForEach(Sex.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if let figure = BodyMapArtwork.figure(sex: sex, view: options.view) {
                BodyMapFigureView(figure: figure, selection: $selection)
            }
        }
        // A muscle picked in the filter menu may be on the other side: turn the figure.
        .onChange(of: selection, initial: true) {
            if let selection, !selection.views.contains(options.view), let side = selection.views.first {
                options.view = side
            }
        }
    }
}

/// The drawings, each read from its SVG file once.
private enum BodyMapArtwork {
    private static var loaded: [String: BodyMapFigure] = [:]

    static func figure(sex: Sex, view: BodyView) -> BodyMapFigure? {
        let name = BodyMapFigure.resourceName(sex: sex, view: view)
        if let figure = loaded[name] { return figure }
        do {
            let figure = try BodyMapFigure.load(sex: sex, view: view)
            loaded[name] = figure
            return figure
        } catch {
            // The files ship inside the app and are covered by tests.
            assertionFailure("Loading \(name).svg failed: \(error)")
            return nil
        }
    }
}

/// One drawing, with a shape per muscle.
struct BodyMapFigureView: View {
    var figure: BodyMapFigure
    @Binding var selection: MuscleRegion?

    /// A tap this close to a muscle still counts: half of the 44 pt that
    /// NFR-5 asks for, on each side of even the thinnest region.
    private static let reach: Double = 22

    var body: some View {
        ZStack {
            BodyMapShape(path: figure.outline, size: figure.size)
                .fill(.bodyMapOutline)
                .accessibilityHidden(true)
            ForEach(figure.regions, id: \.muscle) { region in
                regionView(region)
            }
        }
        .aspectRatio(figure.size, contentMode: .fit)
        .overlay {
            // One tap handler for all shapes, so it can choose the nearest one.
            GeometryReader { proxy in
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { tap in
                        let scale = proxy.size.width / figure.size.width
                        let point = CGPoint(x: tap.location.x / scale, y: tap.location.y / scale)
                        if let muscle = figure.muscle(at: point, reach: Self.reach / scale) {
                            toggle(muscle)
                        }
                    })
            }
            .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Body map"))
    }

    private func regionView(_ region: BodyMapFigure.Region) -> some View {
        let shape = BodyMapShape(path: region.path, size: figure.size)
        let isSelected = region.muscle == selection
        return shape
            .fill(isSelected ? Color.accent : Color.bodyMapRegion)
            // The ring keeps the selection clear without relying on colour (NFR-9).
            .overlay { if isSelected { shape.stroke(Color.primary, lineWidth: 2) } }
            // VoiceOver: each muscle is a button with its own name and place (NFR-9).
            .contentShape(.accessibility, shape)
            .accessibilityElement()
            .accessibilityLabel(Text(region.muscle.label))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { toggle(region.muscle) }
    }

    private func toggle(_ muscle: MuscleRegion) {
        selection = selection == muscle ? nil : muscle
    }
}

/// Draws a Domain path, scaled from the SVG's size to the view's.
struct BodyMapShape: Shape {
    var path: BodyMapPath
    var size: CGSize

    nonisolated func path(in rect: CGRect) -> Path {
        var result = Path()
        for command in path.commands {
            switch command {
            case .move(let point): result.move(to: point)
            case .line(let point): result.addLine(to: point)
            case .quadCurve(let end, let control): result.addQuadCurve(to: end, control: control)
            case .close: result.closeSubpath()
            }
        }
        return result.applying(
            CGAffineTransform(translationX: rect.minX, y: rect.minY)
                .scaledBy(x: rect.width / size.width, y: rect.height / size.height)
        )
    }
}

#Preview {
    @Previewable @State var selection: MuscleRegion? = .chest
    @Previewable @State var options = BodyMapOptions()
    BodyMapView(selection: $selection, options: $options)
        .frame(height: 480)
        .padding()
        .environment(ProfileStore.preview)
}
