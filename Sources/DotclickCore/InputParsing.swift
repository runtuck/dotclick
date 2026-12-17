import Foundation

/// A problem with what the user typed into one of the panel's boxes.
public struct InputError: Error, Equatable {
    public enum Kind: Equatable {
        case notANumber
        case notAWholeNumber
        case tooLong(maxSeconds: Double)
        case tooMany(max: Int)
    }

    public let kind: Kind
    /// Human name of the box, e.g. "Interval S" or "Clicks".
    public let field: String
    /// Index of the offending box inside its group (H=0, M=1, S=2, ms=3), when it is one box.
    public let index: Int?

    public init(_ kind: Kind, field: String, index: Int? = nil) {
        self.kind = kind
        self.field = field
        self.index = index
    }

    public var message: String {
        switch kind {
        case .notANumber:
            return "\(field): enter a number, like 1.5"
        case .notAWholeNumber:
            return "\(field): enter a whole number, like 1000"
        case .tooLong(let max):
            return "\(field): \(Duration.describe(max)) at most"
        case .tooMany(let max):
            return "\(field): \(Count.format(max)) at most"
        }
    }
}

/// Plain non-negative numbers as people type them: "100", "1.5", "1,5", "1,000", "1 000".
/// Rejects anything Swift's Double() would also accept but a person never means:
/// "inf", "nan", "1e300", "0x10", "-1", "+1".
public enum NumberText {
    private static let groupingSpaces: Set<Character> = [" ", "\u{00A0}", "\u{202F}", "'", "_"]

    /// Parses a decimal number. Blank is nil (the caller decides what blank means).
    public static func decimal(_ raw: String) -> Double? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s.removeAll { groupingSpaces.contains($0) }
        guard !s.isEmpty else { return nil }
        if isGrouped(s, separator: ",", allowFraction: true) {
            s.removeAll { $0 == "," }          // 1,000 or 1,000.5
        } else if s.filter({ $0 == "," }).count == 1 && !s.contains(".") {
            s = s.replacingOccurrences(of: ",", with: ".") // European decimal: 1,5
        }
        guard isPlainDecimal(s), let v = Double(s), v.isFinite, v >= 0 else { return nil }
        return v
    }

    /// Parses a whole number. Accepts "1,000", "1.000" and "1 000" as one thousand.
    public static func whole(_ raw: String) -> Int? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s.removeAll { groupingSpaces.contains($0) }
        guard !s.isEmpty else { return nil }
        if isGrouped(s, separator: ",", allowFraction: false) || isGrouped(s, separator: ".", allowFraction: false) {
            s.removeAll { $0 == "," || $0 == "." }
        }
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && $0.isNumber }), s.count <= 15 else { return nil }
        return Int(s)
    }

    // "1,000" / "12,345,678" (optionally followed by ".5" when fractions are allowed).
    private static func isGrouped(_ s: String, separator: Character, allowFraction: Bool) -> Bool {
        var body = Substring(s)
        if allowFraction, let dot = s.firstIndex(of: ".") {
            let frac = s[s.index(after: dot)...]
            guard frac.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
            body = s[..<dot]
        }
        let parts = body.split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count >= 2,
              let first = parts.first, (1...3).contains(first.count) else { return false }
        return parts.allSatisfy { $0.allSatisfy { $0.isASCII && $0.isNumber } }
            && parts.dropFirst().allSatisfy { $0.count == 3 }
    }

    private static func isPlainDecimal(_ s: String) -> Bool {
        var seenDot = false, digits = 0
        for c in s {
            if c == "." {
                if seenDot { return false }
                seenDot = true
            } else if c.isASCII && c.isNumber {
                digits += 1
            } else {
                return false
            }
        }
        return digits > 0 && digits <= 15
    }
}

/// The H / M / S / ms boxes.
public enum Duration {
    public static let unitNames = ["H", "M", "S", "ms"]
    public static let unitSeconds: [Double] = [3600, 60, 1, 0.001]
    /// Longest interval or delay accepted: one day.
    public static let maxSeconds: Double = 24 * 3600
    /// Clicks never come faster than this, whatever the interval says.
    public static let minInterval: Double = 0.01

    /// Total seconds from the four boxes. Blank boxes count as 0.
    /// `name` is used in error messages ("Interval", "Delay", "Dot 2").
    public static func parse(_ boxes: [String], name: String) -> Result<Double, InputError> {
        precondition(boxes.count == unitSeconds.count, "expected H, M, S and ms")
        var total = 0.0
        for (i, text) in boxes.enumerated() {
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let field = "\(name) \(unitNames[i])"
            guard let v = NumberText.decimal(text) else {
                return .failure(InputError(.notANumber, field: field, index: i))
            }
            total += v * unitSeconds[i]
            if total > maxSeconds {
                return .failure(InputError(.tooLong(maxSeconds: maxSeconds), field: name, index: i))
            }
        }
        return .success(total)
    }

    /// "1 day", "2 h", "90 s": for error messages.
    public static func describe(_ seconds: Double) -> String {
        if seconds >= 86400, seconds.truncatingRemainder(dividingBy: 86400) == 0 {
            let d = Int(seconds / 86400)
            return d == 1 ? "1 day" : "\(d) days"
        }
        if seconds >= 3600 { return "\(Int(seconds / 3600)) h" }
        return "\(Int(seconds)) s"
    }

    /// Countdown text: "5s", "1:05", "1:00:05". Safe for any input.
    public static func formatRemaining(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0s" }
        let s = Int(min(seconds, 10 * maxSeconds).rounded(.up))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, sec) }
        if m > 0 { return String(format: "%d:%02d", m, sec) }
        return "\(sec)s"
    }
}

/// The Clicks box: how many clicks before stopping. 0 or blank means until stopped.
public enum Count {
    public static let max = 1_000_000_000

    public static func parse(_ text: String) -> Result<Int, InputError> {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .success(0) }
        guard let n = NumberText.whole(text) else {
            return .failure(InputError(.notAWholeNumber, field: "Clicks"))
        }
        guard n <= max else { return .failure(InputError(.tooMany(max: max), field: "Clicks")) }
        return .success(n)
    }

    /// 1000000000 -> "1,000,000,000", independent of the user's locale.
    public static func format(_ n: Int) -> String {
        let digits = String(n)
        var out = ""
        for (i, c) in digits.enumerated() {
            if i > 0 && (digits.count - i) % 3 == 0 { out.append(",") }
            out.append(c)
        }
        return out
    }
}
