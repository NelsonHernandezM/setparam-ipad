import SwiftUI
import OtoCore

/// Herramientas por lotes (H6). La lógica pura está en OtoCore (AliasTools, WavIO, ZeroCross); aquí solo se
/// conecta con archivos, deshacer y estado. Las que reescriben wavs copian antes el original a `setparam-backup/`.
extension BankModel {
    // MARK: utilidades

    /// Filas objetivo: la selección de celdas si existe, si no la fila actual; `all` = todas.
    private func targetIndices(all: Bool) -> [Int] {
        if all { return Array(infos.indices) }
        if let r = selectionRect { return Array(r.r0...r.r1).filter { infos.indices.contains($0) } }
        if let s = selected { return [s] }
        return []
    }

    private func wavURL(_ name: String) -> URL? { folderURL?.appendingPathComponent(name) }

    private func backupWav(_ name: String) -> Bool {
        guard let src = wavURL(name), let dir = folderURL?.appendingPathComponent("setparam-backup") else { return false }
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dst = dir.appendingPathComponent(name)
        if fm.fileExists(atPath: dst.path) { return true }      // ya hay copia: no se pisa la original
        return (try? fm.copyItem(at: src, to: dst)) != nil
    }

    private func invalidateAudio() {
        cache.removeAll(); cacheOrder.removeAll()
        if let s = selected { select(s, keepCells: true) }
    }

    private func entryAt(_ i: Int) -> (line: Int, e: OtoEntry)? {
        guard infos.indices.contains(i), case .entry(let e) = file.lines[infos[i].line] else { return nil }
        return (infos[i].line, e)
    }

    private func structuralEdit(_ label: String, _ body: () -> Void) {
        let before = file.lines
        body()
        guard file.lines != before else { status = "\(label): sin cambios."; return }
        let keep = selected
        rebuildInfos()
        finishEdit(label: label, changes: [], lines: LinesChange(before: before, after: file.lines), refreshRow: false)
        if infos.isEmpty { selected = nil; row = nil } else { select(min(keep ?? 0, infos.count - 1)) }
    }

    // MARK: cruce por cero

    func zeroCross(all: Bool) {
        guard let folder = folderURL else { return }
        let idx = targetIndices(all: all)
        let p = prefs
        let kinds: [ParamKind] = [(ParamKind.S, p.zeroCrossS), (.C, p.zeroCrossC), (.E, p.zeroCrossE), (.P, p.zeroCrossP), (.O, p.zeroCrossO)]
            .filter { $0.1 }.map { $0.0 }
        guard !idx.isEmpty, !kinds.isEmpty else { status = "Zero-cross: nada que corregir."; return }
        let jobs: [(line: Int, wav: String, u: Params)] = idx.compactMap { i in entryAt(i).map { ($0.line, $0.e.wav, $0.e.u) } }
        let setE = sessionSetE ?? prefs.setE
        status = "Corrigiendo cruces por cero…"
        Task.detached(priority: .userInitiated) {
            var results: [(Int, Params, Params)] = []
            var cacheLocal: [String: LoadedSound] = [:]
            for j in jobs {
                let key = j.wav.lowercased()
                if cacheLocal[key] == nil { cacheLocal[key] = try? WavLoader.load(url: folder.appendingPathComponent(j.wav)) }
                guard let snd = cacheLocal[key], !snd.samples.isEmpty else { continue }
                var r = ParamRow(u: j.u, sndLength: snd.duration)
                for k in kinds {
                    r.s[k] = ZeroCross.snap(snd.samples, rate: snd.sampleRate, position: r.s[k])
                }
                r.updateU(setE: setE)
                if r.u != j.u { results.append((j.line, j.u, r.u)) }
            }
            await MainActor.run {
                var changes: [EntryChange] = []
                for (line, before, after) in results {
                    guard case .entry(var e) = self.file.lines[line] else { continue }
                    e.u = after
                    self.file.lines[line] = .entry(e)
                    changes.append(EntryChange(line: line, before: before, after: after))
                }
                if changes.isEmpty { self.status = "Zero-cross: ningún parámetro cambió."; return }
                self.finishEdit(label: "Adjust to zero-cross", changes: changes)
                self.status = "Zero-cross: \(changes.count) filas modificadas."
            }
        }
    }

    // MARK: recortar wav (F9 y Trim)

