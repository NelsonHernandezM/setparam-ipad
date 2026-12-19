import Foundation

/// Columnas de la tabla de parámetros de SetParam (mismo orden que `paramU`).
public enum TableColumn: Int, CaseIterable {
    case wav = 0, S = 1, O = 2, P = 3, C = 4, E = 5, alias = 6

    public var kind: ParamKind? { ParamKind(rawValue: rawValue) }
}

public struct CellPos: Hashable {
    public var row: Int
    public var col: Int
    public init(row: Int, col: Int) { self.row = row; self.col = col }
}

public struct CellRect: Equatable {
    public var r0: Int, r1: Int, c0: Int, c1: Int
    public init(r0: Int, r1: Int, c0: Int, c1: Int) {
        self.r0 = Swift.min(r0, r1); self.r1 = Swift.max(r0, r1)
        self.c0 = Swift.min(c0, c1); self.c1 = Swift.max(c0, c1)
    }
    public init(_ a: CellPos, _ b: CellPos) { self.init(r0: a.row, r1: b.row, c0: a.col, c1: b.col) }
    public var height: Int { r1 - r0 + 1 }
    public var width: Int { c1 - c0 + 1 }
    public func contains(_ p: CellPos) -> Bool { p.row >= r0 && p.row <= r1 && p.col >= c0 && p.col <= c1 }
}

/// Datos de una fila tal como los ve la tabla.
public struct TableRow: Equatable {
    public var wav: String      // con extensión, como en oto.ini
    public var alias: String
    public var u: Params
    public init(wav: String, alias: String, u: Params) { self.wav = wav; self.alias = alias; self.u = u }

    /// SetParam muestra el "fid": nombre del wav sin extensión.
    public var fid: String {
        if let r = wav.range(of: ".", options: .backwards) { return String(wav[wav.startIndex..<r.lowerBound]) }
        return wav
    }

    public func text(_ col: TableColumn) -> String {
        switch col {
        case .wav: return fid
        case .alias: return alias
        default: return OtoFile.formatNumber(u[col.kind!])
        }
    }
}

public enum TableOps {
    // MARK: copiar y pegar (copyCell / pasteCell)

    /// Texto del portapapeles: celdas separadas por `separator`, cada fila termina en "\n".
    public static func copyText(rows: [TableRow], rect: CellRect, separator: String = ",") -> String {
        var out = ""
        for r in rect.r0...rect.r1 where rows.indices.contains(r) {
            var parts: [String] = []
            for c in rect.c0...rect.c1 { parts.append(rows[r].text(TableColumn(rawValue: c) ?? .wav)) }
            out += parts.joined(separator: separator) + "\n"
        }
        return out
    }

    public static func parseClipboard(_ text: String, separator: String = ",") -> [[String]] {
        var t = text
        if t.hasSuffix("\n") { t.removeLast() }
        if t.hasSuffix("\r") { t.removeLast() }
        return t.components(separatedBy: "\n").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\r")).components(separatedBy: separator) }
    }

    /// Región donde pegar: la selección, ampliada al tamaño de lo copiado cuando es mayor
    /// (el comentario del original dice que el tamaño de la fuente tiene prioridad) y recortada a la tabla.
    public static func pasteRegion(selection: CellRect, clip: [[String]], rowCount: Int) -> CellRect {
        let ch = Swift.max(1, clip.count), cw = Swift.max(1, clip.first?.count ?? 1)
        if ch == 1 && cw == 1 { return selection }
        let r1 = Swift.min(rowCount - 1, Swift.max(selection.r1, selection.r0 + ch - 1))
        let c1 = Swift.min(TableColumn.alias.rawValue, Swift.max(selection.c1, selection.c0 + cw - 1))
        return CellRect(r0: selection.r0, r1: r1, c0: selection.c0, c1: c1)
    }

    /// Valores a escribir: la fuente se repite en mosaico (módulo) sobre la región; una sola celda se replica.
    public static func pasteValues(clip: [[String]], region: CellRect) -> [(pos: CellPos, text: String)] {
        let ch = Swift.max(1, clip.count), cw = Swift.max(1, clip.first?.count ?? 1)
        var out: [(CellPos, String)] = []
        for r in region.r0...region.r1 {
            for c in region.c0...region.c1 {
                let cr = (r - region.r0) % ch, cc = (c - region.c0) % cw
                guard clip.indices.contains(cr), clip[cr].indices.contains(cc) else { continue }
                out.append((CellPos(row: r, col: c), clip[cr][cc]))
            }
        }
        return out
    }

    // MARK: búsqueda (doSearchParamNext / Prev)

    /// Busca `keyword` en las celdas (wav sin extensión, valores, alias) a partir de `from`, con vuelta al principio.
    public static func find(rows: [TableRow], keyword: String, full: Bool, from: CellPos, forward: Bool) -> CellPos? {
        guard !rows.isEmpty, !keyword.isEmpty else { return nil }
        let cols = TableColumn.allCases.count
        let total = rows.count * cols
        let start = Swift.max(0, Swift.min(from.row, rows.count - 1)) * cols + Swift.max(0, Swift.min(from.col, cols - 1))
        for step in 1...total {
            let idx = forward ? (start + step) % total : ((start - step) % total + total) % total
            let r = idx / cols, c = idx % cols
            let t = rows[r].text(TableColumn(rawValue: c)!)
            if full ? (t == keyword) : t.contains(keyword) { return CellPos(row: r, col: c) }
        }
        return nil
    }

    // MARK: filas del mismo wav (changeRangeForAltF, _changeOtherS)

    /// Filas contiguas con el mismo wav alrededor de `i` (inclusive).
    public static func sameWavRange(wavs: [String], around i: Int) -> ClosedRange<Int> {
        var a = i, b = i
        while a > 0 && wavs[a - 1] == wavs[i] { a -= 1 }
        while b < wavs.count - 1 && wavs[b + 1] == wavs[i] { b += 1 }
        return a...b
    }

    /// Desplaza S (Alt+F1 / Alt+F3) de otra fila del mismo wav en `diff` ms. Port de _changeOtherS.
    /// DESVIACIÓN: el original puede dejar S negativo; aquí se limita a 0 para no generar un oto.ini inválido.
    public static func shiftOther(_ u: inout Params, diff: Double) {
        if u.S + diff >= 0 {
            u.S = cut3(u.S + diff + 0.0005)
            if u.E >= 0 { u.E = Swift.max(0, cut3(u.E - diff + 0.0005)) }
        } else {
            u.S = Swift.max(0, cut3(u.S + diff - 0.0005))
            if u.E >= 0 { u.E = Swift.max(0, cut3(u.E - diff - 0.0005)) }
        }
    }
}

public extension OtoFile {
    /// Duplica la entrada de la línea `line` justo debajo. Devuelve la línea nueva.
    @discardableResult
    mutating func duplicateEntry(line: Int) -> Int? {
        guard lines.indices.contains(line), case .entry = lines[line] else { return nil }
        lines.insert(lines[line], at: line + 1)
        return line + 1
    }

    /// Borra una entrada solo si otra entrada usa el mismo wav (el original no deja sin parámetros a un wav).
    @discardableResult
    mutating func deleteEntry(line: Int) -> Bool {
        guard lines.indices.contains(line), case .entry(let e) = lines[line] else { return false }
        let others = lines.enumerated().contains { (i, l) in
            if i != line, case .entry(let o) = l { return o.wav == e.wav }
            return false
        }
        guard others else { return false }
        lines.remove(at: line)
        return true
    }
}
