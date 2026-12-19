import SwiftUI
import AVFoundation
import OtoCore

struct EntryInfo: Identifiable {
    let id: Int          // posición en `infos`
    let line: Int        // índice en OtoFile.lines
    let wav: String
    let alias: String
    var wavExists: Bool
}

@MainActor
final class BankModel: ObservableObject {
    // Lista y selección
    @Published var folderName = ""
    @Published var infos: [EntryInfo] = []
    @Published var selected: Int? = nil
    @Published var revision = 0               // sube al confirmar cambios (refresca tabla/lista)
    @Published var row: ParamRow? = nil       // fila en edición (cambia en vivo al arrastrar)
    @Published var sound: LoadedSound? = nil
    @Published var loading = false
    @Published var status = "Abre una carpeta de banco de voz."
    @Published var dirty = false
    @Published var isPlaying = false
    @Published var canUndo = false
    @Published var canRedo = false
    @Published var pendingDraft: String? = nil
    // Selección de celdas y edición avanzada (H5)
    @Published var cellAnchor: CellPos? = nil
    @Published var cellCursor: CellPos? = nil
    @Published var extendSelection = false
    @Published var propagateSameWav = false      // equivale a mantener Alt en F1/F3
    @Published var editingCell: CellPos? = nil
    @Published var searchKeyword = ""
    @Published var searchFull = false
    @Published var searchMessage: String? = nil
    var wavNames: Set<String> = []

    // Opciones (H4 las lee de preferencias persistentes)
    @Published var prefs: Preferences = PrefsStore.load() {
        didSet {
            PrefsStore.save(prefs)
            history.limitMB = prefs.undoLimitMB
            if prefs.setE != oldValue.setE { sessionSetE = nil }
        }
    }
    /// Como el original: al abrir un oto.ini la notación de E se toma del signo de la primera fila (solo en esta sesión).
    @Published var sessionSetE: Int? = nil
    @Published var pendingENotation: Int? = nil

    var settings: EditSettings {
        var e = prefs.editSettings
        if let s = sessionSetE { e.setE = s }
        return e
    }
    var presets: [PlayPreset] { prefs.playPresets }
    var defaultPreset: Int { prefs.defaultPlayPreset }
    var clickPlayRangeMode: Bool { prefs.clickPlayRangeMode }
    var effectiveSetE: Int { settings.setE }

    init() { history.limitMB = prefs.undoLimitMB }

    let player = AudioPlayer()
    let history = UndoHistory()

    var file = OtoFile()
    private(set) var folderURL: URL?
    private var scoped: URL?
    private var otoURL: URL?
    var cache: [String: LoadedSound] = [:]
    var cacheOrder: [String] = []
    private var loadTask: Task<Void, Never>?
    private var backedUpThisSession = false
    private var dragBefore: Params?

    // MARK: abrir

    func openFolder(_ url: URL, remember: Bool = true) {
        scoped?.stopAccessingSecurityScopedResource()
        let ok = url.startAccessingSecurityScopedResource()
        scoped = ok ? url : nil
        folderURL = url
        folderName = url.lastPathComponent
        if remember { BookmarkStore.remember(url) }
        cache.removeAll(); cacheOrder.removeAll()
        history.clear(); refreshUndoFlags()
        backedUpThisSession = false
        selected = nil; row = nil; sound = nil
        player.stop(); isPlaying = false

        let fm = FileManager.default
        let names = (try? fm.contentsOfDirectory(atPath: url.path)) ?? []
        let wavSet = Set(names.map { $0.lowercased() })
        let otoName = names.first { $0.lowercased() == "oto.ini" }
        guard let otoName else {
            file = OtoFile(); infos = []
            status = "No hay oto.ini en esta carpeta."
            otoURL = url.appendingPathComponent("oto.ini")
            return
        }
        otoURL = url.appendingPathComponent(otoName)
        do {
            let data = try Data(contentsOf: otoURL!)
            file = OtoFile.parse(data)
        } catch {
            status = "No se pudo leer oto.ini: \(error.localizedDescription)"
            file = OtoFile(); infos = []
            return
        }
        rebuildInfos(wavSet: wavSet)
        cellAnchor = nil; cellCursor = nil; editingCell = nil
        dirty = false
        if let first = infos.first, let u = entryParams(first.id) { sessionSetE = u.E >= 0 ? 1 : -1 } else { sessionSetE = nil }
        let enc: String
        switch file.sourceEncoding { case .utf8: enc = "UTF-8"; case .utf8BOM: enc = "UTF-8 (BOM)"; case .shiftJIS: enc = "Shift-JIS" }
        status = "\(infos.count) entradas · codificación \(enc)"
        checkDraft()
        if !infos.isEmpty { select(restoredIndex()) }
    }