    /// Recorta el wav y desplaza S de todas las filas del mismo wav. `cutStartSec` es lo que se quita por delante.
    private func cropFile(wav: String, startSample: Int, endSample: Int?, cutStartSec: Double, cutEndSec: Double,
                          skipLine: Int?) -> (changes: [EntryChange], newLength: Double)? {
        guard let url = wavURL(wav), let data = try? Data(contentsOf: url),
              let info = WavIO.parse(data),
              let out = WavIO.crop(data, start: startSample, end: endSample ?? -1),
              backupWav(wav) else { return nil }
        guard (try? out.write(to: url, options: .atomic)) != nil else { return nil }
        let newLen = Double(WavIO.parse(out)?.frameCount ?? 0) / Double(info.sampleRate)
        let setE = sessionSetE ?? prefs.setE
        var changes: [EntryChange] = []
        for i in infos.indices where infos[i].wav.lowercased() == wav.lowercased() {
            let line = infos[i].line
            guard line != skipLine, case .entry(var e) = file.lines[line] else { continue }
            let before = e.u
            e.u.S = max(0, e.u.S - cutStartSec * 1000)
            if setE > 0 && cutEndSec > 0 { e.u.E = max(0, e.u.E - cutEndSec * 1000) }
            if e.u != before {
                file.lines[line] = .entry(e)
                changes.append(EntryChange(line: line, before: before, after: e.u))
            }
        }
        return (changes, newLen)
    }

    /// F9: conserva S..E del wav de la fila actual, S -> 0 y E recalculado.
    func cutBlank() {
        guard let sel = selected, let r = row, let (line, e0) = entryAt(sel) else { return }
        guard let url = wavURL(e0.wav), let data = try? Data(contentsOf: url), let info = WavIO.parse(data) else {
            status = "F9: no se puede leer el wav (¿formato no soportado?)."; return
        }
        let rate = Double(info.sampleRate)
        let a = max(0, Int(r.s.S * rate)), b = min(info.frameCount - 1, Int(r.s.E * rate))
        guard a < b else { status = "F9: el rango S..E está vacío."; return }
        let before = e0.u
        guard let res = cropFile(wav: e0.wav, startSample: a, endSample: b, cutStartSec: r.s.S, cutEndSec: 0, skipLine: line) else {
            status = "F9: no se pudo recortar el wav."; return
        }
        guard case .entry(var e) = file.lines[line] else { return }
        e.u.S = 0
        e.u.E = (sessionSetE ?? prefs.setE) < 0 ? cut3(res.newLength * -1000) : 0
        file.lines[line] = .entry(e)
        var all = res.changes
        all.append(EntryChange(line: line, before: before, after: e.u))
        invalidateAudio()
        finishEdit(label: "Cut blank", changes: all)
        status = "F9: wav recortado (copia en setparam-backup/). Deshacer restaura los parámetros, no el wav."
    }

    /// Quita `head` s del inicio y `tail` s del final de todos los wavs.
    func trimAllWavs(head: Double, tail: Double) {
        guard head >= 0, tail >= 0, head + tail > 0 else { return }
        var changes: [EntryChange] = []
        var done = Set<String>(), failed = 0
        for info in infos where info.wavExists && done.insert(info.wav.lowercased()).inserted {
            guard let url = wavURL(info.wav), let d = try? Data(contentsOf: url), let wi = WavIO.parse(d) else { failed += 1; continue }
            let rate = Double(wi.sampleRate)
            let a = Int(head * rate), b = wi.frameCount - 1 - Int(tail * rate)
            guard let res = cropFile(wav: info.wav, startSample: a, endSample: b, cutStartSec: Double(a) / rate,
                                     cutEndSec: Double(wi.frameCount - 1 - b) / rate, skipLine: nil) else { failed += 1; continue }
            changes += res.changes
        }
        invalidateAudio()
        if !changes.isEmpty { finishEdit(label: "Trim wav files", changes: changes) }
        status = "Trim: \(done.count - failed) wavs recortados, \(failed) fallidos (copias en setparam-backup/)."
    }

    // MARK: wavs: mono y DC

    func convertWavs(_ label: String, _ f: @escaping (Data) -> Data?) {
        var ok = 0, skipped = 0, failed = 0
        var done = Set<String>()
        for info in infos where info.wavExists && done.insert(info.wav.lowercased()).inserted {
            guard let url = wavURL(info.wav), let d = try? Data(contentsOf: url) else { failed += 1; continue }
            guard let out = f(d) else { skipped += 1; continue }
            if backupWav(info.wav), (try? out.write(to: url, options: .atomic)) != nil { ok += 1 } else { failed += 1 }
        }
        invalidateAudio()
        status = "\(label): \(ok) convertidos, \(skipped) sin cambios, \(failed) con error (copias en setparam-backup/)."
    }

