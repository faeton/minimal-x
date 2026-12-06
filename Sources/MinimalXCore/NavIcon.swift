import Foundation

/// An icon X serves in its own sidebar (one vector shape), read at runtime from the signed-in page so
/// the app can show the same icon without shipping a copy of it.
public struct XNavIcon: Codable, Equatable, Sendable {
    public let viewBox: String
    public let pathData: String
    public let evenOdd: Bool

    public init(viewBox: String, pathData: String, evenOdd: Bool = false) {
        self.viewBox = viewBox
        self.pathData = pathData
        self.evenOdd = evenOdd
    }

    static let maxPathLength = 4000
    private static let pathCharacters = CharacterSet(charactersIn: "MmLlHhVvCcSsQqTtAaZz0123456789.,-+eE \n\t")

    /// Nil for anything that is not a plain single-path icon of sensible size.
    public static func parse(_ body: [String: Any]) -> XNavIcon? {
        guard let viewBox = body["viewBox"] as? String,
              let d = body["d"] as? String,
              (1...maxPathLength).contains(d.count),
              d.unicodeScalars.allSatisfy(pathCharacters.contains),
              d.first.map({ "Mm".contains($0) }) == true else {
            return nil
        }
        let numbers = viewBox.split(whereSeparator: { $0 == " " || $0 == "," }).compactMap { Double($0) }
        guard numbers.count == 4, numbers.allSatisfy(\.isFinite),
              numbers[2] > 0, numbers[3] > 0, numbers[2] <= 1000, numbers[3] <= 1000 else {
            return nil
        }
        let normalized = numbers.map { $0.rounded() == $0 ? String(Int($0)) : String($0) }.joined(separator: " ")
        return XNavIcon(viewBox: normalized, pathData: d, evenOdd: body["fillRule"] as? String == "evenodd")
    }

    /// The icon's width over its height, from its view box.
    public var aspectRatio: Double {
        let numbers = viewBox.split(separator: " ").compactMap { Double($0) }
        guard numbers.count == 4, numbers[3] > 0 else { return 1 }
        return numbers[2] / numbers[3]
    }

    /// A black single-path SVG document of the icon (drawn as a template image by the app).
    public var svgData: Data {
        let rule = evenOdd ? #" fill-rule="evenodd""# : ""
        let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"\(viewBox)\"><path fill=\"black\"\(rule) d=\"\(pathData)\"/></svg>"
        return Data(svg.utf8)
    }
}