    func reopenLast() {
        if let url = BookmarkStore.mostRecent() { openFolder(url, remember: false) }
    }

    func rebuildInfos(wavSet: Set<String>? = nil) {
        if let w = wavSet { wavNames = w }
        let wavSet = wavNames
        var out: [EntryInfo] = []
        for (i, l) in file.lines.enumerated() {
            if case .entry(let e) = l {
                out.append(EntryInfo(id: out.count, line: i, wav: e.wav, alias: e.alias,
                                     wavExists: wavSet.contains(e.wav.lowercased())))
            }
        }
        infos = out
    }

    func entryParams(_ index: Int) -> Params? {
        guard infos.indices.contains(index), case .entry(let e) = file.lines[infos[index].line] else { return nil }
        return e.u
    }

    // MARK: selección y carga de audio

    func select(_ index: Int, keepCells: Bool = false) {
        guard infos.indices.contains(index) else { return }
        if !keepCells {
            let col = ["S": 1, "O": 2, "P": 3, "C": 4, "E": 5][prefs.autoFocus] ?? cellAnchor?.col ?? 1
            cellAnchor = CellPos(row: index, col: col); cellCursor = cellAnchor
        }
        player.stop(); isPlaying = false
        selected = index
        let info = infos[index]
        loadTask?.cancel()
        if let c = cache[info.wav.lowercased()] {
            didLoad(c, index: index)
            return
        }
        guard let folder = folderURL, info.wavExists else {
            sound = nil; row = nil
            status = "Falta el wav: \(info.wav)"
            return
        }
        let url = folder.appendingPathComponent(info.wav)
        loading = true
        loadTask = Task {
            let result: LoadedSound? = await Task.detached(priority: .userInitiated) {
                try? WavLoader.load(url: url)
            }.value
            if Task.isCancelled { return }
            self.loading = false
            guard self.selected == index else { return }
            if let s = result {
                self.cache[info.wav.lowercased()] = s
                self.cacheOrder.append(info.wav.lowercased())
                while self.cacheOrder.count > 12 { self.cache[self.cacheOrder.removeFirst()] = nil }
                self.didLoad(s, index: index)
            } else {
                self.sound = nil; self.row = nil
                self.status = "No se pudo leer el wav: \(info.wav)"
            }
        }
    }

    private func didLoad(_ s: LoadedSound, index: Int) {
        sound = s
        if let u = entryParams(index) { row = ParamRow(u: u, sndLength: s.duration) }
    }

    func selectNext() { if let s = selected { select(min(infos.count - 1, s + 1)) } }
    func selectPrevious() { if let s = selected { select(max(0, s - 1)) } }

    // MARK: edición

    private func commitRow(label: String, before: Params) {
        guard let sel = selected, let r = row, infos.indices.contains(sel) else { return }
        let line = infos[sel].line
        guard case .entry(var e) = file.lines[line] else { return }
        e.u = r.u
        file.lines[line] = .entry(e)
        finishEdit(label: label, changes: [EntryChange(line: line, before: before, after: r.u)], refreshRow: false)
    }

    /// Inicio de un arrastre de marcador.
    func beginDrag() { dragBefore = row?.u }

    /// Mueve un parámetro durante el arrastre (solo actualiza `row`; se confirma en endDrag).
    func drag(_ kind: ParamKind, toSeconds sec: Double) {
        guard var r = row else { return }
        r.setParam(kind, atSeconds: sec, settings: settings)
        row = r
    }

