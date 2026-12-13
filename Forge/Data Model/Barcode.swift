import Foundation

/// A product barcode (GTIN): EAN-13, UPC-A, UPC-E or EAN-8, as the camera
/// reads it or as typed. Kept as its 14-digit key (the GTIN zero-padded to 14
/// digits), so "064200116459" (UPC-A), "0064200116459" (EAN-13) and an
/// 8-digit UPC-E that expands to it are the same product. Open Food Facts'
/// codes in the bundled list are keyed the same way.
enum Barcode {

    enum Symbology {
        case ean13, ean8, upce
        /// Typed: the digits alone don't say whether 8 digits are EAN-8 or UPC-E.
        case unknown
    }

    /// Digits only ("0 64200 11645 9" → "064200116459").
    static func digits(_ text: String) -> String {
        String(text.unicodeScalars.filter { CharacterSet.decimalDigits.contains($0) && $0.isASCII }.map(Character.init))
    }

    /// The last digit checks the rest (GS1: weights 3 and 1 from the right).
    static func hasValidCheckDigit(_ digits: String) -> Bool {
        let values = digits.compactMap(\.wholeNumberValue)
        guard values.count >= 8, values.count == digits.count, let check = values.last else { return false }
        return checkDigit(for: Array(values.dropLast())) == check
    }

    static func checkDigit(for body: [Int]) -> Int {
        var sum = 0
        for (i, value) in body.reversed().enumerated() {
            sum += value * (i % 2 == 0 ? 3 : 1)
        }
        return (10 - sum % 10) % 10
    }

    /// UPC-E → its UPC-A (12 digits). Takes 8 digits (number system, six
    /// digits, check), 7 (no check) or 6 (number system 0, no check). Nil
    /// when the number system isn't 0 or 1, or a given check digit is wrong.
    static func expandUPCE(_ code: String) -> String? {
        var d = code.compactMap(\.wholeNumberValue)
        guard d.count == code.count else { return nil }
        if d.count == 6 { d.insert(0, at: 0) }
        guard d.count == 7 || d.count == 8, d[0] == 0 || d[0] == 1 else { return nil }
        let n = d[0]
        let (d1, d2, d3, d4, d5, d6) = (d[1], d[2], d[3], d[4], d[5], d[6])
        let body: [Int]
        switch d6 {
        case 0, 1, 2: body = [n, d1, d2, d6, 0, 0, 0, 0, d3, d4, d5]
        case 3: body = [n, d1, d2, d3, 0, 0, 0, 0, 0, d4, d5]
        case 4: body = [n, d1, d2, d3, d4, 0, 0, 0, 0, 0, d5]
        default: body = [n, d1, d2, d3, d4, d5, 0, 0, 0, 0, d6]
        }
        let check = checkDigit(for: body)
        if d.count == 8, d[7] != check { return nil }
        return (body + [check]).map(String.init).joined()
    }

    /// A GTIN zero-padded to 14 digits; nil for anything that isn't 8–14 digits.
    static func key(_ digits: String) -> String? {
        guard (8...14).contains(digits.count), digits.allSatisfy(\.isASCII), Int(digits) != nil,
              digits.contains(where: { $0 != "0" }) else { return nil }
        return String(repeating: "0", count: 14 - digits.count) + digits
    }

    /// The keys a read barcode can stand for, likeliest first. A UPC-E is
    /// looked up as the UPC-A it expands to, then as its own 8 digits (some
    /// products are listed that way); typed 8 digits try EAN-8 and UPC-E.
    static func keys(for payload: String, symbology: Symbology) -> [String] {
        let digits = digits(payload)
        var keys: [String] = []
        func add(_ code: String?) {
            if let code, let key = key(code), !keys.contains(key) { keys.append(key) }
        }
        switch symbology {
        case .upce:
            add(expandUPCE(digits))
            if digits.count == 8 { add(digits) }
        case .unknown where digits.count <= 8:
            if digits.count == 8, hasValidCheckDigit(digits) { add(digits) }
            add(expandUPCE(digits))
        default:
            add(digits)
        }
        return keys
    }

    /// Why typed digits can't be a barcode, or nil when they can.
    static func problem(withTyped payload: String) -> String? {
        let digits = digits(payload)
        guard !digits.isEmpty else { return "Type the numbers under the bars." }
        guard [8, 12, 13, 14].contains(digits.count) || (6...7).contains(digits.count) else {
            return "A barcode has 8, 12 or 13 digits; this has \(digits.count)."
        }
        if digits.count < 8 { return expandUPCE(digits) == nil ? "That isn\u{2019}t a barcode." : nil }
        if hasValidCheckDigit(digits) || (digits.count == 8 && expandUPCE(digits) != nil) { return nil }
        return "The last digit doesn\u{2019}t check out: look at the numbers again."
    }

    /// For display: the 14-digit key as printed on a package (12 digits for
    /// a UPC-A, 13 for an EAN-13, 8 for an EAN-8).
    static func display(_ key: String) -> String {
        var shown = Substring(key)
        while shown.count > 12, shown.first == "0" { shown = shown.dropFirst() }
        if shown.count == 12, shown.hasPrefix("0000") { return String(shown.dropFirst(4)) }
        return String(shown)
    }
}
