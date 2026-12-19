import SwiftUI
import OtoCore

/// Edición avanzada (H5): celdas, Ctrl+M, copiar/pegar, duplicar/borrar, búsqueda y navegación por wav.
extension BankModel {
    // MARK: utilidades

    func refreshRow() {
        if let s = selected, let u = entryParams(s), let snd = sound { row = ParamRow(u: u, sndLength: snd.duration) }
    }

    /// Registra un cambio ya aplicado a `file` y actualiza estado (deshacer, borrador, vistas).
    func finishEdit(label: String, changes: [EntryChange], lines: LinesChange? = nil, refreshRow doRefresh: Bool = true) {
        history.record(UndoRecord(label: label, changes: changes, lines: lines))
        refreshUndoFlags()
        dirty = true
        revision += 1
        saveDraft()
        if doRefresh { refreshRow() }
    }

    func tableRow(_ i: Int) -> TableRow? {
        guard infos.indices.contains(i), let u = entryParams(i) else { return nil }
        return TableRow(wav: infos[i].wav, alias: infos[i].alias, u: u)
    }

    func cellText(_ row: Int, _ col: TableColumn) -> String { tableRow(row)?.text(col) ?? "" }

    var selectionRect: CellRect? {
        guard let a = cellAnchor, let b = cellCursor else { return nil }
        return CellRect(a, b)
    }

    // MARK: selección

    func tapCell(_ row: Int, _ col: Int) {
        editingCell = nil
        if extendSelection, cellAnchor != nil {
            cellCursor = CellPos(row: row, col: col)
            return
        }
        cellAnchor = CellPos(row: row, col: col)
        cellCursor = cellAnchor
        if selected != row { select(row, keepCells: true) }
    }

    // MARK: Ctrl+M

    func changeCells(mode: CellChangeMode, value: Double?, restriction: CellRestriction, restrictionValue: Double?) {
        guard let rect = selectionRect else { return }
        let lo = max(1, rect.c0), hi = min(5, rect.c1)
        guard lo <= hi else { status = "Selecciona celdas numéricas."; return }
        var changes: [EntryChange] = []
        for r in rect.r0...rect.r1 {
            guard infos.indices.contains(r) else { continue }
            let line = infos[r].line
            guard case .entry(var e) = file.lines[line] else { continue }
            let before = e.u
            for c in lo...hi {
                guard let k = TableColumn(rawValue: c)?.kind else { continue }
                if let nv = CellChange.apply(current: e.u[k], mode: mode, value: value,
                                             restriction: restriction, restrictionValue: restrictionValue) {
                    e.u[k] = nv
                }
            }
            if e.u != before {
                file.lines[line] = .entry(e)
                changes.append(EntryChange(line: line, before: before, after: e.u))
            }
        }
        finishEdit(label: "Change about selected cells", changes: changes)
        status = "\(changes.count) filas modificadas"
    }

    // MARK: copiar y pegar

    func copySelection(separator: String = ",") {
        guard let rect = selectionRect else { return }
        let rows = (rect.r0...rect.r1).compactMap { tableRow($0) }
        guard !rows.isEmpty else { return }
        let local = CellRect(r0: 0, r1: rows.count - 1, c0: rect.c0, c1: rect.c1)
        UIPasteboard.general.string = TableOps.copyText(rows: rows, rect: local, separator: separator)
        status = "Copiado"
    }

    func pasteSelection(separator: String = ",") {
        guard let sel = selectionRect, let text = UIPasteboard.general.string, !text.isEmpty else { return }
        let clip = TableOps.parseClipboard(text, separator: separator)
        let region = TableOps.pasteRegion(selection: sel, clip: clip, rowCount: infos.count)
        applyCellValues(TableOps.pasteValues(clip: clip, region: region), label: "Paste")
    }

    /// Escribe valores de celda (números en ms o alias). Las celdas de wav no se editan.
    func applyCellValues(_ values: [(pos: CellPos, text: String)], label: String) {
        let beforeLines = file.lines
        var changes: [EntryChange] = []
        var aliasChanged = false
        for (pos, text) in values {
            guard infos.indices.contains(pos.row), let col = TableColumn(rawValue: pos.col) else { continue }
            let line = infos[pos.row].line
            guard case .entry(var e) = file.lines[line] else { continue }
            let before = e.u
            switch col {
            case .wav: continue
            case .alias:
                if e.alias != text { e.alias = text; aliasChanged = true }
            default:
                let t = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
                guard let v = Double(t), v.isFinite, let k = col.kind else { continue }
                e.u[k] = cut3(v)
            }
            file.lines[line] = .entry(e)
            if e.u != before { changes.append(EntryChange(line: line, before: before, after: e.u)) }
        }
        if aliasChanged {
            rebuildInfos()
            finishEdit(label: label, changes: [], lines: LinesChange(before: beforeLines, after: file.lines))
        } else {
            finishEdit(label: label, changes: changes)
        }
    }

    func setCellText(_ pos: CellPos, _ text: String) {
        editingCell = nil
        applyCellValues([(pos, text)], label: "Edit cell")
    }

    // MARK: duplicar y borrar fila

    func duplicateRow() {
        guard let rect = selectionRect, let sel = selected, infos.indices.contains(sel) else { return }
        guard rect.height == 1 else { status = "Selecciona celdas de una sola fila para duplicar."; return }
        let before = file.lines
        guard file.duplicateEntry(line: infos[sel].line) != nil else { return }
        rebuildInfos()
        finishEdit(label: "Duplicate parameter row", changes: [], lines: LinesChange(before: before, after: file.lines))
        status = "Fila duplicada (\(infos.count) entradas)"
    }

    func deleteRow() {
        guard let rect = selectionRect, let sel = selected, infos.indices.contains(sel) else { return }
        guard rect.height == 1 else { status = "Selecciona celdas de una sola fila para borrar."; return }
        let before = file.lines
        guard file.deleteEntry(line: infos[sel].line) else {
            status = "No se puede borrar: es la única entrada de ese wav."
            return
        }
        rebuildInfos()
        finishEdit(label: "Delete parameter row", changes: [], lines: LinesChange(before: before, after: file.lines), refreshRow: false)
        if infos.isEmpty { selected = nil; row = nil; return }
        select(min(sel, infos.count - 1))
        status = "Fila borrada (\(infos.count) entradas)"
    }

    // MARK: búsqueda (Ctrl+F / Ctrl+G / Ctrl+Shift+G)

    func find(forward: Bool) {
        guard !searchKeyword.isEmpty, !infos.isEmpty else { return }
        let rows = (0..<infos.count).compactMap { tableRow($0) }
        let from = cellCursor ?? CellPos(row: selected ?? 0, col: 0)
        guard let hit = TableOps.find(rows: rows, keyword: searchKeyword, full: searchFull, from: from, forward: forward) else {
            searchMessage = "No se encontró \"\(searchKeyword)\"."
            return
        }
        searchMessage = nil
        cellAnchor = hit; cellCursor = hit
        select(hit.row, keepCells: true)
    }

    // MARK: navegación por wav (Alt+Abajo / Alt+Arriba)

    func selectNextWav() {
        guard let s = selected, infos.indices.contains(s) else { return }
        if let i = (s + 1..<infos.count).first(where: { infos[$0].wav != infos[s].wav }) { select(i) }
    }

    func selectPreviousWav() {
        guard let s = selected, infos.indices.contains(s) else { return }
        guard let prev = (0..<s).last(where: { infos[$0].wav != infos[s].wav }) else { return }
        let range = TableOps.sameWavRange(wavs: infos.map { $0.wav }, around: prev)
        select(range.lowerBound)
    }
}