    func endDrag(_ kind: ParamKind) {
        defer { dragBefore = nil }
        guard let before = dragBefore, let r = row, let sel = selected, infos.indices.contains(sel) else { return }
        let line = infos[sel].line
        if case .entry(var e) = file.lines[line] { e.u = r.u; file.lines[line] = .entry(e) }
        var changes = [EntryChange(line: line, before: before, after: r.u)]
        // Alt+F1 / Alt+F3: desplazar S en las demás filas del mismo wav (solo con setS=0 / setP=0, como el original)
        let moved = (kind == .S && settings.setS == 0) || (kind == .P && settings.setP == 0)
        if propagateSameWav && moved {
            let diff = r.u.S - before.S
            if diff != 0 {
                let range = TableOps.sameWavRange(wavs: infos.map { $0.wav }, around: sel)
                for i in range where i != sel {
                    let l = infos[i].line
                    guard case .entry(var e) = file.lines[l] else { continue }
                    let b = e.u
                    TableOps.shiftOther(&e.u, diff: diff)
                    if e.u != b { file.lines[l] = .entry(e); changes.append(EntryChange(line: l, before: b, after: e.u)) }
                }
            }
        }
        finishEdit(label: "Move \(kind)", changes: changes, refreshRow: false)
    }

    /// Edición numérica (ms, como en oto.ini). Igual que la tabla de SetParam: sin límites duros.
    func setValue(_ kind: ParamKind, ms: Double) {
        guard var r = row, ms.isFinite else { return }
        let before = r.u
        r.u[kind] = cut3(ms)
        r.updateS()
        row = r
        commitRow(label: "Edit \(kind)", before: before)
    }

    func undo() {
        guard let rec = history.popUndo() else { return }
        applyRecord(rec, undo: true)
    }

    func redo() {
        guard let rec = history.popRedo() else { return }
        applyRecord(rec, undo: false)
    }

    private func applyRecord(_ rec: UndoRecord, undo: Bool) {
        if let l = rec.lines {
            file.lines = undo ? l.before : l.after
            rebuildInfos()
            if let s = selected, s >= infos.count { selected = max(0, infos.count - 1) }
        }
        for ch in rec.changes {
            guard file.lines.indices.contains(ch.line), case .entry(var e) = file.lines[ch.line] else { continue }
            e.u = undo ? ch.before : ch.after
            file.lines[ch.line] = .entry(e)
        }
        refreshUndoFlags()
        dirty = true
        revision += 1
        saveDraft()
        refreshRow()
        if let last = rec.changes.last, let idx = infos.firstIndex(where: { $0.line == last.line }), idx != selected {
            select(idx, keepCells: true)
        }
    }

    func refreshUndoFlags() { canUndo = history.canUndo; canRedo = history.canRedo }

    // MARK: reproducción

    func play(preset index: Int) {
        guard let r = row, let s = sound, presets.indices.contains(index) else { return }
        if let rg = PlayRange.sampleRange(presets[index], s: r.s, sndLength: s.duration,
                                          sampleRate: s.sampleRate, sampleCount: s.samples.count) {
            start(s, rg.start, rg.end)
        }
    }

    func playDefault() { play(preset: defaultPreset) }

    func playWhole() {
        guard let s = sound else { return }
        start(s, 0, s.samples.count)
    }

    func playSeconds(_ a: Double, _ b: Double) {
        guard let s = sound else { return }
        let i = max(0, min(s.samples.count, Int(s.sampleRate * a)))
        let j = max(0, min(s.samples.count, Int(s.sampleRate * b)))
        start(s, i, j)
    }

    func clickPlay(at sec: Double) {
        guard clickPlayRangeMode, let r = row, let s = sound else { return }
        let rg = PlayRange.clickRange(at: sec, s: r.s, sndLength: s.duration)
        playSeconds(rg.start, rg.end)
    }

    func togglePlay() {
        if isPlaying { stopPlayback() } else { playDefault() }
    }

    func stopPlayback() { player.stop(); isPlaying = false }

