import Foundation

/// A D3DMetal version as Apple writes it: "3.0", "4.0b3". A beta comes before its final release.
public struct GPTKVersion: Hashable, Comparable, Sendable, Codable, CustomStringConvertible {
    /// As written in the framework, and the name of its folder in the library.
    public let text: String
    private let numbers: [Int]
    private let beta: Int?

    public init?(_ text: String) {
        let parts = text.lowercased().split(separator: "b", maxSplits: 1, omittingEmptySubsequences: false)
        guard let first = parts.first else { return nil }
        let pieces = first.split(separator: ".", omittingEmptySubsequences: false)
        var numbers = pieces.compactMap { Int($0) }
        guard !numbers.isEmpty, numbers.count == pieces.count, numbers.allSatisfy({ $0 >= 0 }) else { return nil }
        while numbers.count > 1, numbers.last == 0 { numbers.removeLast() }
        if parts.count == 2 {
            guard let beta = Int(parts[1]), beta >= 0 else { return nil }
            self.beta = beta
        } else {
            beta = nil
        }
        self.text = text
        self.numbers = numbers
    }

    /// From words for people: "4.0 beta 3", "4.0".
    public init?(title: String) {
        self.init(title.lowercased().replacing(/\s*beta\s*/, with: "b"))
    }

    /// "4.0 beta 3", for people.
    public var title: String {
        guard let beta, let base = text.lowercased().split(separator: "b").first else { return text }
        return "\(base) beta \(beta)"
    }

    public var description: String { text }

    public static func == (a: Self, b: Self) -> Bool { a.numbers == b.numbers && a.beta == b.beta }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(numbers)
        hasher.combine(beta)
    }

    public static func < (a: Self, b: Self) -> Bool {
        for index in 0..<max(a.numbers.count, b.numbers.count) {
            let left = index < a.numbers.count ? a.numbers[index] : 0
            let right = index < b.numbers.count ? b.numbers[index] : 0
            if left != right { return left < right }
        }
        return (a.beta ?? .max) < (b.beta ?? .max)
    }

    public init(from decoder: any Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let version = GPTKVersion(text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "not a version: \(text)"))
        }
        self = version
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(text)
    }
}
