import Foundation

// Domain layer: pure Swift. The body map drawings (FR-EX-1, D-3), read from the
// SVG files in Resources/BodyMap/, and the rule for which muscle a tap means.
// Features/ turns the paths into SwiftUI shapes.

/// One closed outline, or several: left and right biceps are one path.
nonisolated struct BodyMapPath: Equatable, Sendable {
    enum Command: Equatable, Sendable {
        case move(CGPoint)
        case line(CGPoint)
        case quadCurve(to: CGPoint, control: CGPoint)
        case close
    }

    enum ParseError: Error, Equatable {
        case unsupportedCommand(String)
        case wrongNumberCount
    }

    let commands: [Command]
    /// The same outlines as many short straight lines, for hit testing.
    let polygons: [[CGPoint]]

    /// Reads an SVG path's `d` text. Our own artwork only uses the absolute
    /// commands M (move), L (line), Q (quadratic curve) and Z (close).
    init(svg: String) throws {
        var commands: [Command] = []
        var rest = Substring(svg)
        while let letter = rest.first {
            rest = rest.dropFirst()
            if letter.isWhitespace { continue }
            let arguments = rest.prefix { !$0.isLetter }
            rest = rest.dropFirst(arguments.count)
            let numbers = arguments.split { $0 == " " || $0 == "," || $0.isNewline }.compactMap { Double($0) }
            switch (letter, numbers.count) {
            case ("M", 2):
                commands.append(.move(CGPoint(x: numbers[0], y: numbers[1])))
            case ("L", 2):
                commands.append(.line(CGPoint(x: numbers[0], y: numbers[1])))
            case ("Q", 4):
                commands.append(.quadCurve(to: CGPoint(x: numbers[2], y: numbers[3]),
                                           control: CGPoint(x: numbers[0], y: numbers[1])))
            case ("Z", 0):
                commands.append(.close)
            case ("M", _), ("L", _), ("Q", _), ("Z", _):
                throw ParseError.wrongNumberCount
            default:
                throw ParseError.unsupportedCommand(String(letter))
            }
        }
        self.commands = commands
        polygons = Self.flatten(commands)
    }

    private static func flatten(_ commands: [Command], stepsPerCurve: Int = 8) -> [[CGPoint]] {
        var polygons: [[CGPoint]] = []
        var current: [CGPoint] = []
        for command in commands {
            switch command {
            case .move(let point):
                current = [point]
            case .line(let point):
                current.append(point)
            case .quadCurve(let end, let control):
                let start = current.last ?? control
                for step in 1...stepsPerCurve {
                    let t = Double(step) / Double(stepsPerCurve)
                    let a = (1 - t) * (1 - t), b = 2 * t * (1 - t), c = t * t
                    current.append(CGPoint(x: a * start.x + b * control.x + c * end.x,
                                           y: a * start.y + b * control.y + c * end.y))
                }
            case .close:
                polygons.append(current)
                current = []
            }
        }
        return polygons
    }

    /// How far `point` is from this shape: 0 when it is inside.
    func distance(to point: CGPoint) -> Double {
        polygons.map { Self.distance(from: point, to: $0) }.min() ?? .infinity
    }

    private static func distance(from point: CGPoint, to polygon: [CGPoint]) -> Double {
        var isInside = false
        var nearest = Double.infinity
        var start = polygon.last ?? point
        for end in polygon {
            // Even-odd rule: count the edges crossed by a line going right from the point.
            if (start.y > point.y) != (end.y > point.y),
               point.x < (end.x - start.x) * (point.y - start.y) / (end.y - start.y) + start.x {
                isInside.toggle()
            }
            let dx = end.x - start.x, dy = end.y - start.y
            let lengthSquared = dx * dx + dy * dy
            let along = lengthSquared == 0
                ? 0 : max(0, min(1, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
            nearest = min(nearest, hypot(point.x - start.x - along * dx, point.y - start.y - along * dy))
            start = end
        }
        return isInside ? 0 : nearest
    }
}

/// One of the four drawings, in the SVG's own coordinates.
nonisolated struct BodyMapFigure: Equatable, Sendable {
    struct Region: Equatable, Sendable {
        var muscle: MuscleRegion
        var path: BodyMapPath
    }

    enum LoadError: Error, Equatable {
        case notAnSVG
        case unknownRegion(String)
        case missingOutline
    }

    /// The SVG's width and height (its viewBox).
    var size: CGSize
    /// The neutral body shape behind the muscles.
    var outline: BodyMapPath
    var regions: [Region]

    /// The muscle a tap at `point` means: the one under it or, so that thin
    /// regions such as forearms are easy to hit, the nearest one within `reach`.
    func muscle(at point: CGPoint, reach: Double) -> MuscleRegion? {
        let nearest = regions
            .map { (muscle: $0.muscle, distance: $0.path.distance(to: point)) }
            .min { $0.distance < $1.distance }
        guard let nearest, nearest.distance <= reach else { return nil }
        return nearest.muscle
    }
}

// MARK: - Loading

nonisolated extension BodyMapFigure {
    static func resourceName(sex: Sex, view: BodyView) -> String {
        "\(sex.rawValue)-\(view.rawValue)"
    }

    static func load(sex: Sex, view: BodyView, from bundle: Bundle = .main) throws -> BodyMapFigure {
        let name = resourceName(sex: sex, view: view)
        guard let url = bundle.url(forResource: name, withExtension: "svg")
            ?? bundle.url(forResource: name, withExtension: "svg", subdirectory: "Resources/BodyMap")
        else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try BodyMapFigure(svg: Data(contentsOf: url))
    }

    /// Reads one drawing. Every path's id must be a `MuscleRegion` or "outline".
    init(svg data: Data) throws {
        let reader = SVGReader()
        let parser = XMLParser(data: data)
        parser.delegate = reader
        guard parser.parse(), let size = reader.size else { throw LoadError.notAnSVG }

        var outline: BodyMapPath?
        var regions: [Region] = []
        for (id, d) in reader.paths {
            let path = try BodyMapPath(svg: d)
            if id == "outline" {
                outline = path
            } else if let muscle = MuscleRegion(rawValue: id) {
                regions.append(Region(muscle: muscle, path: path))
            } else {
                throw LoadError.unknownRegion(id)
            }
        }
        guard let outline else { throw LoadError.missingOutline }
        self.init(size: size, outline: outline, regions: regions)
    }
}

/// Collects the viewBox and the paths while Foundation's XML parser walks the file.
private nonisolated final class SVGReader: NSObject, XMLParserDelegate {
    var size: CGSize?
    var paths: [(id: String, d: String)] = []

    func parser(
        _ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
        qualifiedName: String?, attributes: [String: String]
    ) {
        switch element {
        case "svg":
            let box = (attributes["viewBox"] ?? "").split(separator: " ").compactMap { Double($0) }
            if box.count == 4 { size = CGSize(width: box[2], height: box[3]) }
        case "path":
            paths.append((attributes["id"] ?? "", attributes["d"] ?? ""))
        default:
            break
        }
    }
}