    private func start(_ s: LoadedSound, _ a: Int, _ b: Int) {
        guard b > a else { return }
        isPlaying = true
        player.play(s, from: a, to: b) { [weak self] in self?.isPlaying = false }
    }

    // MARK: F8 - comprobación de preutterance

    private var clickCache: ([Float], Double)?

    private func clickSamples() -> ([Float], Double)? {
        if let c = clickCache { return c }
        guard let url = Bundle.main.url(forResource: "click", withExtension: "wav"),
              let snd = try? WavLoader.load(url: url) else { return nil }
        clickCache = (snd.samples, snd.sampleRate)
        return clickCache
    }

    /// F8. Con varias filas (máx. 20) las concatena como el original.
    func playUttTiming(indices: [Int]? = nil) {
        if isPlaying { stopPlayback(); return }
        let idxs = Array((indices ?? selected.map { [$0] } ?? []).prefix(20))
        guard !idxs.isEmpty, let folder = folderURL, let click = clickSamples() else { return }
        let work: [(URL, Params)] = idxs.compactMap { i in
            guard infos.indices.contains(i), infos[i].wavExists, let u = entryParams(i) else { return nil }
            return (folder.appendingPathComponent(infos[i].wav), u)
        }
        guard !work.isEmpty else { return }
        let tempo = max(1, prefs.uttTempo), pre = max(0, min(20, prefs.uttPreCount)), mix = Float(prefs.uttMix)
        loading = true
        Task {
            let built: (UttTiming.Result, Double)? = await Task.detached(priority: .userInitiated) {
                var items: [UttTiming.Item] = []
                var rate = 0.0
                for (url, u) in work {
                    guard let snd = try? WavLoader.load(url: url) else { continue }
                    if rate == 0 { rate = snd.sampleRate }
                    let samples = snd.sampleRate == rate ? snd.samples : UttTiming.resample(snd.samples, from: snd.sampleRate, to: rate)
                    let r = ParamRow(u: u, sndLength: Double(samples.count) / rate)
                    items.append(UttTiming.Item(samples: samples, S: Int(rate * r.s.S), P: Int(rate * r.s.P), E: Int(rate * r.s.E)))
                }
                guard rate > 0, !items.isEmpty else { return nil }
                let c = UttTiming.resample(click.0, from: click.1, to: rate)
                return (UttTiming.build(items: items, click: c, rate: rate, tempo: tempo, preCount: pre, mix: mix), rate)
            }.value
            self.loading = false
            guard let (res, rate) = built else { return }
            self.isPlaying = true
            self.player.mapTime = work.count == 1
                ? { t in Double(res.sourceStart) / rate + (t - Double(res.mixStart) / rate) } : nil
            self.player.play(samples: res.samples, rate: rate, from: 0, to: res.samples.count) { [weak self] in
                self?.isPlaying = false
            }
        }
    }

    // MARK: notación de Right Blank (changeE)

    /// Pide cambiar la notación. Si hay filas con el signo "incorrecto" se pregunta (como el original).
    func requestSetE(_ newValue: Int) {
        if newValue == effectiveSetE && newValue == prefs.setE { return }
        let wrong = infos.contains { info in
            guard let u = entryParams(info.id) else { return false }
            return newValue > 0 ? u.E < 0 : u.E >= 0
        }
        if wrong { pendingENotation = newValue } else { prefs.setE = newValue; sessionSetE = newValue }
    }

    func cancelENotation() { pendingENotation = nil }

