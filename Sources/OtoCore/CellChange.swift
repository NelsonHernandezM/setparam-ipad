import Foundation

/// "Change The Values in the Selection" (Ctrl+M), port de doChangeCell.
public enum CellChangeMode: Int { case set = 0, add = 1, subtract = -1, toInteger = 2 }
public enum CellRestriction: Int { case none = 1, equal = 2, atLeast = 3, atMost = 4 }

public enum CellChange {
    /// Devuelve el nuevo valor, o nil si la celda se omite por la restricción / valor vacío.
    public static func apply(current: Double, mode: CellChangeMode, value: Double?,
                             restriction: CellRestriction, restrictionValue: Double?) -> Double? {
        if let r = restrictionValue {
            switch restriction {
            case .equal: if current != r { return nil }
            case .atLeast: if current < r { return nil }
            case .atMost: if current > r { return nil }
            case .none: break
            }
        }
        switch mode {
        case .set: return cut3(value ?? 0)
        case .add:
            guard let v = value else { return nil }
            return cut3(current + v)
        case .subtract:
            guard let v = value else { return nil }
            return cut3(current - v)
        case .toInteger: return cut3(current.rounded(.towardZero))
        }
    }
}
