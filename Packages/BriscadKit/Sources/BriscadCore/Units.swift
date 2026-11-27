import Foundation

/// Display units. Storage is always millimetres.
public enum LengthUnit: String, Codable, Sendable, CaseIterable {
    case millimetres = "mm"
    case centimetres = "cm"
    case metres = "m"

    public var millimetresPerUnit: Double {
        switch self {
        case .millimetres: 1
        case .centimetres: 10
        case .metres: 1000
        }
    }
}

public enum LengthFormatter {
    /// Formats a millimetre value for display, e.g. `2 400 mm`, `2,4 m`.
    public static func string(_ mm: Double, unit: LengthUnit = .millimetres, locale: Locale = .current) -> String {
        let value = mm / unit.millimetresPerUnit
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.usesGroupingSeparator = true
        f.maximumFractionDigits = unit == .millimetres ? 1 : 3
        f.minimumFractionDigits = 0
        let number = f.string(from: NSNumber(value: value)) ?? "\(value)"
        return "\(number) \(unit.rawValue)"
    }

    /// Parses user input such as `2400`, `2 400`, `2.4m`, `240 cm`, `2,4 m` into millimetres.
    /// A bare number is interpreted in `defaultUnit`.
    public static func parse(_ text: String, defaultUnit: LengthUnit = .millimetres) -> Double? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        s = s.replacingOccurrences(of: " ", with: "")
        var unit = defaultUnit
        for candidate in LengthUnit.allCases.sorted(by: { $0.rawValue.count > $1.rawValue.count }) {
            if s.hasSuffix(candidate.rawValue) {
                unit = candidate
                s.removeLast(candidate.rawValue.count)
                break
            }
        }
        s = s.replacingOccurrences(of: ",", with: ".")
        guard let value = Double(s) else { return nil }
        return value * unit.millimetresPerUnit
    }
}