    func applyENotation(preservePosition: Bool) {
        guard let newValue = pendingENotation, let folder = folderURL else { pendingENotation = nil; return }
        pendingENotation = nil
        let items = infos.map { ($0.line, folder.appendingPathComponent($0.wav), $0.wavExists) }
        loading = true
        Task {
            let lens: [Double] = await Task.detached(priority: .userInitiated) {
                items.map { it in
                    guard it.2, let f = try? AVAudioFile(forReading: it.1), f.processingFormat.sampleRate > 0 else { return 0 }
                    return Double(f.length) / f.processingFormat.sampleRate
                }
            }.value
            var changes: [EntryChange] = []
            for (i, it) in items.enumerated() {
                guard case .entry(var e) = self.file.lines[it.0] else { continue }
                var r = ParamRow(u: e.u, sndLength: lens[i])
                r.convertENotation(to: newValue, preservePosition: preservePosition)
                if r.u != e.u {
                    changes.append(EntryChange(line: it.0, before: e.u, after: r.u))
                    e.u = r.u
                    self.file.lines[it.0] = .entry(e)
                }
            }
            self.history.record(UndoRecord(label: "Change right blank notation", changes: changes))
            self.refreshUndoFlags()
            self.loading = false
            self.prefs.setE = newValue
            self.sessionSetE = newValue
            if !changes.isEmpty { self.dirty = true; self.revision += 1; self.saveDraft() }
            if let s = self.selected, let u = self.entryParams(s), let snd = self.sound {
                self.row = ParamRow(u: u, sndLength: snd.duration)
            }
        }
    }

    // MARK: guardar

    func save() {
        guard let url = otoURL else { return }
        do {
            if !backedUpThisSession, FileManager.default.fileExists(atPath: url.path) {
                let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"
                let bak = url.deletingLastPathComponent().appendingPathComponent("oto.ini.bak-\(f.string(from: Date()))")
                try FileManager.default.copyItem(at: url, to: bak)
                backedUpThisSession = true
            }
            try file.data(encoding: prefs.writeShiftJIS ? .shiftJIS : .utf8).write(to: url, options: .atomic)
            dirty = false
            clearDraft()
            rememberPosition()
            status = "Guardado oto.ini (\(prefs.writeShiftJIS ? "Shift-JIS" : "UTF-8"))"
        } catch {
            status = "Error al guardar: \(error.localizedDescription)"
        }
    }

    // MARK: borrador (recuperación tras cerrar la app)

    private var draftURL: URL? {
        guard let f = folderURL else { return nil }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("drafts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var h: UInt64 = 14695981039346656037   // FNV-1a: estable entre ejecuciones (hashValue no lo es)
        for b in f.path.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        let key = String(h, radix: 16)
        return dir.appendingPathComponent("\(key).oto.draft")
    }

    func saveDraft() {
        guard let d = draftURL else { return }
        try? file.data().write(to: d, options: .atomic)
    }

    private func clearDraft() { if let d = draftURL { try? FileManager.default.removeItem(at: d) } }

    private func checkDraft() {
        guard let d = draftURL, let data = try? Data(contentsOf: d), data != file.data() else { return }
        pendingDraft = "Hay cambios sin guardar de una sesión anterior. ¿Recuperarlos?"
    }

    func restoreDraft() {
        guard let d = draftURL, let data = try? Data(contentsOf: d) else { return }
        file = OtoFile.parse(data)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folderURL?.path ?? "")) ?? []
        rebuildInfos(wavSet: Set(names.map { $0.lowercased() }))
        dirty = true
        pendingDraft = nil
        revision += 1
        if let s = selected ?? (infos.isEmpty ? nil : 0) { select(min(s, infos.count - 1)) }
    }

    func discardDraft() { clearDraft(); pendingDraft = nil }
}

enum BookmarkStore {
    private static let key = "recentBookmarks"

    static func remember(_ url: URL) {
        guard let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        var list = (UserDefaults.standard.array(forKey: key) as? [Data]) ?? []
        list.removeAll { resolve($0)?.path == url.path }
        list.insert(data, at: 0)
        UserDefaults.standard.set(Array(list.prefix(30)), forKey: key)
    }

    static func resolve(_ data: Data) -> URL? {
        var stale = false
        return try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
    }

    static func recents() -> [URL] {
        ((UserDefaults.standard.array(forKey: key) as? [Data]) ?? []).compactMap { resolve($0) }
    }

    static func mostRecent() -> URL? { recents().first }
}


enum PrefsStore {
    private static let key = "preferences.v1"
    static func load() -> Preferences {
        guard let d = UserDefaults.standard.data(forKey: key) else { return Preferences() }
        return Preferences.decode(d)
    }
    static func save(_ p: Preferences) { UserDefaults.standard.set(p.encoded(), forKey: key) }
}