    func convertMonoAll() { convertWavs("Mono") { WavIO.toMono($0) } }
    func removeDCAll() { convertWavs("Quitar DC") { WavIO.removeDC($0) } }

    // MARK: alias

    func transformAliases(rule: String, delPre: Int, delPost: Int, aliasMax: Int, all: Bool) {
        let idx = targetIndices(all: all)
        let rows = idx.compactMap { i in entryAt(i).map { (fid: AliasTools.fid($0.e.wav), alias: $0.e.alias) } }
        guard rows.count == idx.count, !rows.isEmpty else { return }
        let res = AliasTools.transform(rows: rows, rule: rule, delPre: delPre, delPost: delPost, aliasMax: aliasMax)
        let lines = idx.map { infos[$0].line }
        let drop = Set(res.deleteCandidates.map { lines[$0] })
        structuralEdit("Change aliases") {
            for (k, line) in lines.enumerated() {
                guard !drop.contains(line), case .entry(var e) = file.lines[line] else { continue }
                e.alias = res.aliases[k]
                file.lines[line] = .entry(e)
            }
            for line in drop.sorted(by: >) { _ = file.deleteEntry(line: line) }
        }
    }

    func sortByVowel() { structuralEdit("Sort by KANA / vowel") { file.sortByVowel() } }
    func sortByFID() { structuralEdit("Sort by FID") { file.sortByFID() } }
    func complementAliases() { structuralEdit("Complement aliases") { file.complementAliases() } }
    func complementWo() { structuralEdit("Complement を/ぢ/づ") { file.complementWo() } }

    func mergeOto(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { status = "No se pudo leer el archivo."; return }
        let other = OtoFile.parse(text: OtoFile.decode(data).0)
        let names = wavNames
        var res = OtoFile.MergeResult()
        structuralEdit("Merge oto.ini") { res = file.merge(other, wavExists: { names.contains($0.lowercased()) }) }
        status = "Merge: \(res.updated) actualizadas, \(res.appended) añadidas, \(res.missingWav.count) sin wav."
    }

    func complementAliases(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { status = "No se pudo leer el archivo."; return }
        let ext = OtoFile.parse(text: OtoFile.decode(data).0).entries.map { $0.alias }
        structuralEdit("Complement aliases") { file.complementAliases(external: ext) }
    }

    /// Antepone "_" a los wavs (y opcionalmente a los archivos asociados).
    func addUnderscore(whole: Bool) {
        guard let folder = folderURL else { return }
        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        let renames = AliasTools.underscoreRenames(fileNames: names, ext: prefs.waveFileExt, whole: whole)
        guard !renames.isEmpty else { status = "No hay archivos que renombrar."; return }
        if renames.contains(where: { names.contains($0.to) }) { status = "Abortado: ya existe algún archivo con prefijo _."; return }
        var failed = 0
        for r in renames { if (try? fm.moveItem(at: folder.appendingPathComponent(r.from), to: folder.appendingPathComponent(r.to))) == nil { failed += 1 } }
        structuralEdit("Add underscore") { file.prefixUnderscore() }
        cache.removeAll(); cacheOrder.removeAll()
        let newNames = (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        rebuildInfos(wavSet: Set(newNames.map { $0.lowercased() }))
        if let s = selected { select(s, keepCells: true) }
        status = "Renombrados \(renames.count - failed) archivos (\(failed) fallidos). Esto no se puede deshacer en disco."
    }

    // MARK: .ust

    /// `delete == false`: añade `comment` a las filas usadas; `true`: borra las filas no usadas.
    func pickUpFromUst(url: URL, limit: Int, delete: Bool, comment: String) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { status = "No se pudo leer el .ust."; return }
        let text = OtoFile.decode(data).0
        let rows = infos.compactMap { i in entryAt(i.id).map { (fid: AliasTools.fid($0.e.wav), alias: $0.e.alias) } }
        let targets = AliasTools.ustTargets(lyrics: AliasTools.parseUstLyrics(text), rows: rows, limit: limit)
        let n = targets.filter { $0 }.count
        guard n > 0 else { status = "Ninguna letra del .ust coincide con el banco."; return }
        guard delete else {
            status = "\(n) filas coinciden con el .ust. El comentario no se guarda en oto.ini (SetParam usa un -comment.txt); no implementado."
            return
        }
        structuralEdit("Pick up voices for ust") { file.keepEntries(targets) }
        status = "Quedan \(n) filas usadas por el .ust."
    }
}
