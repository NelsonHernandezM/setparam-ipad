import Foundation

public enum OtoEncoding: Equatable { case utf8, utf8BOM, shiftJIS }

/// Una entrada `wav=alias,S,C,E,P,O` (valores en ms, como en oto.ini).
public struct OtoEntry: Equatable {
    public var wav: String
    public var alias: String
    public var u: Params
    fileprivate var originalLine: String?
    fileprivate var originalKey: String?

    public init(wav: String, alias: String, u: Params) {
        self.wav = wav; self.alias = alias; self.u = u
    }

    fileprivate var canonicalLine: String {
        let nums = [u.S, u.C, u.E, u.P, u.O].map { OtoFile.formatNumber($0) }
        return "\(wav)=\(alias),\(nums.joined(separator: ","))"
    }
}

public enum OtoLine: Equatable {
    case entry(OtoEntry)
    case raw(String)   // comentarios, líneas vacías o con formato no reconocido: se conservan tal cual
}

public struct OtoFile: Equatable {
    public var lines: [OtoLine]
    public var sourceEncoding: OtoEncoding
    fileprivate var eol: String
    fileprivate var endsWithNewline: Bool

    public init(lines: [OtoLine] = [], sourceEncoding: OtoEncoding = .utf8) {
        self.lines = lines; self.sourceEncoding = sourceEncoding
        self.eol = "\r\n"; self.endsWithNewline = true
    }

    public var entries: [OtoEntry] {
        lines.compactMap { if case .entry(let e) = $0 { return e } else { return nil } }
    }

    // MARK: lectura

    static var cp932: String.Encoding {
        String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.dosJapanese.rawValue)))
    }

    public static func decode(_ data: Data) -> (String, OtoEncoding) {
        var d = data
        if d.count >= 3, d[d.startIndex] == 0xEF, d[d.startIndex + 1] == 0xBB, d[d.startIndex + 2] == 0xBF {
            d = d.subdata(in: (d.startIndex + 3)..<d.endIndex)
            if let s = String(data: d, encoding: .utf8) { return (s, .utf8BOM) }
        }
        if let s = String(data: d, encoding: .utf8) { return (s, .utf8) }
        if let s = String(data: d, encoding: cp932) { return (s, .shiftJIS) }
        if let s = String(data: d, encoding: .shiftJIS) { return (s, .shiftJIS) }
        return (String(decoding: d, as: UTF8.self), .utf8)
    }

    public static func parse(_ data: Data) -> OtoFile {
        let (text, enc) = decode(data)
        return parse(text: text, encoding: enc)
    }

    public static func parse(text: String, encoding: OtoEncoding = .utf8) -> OtoFile {
        var f = OtoFile(sourceEncoding: encoding)
        f.eol = text.contains("\r\n") ? "\r\n" : "\n"
        f.endsWithNewline = text.hasSuffix("\n")
        var parts = text.components(separatedBy: "\n")
        if f.endsWithNewline { parts.removeLast() }
        for var l in parts {
            if l.hasSuffix("\r") { l.removeLast() }
            if let e = parseEntry(l) { f.lines.append(.entry(e)) } else { f.lines.append(.raw(l)) }
        }
        return f
    }

    static func parseEntry(_ line: String) -> OtoEntry? {
        guard let eq = line.firstIndex(of: "=") else { return nil }
        let wav = String(line[line.startIndex..<eq])
        if wav.isEmpty { return nil }
        let rest = String(line[line.index(after: eq)...])
        let fields = rest.components(separatedBy: ",")
        if fields.count < 6 { return nil }
        let alias = fields[0..<(fields.count - 5)].joined(separator: ",")
        var nums: [Double] = []
        for t in fields[(fields.count - 5)...] {
            let tt = t.trimmingCharacters(in: .whitespaces)
            if tt.isEmpty { nums.append(0) } else if let v = Double(tt) { nums.append(v) } else { return nil }
        }
        var e = OtoEntry(wav: wav, alias: alias, u: Params(S: nums[0], O: nums[4], P: nums[3], C: nums[1], E: nums[2]))
        e.originalLine = line
        e.originalKey = e.canonicalLine
        return e
    }

    // MARK: escritura

    /// Texto de salida. Las entradas sin cambios se emiten tal como se leyeron.
    public func serialize() -> String {
        var out: [String] = []
        out.reserveCapacity(lines.count)
        for l in lines {
            switch l {
            case .raw(let s): out.append(s)
            case .entry(let e):
                if let ol = e.originalLine, e.originalKey == e.canonicalLine { out.append(ol) }
                else { out.append(e.canonicalLine) }
            }
        }
        var s = out.joined(separator: eol)
        if endsWithNewline { s += eol }
        return s
    }

    /// Por defecto UTF-8 sin BOM (decisión del proyecto). `.shiftJIS` disponible para UTAU clásico.
    public func data(encoding: OtoEncoding = .utf8) -> Data {
        let s = serialize()
        switch encoding {
        case .utf8: return Data(s.utf8)
        case .utf8BOM: return Data([0xEF, 0xBB, 0xBF]) + Data(s.utf8)
        case .shiftJIS:
            return s.data(using: OtoFile.cp932, allowLossyConversion: false) ?? Data(s.utf8)
        }
    }

    public static func formatNumber(_ v: Double) -> String {
        var t = String(format: "%.3f", v)
        if t.contains(".") {
            while t.hasSuffix("0") { t.removeLast() }
            if t.hasSuffix(".") { t.removeLast() }
        }
        return t == "-0" ? "0" : t
    }
}
