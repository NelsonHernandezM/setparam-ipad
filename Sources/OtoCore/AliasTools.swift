import Foundation

/// Herramientas por lotes de SetParam (Change Aliases, Sort, Complement, "_", Merge, ust). Todas son puras
/// sobre OtoFile para poder probarlas sin interfaz ni archivos.
public enum AliasTools {
    static let kanaSet: Set<Character> = Set("あかさたなはまやらわがざだばぱゃぁゎアカサタナハマヤラワガザダバパャァヮいきしちにひみりぎじぢびぴぃゐイキシチニヒミリギジヂビピィヰうくすつぬふむゆるぐずづぶぷゅぅっウクスツヌフムユルヴグズヅブプュゥッえけせてねへめれげぜでべぺぇゑエケセテネヘメレゲゼデベペェヱおこそとのほもよろをごぞどぼぽょぉオコソトノホモヨロヲゴゾドボポョォんン゛゜°ー・_")

    /// isKana de SetParam: lista fija de kana, prolongación, punto medio y "_".
    public static func isKana(_ c: Character) -> Bool { kanaSet.contains(c) }

    /// parseOtomei: separa nombre de sonido y sufijo ("ka2" -> ("ka", "2"), "a ka" -> ("a ka", "")).
    public static func parseOtomei(_ s: String, kind: String = "A") -> (otomei: String, suffix: String) {
        var str = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind == "F", let r = str.range(of: "/", options: .backwards) { str = String(str[r.upperBound...]) }
        var otomei = ""
        if let sp = str.firstIndex(of: " "), sp != str.startIndex, str.index(after: sp) < str.endIndex {
            otomei = String(str[...sp])
            str = String(str[str.index(after: sp)...])
        }
        let chars = Array(str)
        var i = 0
        if let f = chars.first, f != "_", isKana(f) {
            while i < chars.count, chars[i] != "_", isKana(chars[i]) { otomei.append(chars[i]); i += 1 }
        } else {
            while i < chars.count, chars[i] != "_", isLatinOtomei(chars[i]) { otomei.append(chars[i]); i += 1 }
        }
        let suffix = i < chars.count ? String(chars[i...]) : ""
        return (otomei, suffix)
    }

    private static func isLatinOtomei(_ c: Character) -> Bool {
        guard c.unicodeScalars.count == 1, let v = c.unicodeScalars.first?.value else { return false }
        return c == "-" || c == "'" || c == "*" || (v >= 65 && v <= 90) || (v >= 97 && v <= 122)
    }

    /// Nombre de wav sin extensión (el "fid" de SetParam).
    public static func fid(_ wav: String) -> String {
        if let r = wav.range(of: ".", options: .backwards) { return String(wav[wav.startIndex..<r.lowerBound]) }
        return wav
    }

    // MARK: - Change Aliases (doTransAlias)

    public struct TransResult: Equatable {
        public var aliases: [String]
        /// Posiciones (dentro de `rows`) que superan "Maximum of %r": el llamador intenta borrarlas.
        public var deleteCandidates: [Int]
    }

    /// Reglas: %m nombre, %s sufijo, %f wav sin extensión, %a alias (tras quitar letras), %r nº de duplicado.
    public static func transform(rows: [(fid: String, alias: String)], rule: String,
                                 delPre: Int, delPost: Int, aliasMax: Int) -> TransResult {
        guard !rule.isEmpty else { return TransResult(aliases: rows.map { $0.alias }, deleteCandidates: []) }
        var out: [String] = []
        for r in rows {
            var n = rule
            if n.contains("%m") || n.contains("%s") {
                let p = r.alias.isEmpty ? parseOtomei(r.fid, kind: "F") : parseOtomei(r.alias, kind: "A")
                n = n.replacingOccurrences(of: "%m", with: p.otomei)
                n = n.replacingOccurrences(of: "%s", with: p.suffix)
            }
            n = n.replacingOccurrences(of: "%f", with: r.fid)
            var alias = r.alias
            if !alias.isEmpty {
                var ch = Array(alias)
                if delPre > 0 { ch.removeFirst(min(delPre, ch.count)) }
                if delPost > 0 { ch.removeLast(min(delPost, ch.count)) }
                alias = String(ch)
            }
            n = n.replacingOccurrences(of: "%a", with: alias)
            out.append(n)
        }
        var del: [Int] = []
        if let first = out.first, first.contains("%r") {
            var count: [String: Int] = [:]
            var seq: [Int] = []
            for (i, a) in out.enumerated() {
                let src = a.isEmpty ? rows[i].fid : a
                count[src, default: 0] += 1
                seq.append(count[src]!)
            }
            for i in out.indices {
                if seq[i] <= 1 {
                    out[i] = out[i].replacingOccurrences(of: "%r", with: "")
                } else if aliasMax <= 0 || seq[i] <= aliasMax {
                    out[i] = out[i].replacingOccurrences(of: "%r", with: String(seq[i]))
                } else {
                    del.append(i)
                }
            }
        }
        return TransResult(aliases: out, deleteCandidates: del)
    }

