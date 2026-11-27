import Foundation

/// One rule from a rule set. Rules are data: the expression language in `Expr` keeps
/// the catalog editable without recompiling.
public struct Rule: Codable, Sendable, Equatable, Identifiable {
    public enum Subject: String, Codable, Sendable { case room, opening, wall, stair, model, railing, cabinet, kitchen }
    public enum Severity: String, Codable, Sendable, Comparable {
        case krav, preakseptert, anbefaling, info
        var rank: Int { switch self { case .krav: 3; case .preakseptert: 2; case .anbefaling: 1; case .info: 0 } }
        public static func < (a: Severity, b: Severity) -> Bool { a.rank < b.rank }
        public var title: String {
            switch self {
            case .krav: "Krav"
            case .preakseptert: "Preakseptert ytelse"
            case .anbefaling: "Anbefaling"
            case .info: "Informasjon"
            }
        }
    }

    public var id: String
    /// Paragraph reference, e.g. "TEK17 § 12-14 (2)".
    public var source: String
    public var subject: Subject
    public var title: String
    /// Expression deciding whether the rule applies to the subject. Empty means always.
    public var when: String?
    /// Expression that must be true for the subject to pass.
    public var check: String
    public var severity: Severity
    /// Message template with `{fact}` placeholders, shown when the check fails (or always for info).
    public var message: String
    public var reference: String?
    /// True while the numbers have not been verified against the current DiBK text.
    public var verify: Bool?
}

public struct RuleSet: Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var version: String
    /// Date the regulation version took effect (ISO), shown with the set.
    public var validFrom: String?
    public var rules: [Rule]

    /// Ids of the rule sets bundled with the app, newest first.
    public static var available: [RuleSet] {
        let urls = Bundle.module.urls(forResourcesWithExtension: "json", subdirectory: "Rules") ?? []
        return urls.compactMap { try? JSONDecoder().decode(RuleSet.self, from: Data(contentsOf: $0)) }
            .sorted { ($0.validFrom ?? "") > ($1.validFrom ?? "") }
    }

    /// Loads a bundled rule set (`Rules/<id>.json`).
    public static func bundled(_ id: String = "tek17") throws -> RuleSet {
        guard let url = Bundle.module.url(forResource: id, withExtension: "json", subdirectory: "Rules") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(RuleSet.self, from: Data(contentsOf: url))
    }
}

public struct RuleResult: Sendable, Equatable, Identifiable {
    public enum Status: Sendable, Equatable { case pass, fail, info, error }
    public var id: String { "\(rule.id)/\(subjectID)" }
    public var rule: Rule
    public var subjectID: String
    public var subjectName: String
    public var status: Status
    public var message: String
    /// World point to pin a badge on in the viewport.
    public var anchor: SIMD3<Double>? = nil
    /// Floor level the subject stands on (world z), for jumping to the right storey.
    public var floorZ: Double? = nil

    public var isProblem: Bool { status == .fail }
}

public enum RuleEngine {
    /// Evaluates every rule against every subject's facts.
    public static func evaluate(_ set: RuleSet, subjects: [RuleSubject]) -> [RuleResult] {
        var out: [RuleResult] = []
        for rule in set.rules {
            let whenExpr = try? rule.when.map(Expr.parse)
            let checkExpr = try? Expr.parse(rule.check)
            for subject in subjects where subject.kind == rule.subject {
                if let w = whenExpr {
                    guard (try? w.evaluate(subject.facts))?.asBool ?? false else { continue }
                }
                let status: RuleResult.Status
                var message = render(rule.message, subject.facts)
                if rule.severity == .info {
                    status = .info
                } else if let c = checkExpr {
                    do {
                        status = try c.evaluate(subject.facts).asBool ? .pass : .fail
                    } catch {
                        status = .error
                        message = "\(error)"
                    }
                } else {
                    status = .error
                    message = "Ugyldig regeluttrykk"
                }
                out.append(RuleResult(rule: rule, subjectID: subject.id, subjectName: subject.name, status: status, message: message, anchor: subject.anchor, floorZ: subject.floorZ))
            }
        }
        return out.sorted { a, b in
            if a.status == .fail && b.status != .fail { return true }
            if a.status != .fail && b.status == .fail { return false }
            if a.rule.severity != b.rule.severity { return a.rule.severity > b.rule.severity }
            return a.subjectName < b.subjectName
        }
    }

    /// Replaces `{fact}` with the fact's value; `{fact:m2}` etc. are formatted.
    public static func render(_ template: String, _ facts: Facts) -> String {
        var out = ""
        var rest = Substring(template)
        while let open = rest.firstIndex(of: "{") {
            out += rest[..<open]
            rest = rest[rest.index(after: open)...]
            guard let close = rest.firstIndex(of: "}") else { break }
            let key = String(rest[..<close])
            rest = rest[rest.index(after: close)...]
            let parts = key.split(separator: ":").map(String.init)
            let name = parts[0]
            let format = parts.count > 1 ? parts[1] : ""
            if let v = facts[name] {
                switch (format, v) {
                case ("pct", .number(let d)): out += String(format: "%.0f %%", d * 100)
                case ("m", .number(let d)): out += String(format: "%.2f m", d)
                case ("m2", .number(let d)): out += String(format: "%.2f m²", d)
                case ("mm", .number(let d)): out += String(format: "%.0f mm", d)
                default: out += v.description
                }
            } else {
                out += "?"
            }
        }
        out += rest
        return out
    }
}

/// Something a rule can be evaluated against.
public struct RuleSubject: Sendable, Equatable {
    public var kind: Rule.Subject
    public var id: String
    public var name: String
    public var facts: Facts
    public var anchor: SIMD3<Double>?
    public var floorZ: Double?

    public init(kind: Rule.Subject, id: String, name: String, facts: Facts, anchor: SIMD3<Double>? = nil, floorZ: Double? = nil) {
        self.floorZ = floorZ
        self.kind = kind
        self.id = id
        self.name = name
        self.facts = facts
        self.anchor = anchor
    }
}
