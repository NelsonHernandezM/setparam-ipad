import Foundation

/// Orden y número de columna = columnas de `paramU` en SetParam (1..5).
public enum ParamKind: Int, CaseIterable {
    case S = 1   // Offset / Left Blank
    case O = 2   // Overlap
    case P = 3   // Preutterance
    case C = 4   // Consonant
    case E = 5   // Cutoff / Right Blank
}

public struct Params: Equatable {
    public var S: Double, O: Double, P: Double, C: Double, E: Double
    public init(S: Double = 0, O: Double = 0, P: Double = 0, C: Double = 0, E: Double = 0) {
        self.S = S; self.O = O; self.P = P; self.C = C; self.E = E
    }
    public subscript(_ k: ParamKind) -> Double {
        get {
            switch k { case .S: return S; case .O: return O; case .P: return P; case .C: return C; case .E: return E }
        }
        set {
            switch k { case .S: S = newValue; case .O: O = newValue; case .P: P = newValue; case .C: C = newValue; case .E: E = newValue }
        }
    }
}

/// `cut3` de SetParam: trunca (hacia cero) a 3 decimales. El `+ 0.0` normaliza -0.0.
public func cut3(_ v: Double) -> Double { ((v * 1000.0).rounded(.towardZero) / 1000.0) + 0.0 }
/// `cut6` de SetParam: trunca a 6 decimales.
public func cut6(_ v: Double) -> Double { ((v * 1_000_000.0).rounded(.towardZero) / 1_000_000.0) + 0.0 }

/// Opciones que afectan a la edición (valores por defecto de ESTA app, no los del original).
public struct EditSettings: Equatable {
    /// 0 = al mover Left Blank, los demás parámetros se modifican para mantener posiciones relativas.
    /// 1 = los demás conservan su posición en el wav.
    public var setS: Int = 0
    /// -1 = Right Blank desde Left Blank (valor negativo). 1 = desde el final del archivo.
    public var setE: Int = -1
    /// 1 = (original) Preutterance no mueve a los demás. 0 = mantiene posiciones relativas.
    public var setP: Int = 1
    /// Permitir Overlap negativo.
    public var minusO: Bool = false
    /// Left/Right Blank tienen prioridad y empujan a los demás parámetros.
    public var blankBroom: Bool = true
    public init() {}
}
