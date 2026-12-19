import Foundation

public struct EntryChange: Equatable {
    public var line: Int          // índice en OtoFile.lines
    public var before: Params
    public var after: Params
    public init(line: Int, before: Params, after: Params) {
        self.line = line; self.before = before; self.after = after
    }
}

/// Cambio estructural (duplicar/borrar fila, cambiar alias): se guardan las líneas completas, como el `pushUndo all` del original.
public struct LinesChange: Equatable {
    public var before: [OtoLine]
    public var after: [OtoLine]
    public init(before: [OtoLine], after: [OtoLine]) { self.before = before; self.after = after }
}

public struct UndoRecord: Equatable {
    public var label: String
    public var changes: [EntryChange]
    public var lines: LinesChange?
    public init(label: String, changes: [EntryChange], lines: LinesChange? = nil) {
        self.label = label; self.changes = changes; self.lines = lines
    }
    fileprivate var weight: Int { 100 + 80 * changes.count + (lines.map { ($0.before.count + $0.after.count) * 8 } ?? 0) }
}

/// Historial de deshacer/rehacer. El límite se expresa en MB como `undoLimit` de SetParam (aproximado:
/// el original mide caracteres de su pila; aquí ~80 bytes por celda cambiada).
public final class UndoHistory {
    public private(set) var undoStack: [UndoRecord] = []
    public private(set) var redoStack: [UndoRecord] = []
    public var limitMB: Int

    public init(limitMB: Int = 50) { self.limitMB = limitMB }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public func record(_ r: UndoRecord) {
        guard r.lines != nil || r.changes.contains(where: { $0.before != $0.after }) else { return }
        undoStack.append(r)
        redoStack.removeAll()
        var total = undoStack.reduce(0) { $0 + $1.weight }
        let cap = Swift.max(1, limitMB) * 1_000_000
        while total > cap, undoStack.count > 1 {
            total -= undoStack.removeFirst().weight
        }
    }

    public func popUndo() -> UndoRecord? {
        guard let r = undoStack.popLast() else { return nil }
        redoStack.append(r)
        return r
    }

    public func popRedo() -> UndoRecord? {
        guard let r = redoStack.popLast() else { return nil }
        undoStack.append(r)
        return r
    }

    public func clear() { undoStack.removeAll(); redoStack.removeAll() }
}