    // MARK: - Sort

    private static func scalars(_ s: String) -> [UInt32] { s.unicodeScalars.map { $0.value } }

    /// Orden del original (selección con intercambio, no estable). Devuelve la permutación: resultado[i] = índice previo.
    public static func sortByVowelOrder(_ rows: [(fid: String, alias: String)]) -> [Int] {
        var keys: [[UInt32]] = rows.map { r in
            let k = !r.alias.isEmpty ? r.alias : r.fid
            let l = k.components(separatedBy: " ")
            var pre = "", now = k
            if l.count >= 2 { pre = l[0]; now = l[1] }
            var seq = ""
            let ch = Array(now)
            var n = 0
            while n < ch.count, !(ch[n].isASCII && ch[n].isNumber) { n += 1 }
            if n > 0 { seq = String(ch[n...]); now = String(ch[..<n]) }
            return scalars(now + pre + seq)
        }
        return selectionSort(&keys, tie: nil)
    }

    public static func sortByFIDOrder(_ rows: [(fid: String, S: Double)]) -> [Int] {
        var keys = rows.map { scalars($0.fid) }
        let s = rows.map { $0.S }
        return selectionSort(&keys, tie: { s[$0] > s[$1] })
    }

    private static func selectionSort(_ keys: inout [[UInt32]], tie: ((Int, Int) -> Bool)?) -> [Int] {
        var idx = Array(0..<keys.count)
        let n = keys.count
        guard n > 1 else { return idx }
        for r in 0..<n {
            var m = r
            for r2 in (r + 1)..<max(r + 1, n) {
                let a = keys[m], b = keys[r2]
                if tie == nil {
                    if a.lexicographicallyPrecedes(b) == false && a != b { m = r2 }
                } else if a == b {
                    if tie!(idx[m], idx[r2]) { m = r2 }
                } else if !a.lexicographicallyPrecedes(b) {
                    m = r2
                }
            }
            if m != r { keys.swapAt(m, r); idx.swapAt(m, r) }
        }
        return idx
    }

    // MARK: - "_" delante de los nombres (addUnderScore)

    /// Renombrados necesarios. `whole` incluye los archivos con el mismo nombre (frq, etc.).
    public static func underscoreRenames(fileNames: [String], ext: String, whole: Bool) -> [(from: String, to: String)] {
        let suffix = "." + ext.lowercased()
        let wavs = fileNames.filter { $0.lowercased().hasSuffix(suffix) && $0.count > suffix.count }.sorted()
        var targets: [String] = []
        if whole {
            for w in wavs {
                let root = String(w.dropLast(suffix.count))
                let group = fileNames.filter { $0.hasPrefix(root + ".") || $0.hasPrefix(root + "_wav.") }.sorted()
                targets += group
            }
        } else {
            targets = wavs
        }
        var seen = Set<String>()
        return targets.compactMap { n in
            guard !n.hasPrefix("_"), seen.insert(n).inserted else { return nil }
            return (n, "_" + n)
        }
    }

    // MARK: - .ust

    public static func parseUstLyrics(_ text: String) -> [String] {
        var out: [String] = []
        for line in text.components(separatedBy: "\n") {
            let l = line.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            let parts = l.components(separatedBy: "=")
            if parts.count > 1, parts[0] == "Lyric", !out.contains(parts[1]) { out.append(parts[1]) }
        }
        return out
    }

    /// Filas usadas por la canción: fid == letra, o alias que empieza por la letra sin kana a continuación.
    public static func ustTargets(lyrics: [String], rows: [(fid: String, alias: String)], limit: Int) -> [Bool] {
        var t = [Bool](repeating: false, count: rows.count)
        for l in lyrics {
            var chofuku = 0
            for (r, row) in rows.enumerated() {
                var flag = false
                if row.fid == l {
                    flag = true
                } else if row.alias.hasPrefix(l) {
                    let a = Array(row.alias), n = Array(l).count
                    if n < a.count { if !isKana(a[n]) { flag = true } } else { flag = true }
                }
                if flag {
                    chofuku += 1
                    if limit > 0 && limit < chofuku { break }
                    t[r] = true
                }
            }
        }
        return t
    }
}

// MARK: - operaciones sobre OtoFile

public extension OtoFile {
    /// Índices (en `lines`) de las entradas.
    var entryLineIndices: [Int] {
        lines.enumerated().compactMap { if case .entry = $0.element { return $0.offset } else { return nil } }
    }

    private func entry(at i: Int) -> OtoEntry? { if case .entry(let e) = lines[i] { return e } else { return nil } }

    /// Aplica una permutación a las entradas respetando la posición de las líneas que no son entradas.
    mutating func permuteEntries(_ perm: [Int]) {
        let idx = entryLineIndices
        guard perm.count == idx.count else { return }
        let old = idx.map { lines[$0] }
        for (slot, p) in perm.enumerated() { lines[idx[slot]] = old[p] }
    }

    mutating func sortByVowel() {
        let rows = entries.map { (fid: AliasTools.fid($0.wav), alias: $0.alias) }
        permuteEntries(AliasTools.sortByVowelOrder(rows))
    }

    mutating func sortByFID() {
        permuteEntries(AliasTools.sortByFIDOrder(entries.map { (AliasTools.fid($0.wav), $0.u.S) }))
    }

    /// "Substitute CV aliases for lacking VCV ones": añade "a <fid>", "i <fid>", ... si faltan.
    @discardableResult
    mutating func complementAliases(external: [String] = []) -> Int {
        var list = external
        for e in entries where e.alias.contains(" ") && !list.contains(e.alias) { list.append(e.alias) }
        var added = 0
        var r = 0
        while r < lines.count {
            if let e = entry(at: r), !AliasTools.fid(e.wav).hasPrefix("_") {
                for prev in ["a", "i", "u", "e", "o", "n", "-"] {
                    let alias = "\(prev) \(AliasTools.fid(e.wav))"
                    if !list.contains(alias), var copy = entry(at: r) {
                        copy.alias = alias
                        lines.insert(.entry(copy), at: r + 1)
                        list.append(alias)
                        added += 1
                        r += 1
                    }
                }
            }
            r += 1
        }
        return added
    }

    /// Complementa "を" con "お", "ぢ" con "じ" y "づ" con "ず" cuando faltan.
    @discardableResult
    mutating func complementWo() -> Int {
        var added = 0
        for (src, dst) in [("お", "を"), ("じ", "ぢ"), ("ず", "づ")] { added += complement(src: src, dst: dst) }
        return added
    }

    private mutating func complement(src: String, dst: String) -> Int {
        var woList: [String] = []
        for i in stride(from: lines.count - 1, through: 0, by: -1) {
            guard let e = entry(at: i) else { continue }
            let chars = Array(e.alias)
            if chars.count >= 3, chars[1] == " ", String(chars[2...]).hasPrefix(dst) {
                woList.append(e.alias)
            } else if AliasTools.fid(e.wav).hasPrefix(dst) {
                woList.append(AliasTools.fid(e.wav))
            }
        }
        var added = 0
        for i in stride(from: lines.count - 1, through: 0, by: -1) {
            guard let e = entry(at: i) else { continue }
            if let r = e.alias.range(of: src) {
                let alias = e.alias.replacingCharacters(in: r, with: dst)
                if !woList.contains(alias) {
                    var copy = e; copy.alias = alias
                    lines.insert(.entry(copy), at: i + 1)
                    added += 1; woList.append(alias)
                }
            }
            let f = AliasTools.fid(e.wav)
            if f.hasPrefix(src) {
                let alias = dst + String(f.dropFirst(src.count))
                if !woList.contains(alias) {
                    var copy = e; copy.alias = alias
                    lines.insert(.entry(copy), at: i + 1)
                    added += 1; woList.append(alias)
                }
            }
        }
        return added
    }

    /// Conserva solo las entradas con `keep[i] == true` (índice entre entradas).
    mutating func keepEntries(_ keep: [Bool]) {
        var n = 0
        lines = lines.filter { l in
            if case .entry = l { defer { n += 1 }; return n < keep.count ? keep[n] : true }
            return true
        }
    }

    /// Antepone "_" a las entradas cuyo wav aún no lo tiene.
    mutating func prefixUnderscore() {
        for i in entryLineIndices {
            if case .entry(var e) = lines[i], !e.wav.hasPrefix("_") { e.wav = "_" + e.wav; lines[i] = .entry(e) }
        }
    }

    struct MergeResult: Equatable {
        public var updated = 0, appended = 0, missingWav = [String]()
        public init() {}
    }

    /// mergeParamFile: actualiza las entradas con el mismo wav y alias y añade las nuevas junto a las de su wav.
    mutating func merge(_ other: OtoFile, wavExists: (String) -> Bool) -> MergeResult {
        var res = MergeResult()
        var pending: [OtoEntry] = []
        for o in other.entries {
            var found = false
            for i in entryLineIndices {
                if case .entry(var e) = lines[i], AliasTools.fid(e.wav) == AliasTools.fid(o.wav), e.alias == o.alias {
                    e.u = o.u
                    lines[i] = .entry(e)
                    res.updated += 1
                    found = true
                    break
                }
            }
            if !found { pending.append(o) }
        }
        for o in pending {
            guard wavExists(o.wav) else { res.missingWav.append(AliasTools.fid(o.wav)); continue }
            let idx = entryLineIndices
            let fid = AliasTools.fid(o.wav)
            var insertAt = lines.count
            if idx.count >= 2 {
                for k in 1..<idx.count {
                    if case .entry(let a) = lines[idx[k - 1]], case .entry(let b) = lines[idx[k]],
                       AliasTools.fid(a.wav) == fid, AliasTools.fid(b.wav) != fid { insertAt = idx[k]; break }
                }
            }
            lines.insert(.entry(OtoEntry(wav: o.wav, alias: o.alias, u: o.u)), at: insertAt)
            res.appended += 1
        }
        return res
    }
}
