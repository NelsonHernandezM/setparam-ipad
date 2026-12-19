import Foundation

/// Una fila de parámetros: `u` en ms tal como va en oto.ini, `s` en segundos absolutos en el wav.
/// Port de paramU/paramS, u2sec, sec2u y setParam de SetParam 4.0-b170506.
public struct ParamRow: Equatable {
    public var u: Params
    public var s: Params
    public var sndLength: Double

    public init(u: Params, sndLength: Double) {
        self.u = u
        self.sndLength = sndLength
        self.s = ParamRow.uToSec(u, sndLength: sndLength)
    }

    // MARK: conversiones

    /// u2sec: ms (oto.ini) -> segundos absolutos.
    public static func uToSec(_ u: Params, sndLength: Double) -> Params {
        var s = Params()
        s.S = cut6(u.S / 1000.0)
        for k in [ParamKind.O, .P, .C] { s[k] = cut6(u[k] / 1000.0 + s.S) }
        if u.E >= 0 {
            s.E = cut6(sndLength - u.E / 1000.0)
        } else {
            s.E = cut6(u.E / -1000.0 + s.S)
        }
        return s
    }

    /// sec2u para un parámetro. `s.S` debe ser el S ya actualizado.
    public static func secToU(_ kind: ParamKind, sec: Double, s: Params, sndLength: Double, setE: Int) -> Double {
        switch kind {
        case .S: return cut3(sec * 1000.0)
        case .E:
            if setE < 0 { return cut3(-(sec - s.S) * 1000.0) }
            return cut3(sndLength * 1000.0 - sec * 1000.0)
        case .C, .P, .O: return cut3((sec - s.S) * 1000.0)
        }
    }

    /// paramS2paramU: recalcula todo `u` desde `s`.
    public mutating func updateU(setE: Int) {
        u.S = ParamRow.secToU(.S, sec: s.S, s: s, sndLength: sndLength, setE: setE)
        for k in [ParamKind.O, .P, .C, .E] {
            u[k] = ParamRow.secToU(k, sec: s[k], s: s, sndLength: sndLength, setE: setE)
        }
    }

    public mutating func updateS() { s = ParamRow.uToSec(u, sndLength: sndLength) }

    // MARK: setParam

    /// Mueve un parámetro a `x` segundos aplicando las reglas de SetParam.
    /// Devuelve la variación (ms) de S (o de P con setP=0) para propagarla a otras filas del mismo wav (Alt+F1/F3).
    @discardableResult
    public mutating func setParam(_ kind: ParamKind, atSeconds x: Double, settings st: EditSettings) -> Double {
        var sec = x
        if sec > sndLength { sec = sndLength }
        if kind != .O && sec < 0 { sec = 0 }
        var shiftDiff = 0.0

        if kind == .S && st.setS == 0 {
            let old = u.S
            let es = s.E - s.S
            if sec + es > sndLength { sec = sndLength - es }
            u.S = ParamRow.secToU(.S, sec: sec, s: s, sndLength: sndLength, setE: st.setE)
            if u.E >= 0 {
                let diff = u.S - old
                u.E = cut3(u.E - diff + 0.0005)
            }
            updateS()
            shiftDiff = u.S - old
        } else if kind == .P && st.setP == 0 {
            let old = u.P
            let newP = ParamRow.secToU(.P, sec: sec, s: s, sndLength: sndLength, setE: st.setE)
            let diff: Double = newP >= old ? cut3(newP - old + 0.0005) : cut3(newP - old - 0.0005)
            let oldS = u.S
            let oldE = u.E
            if s.E + diff / 1000.0 > sndLength {
                let sec2 = sndLength + s.S - s.E
                u.S = ParamRow.secToU(.S, sec: sec2, s: s, sndLength: sndLength, setE: st.setE)
                if oldE >= 0 { u.E = 0 }
            } else if oldS + diff >= 0 {
                u.S = cut3(oldS + diff)
                if oldE >= 0 { u.E = cut3(oldE - diff) }
            } else {
                u.S = 0
                if oldE >= 0 { u.E = cut3(oldE + oldS) }
            }
            updateS()
            shiftDiff = diff
        } else {
            s[kind] = sec
            clamp(kind, settings: st)
            updateU(setE: st.setE)
        }
        return shiftDiff
    }

    private mutating func clamp(_ kind: ParamKind, settings st: EditSettings) {
        switch kind {
        case .S:
            if s.S < 0 {
                s.S = 0
            } else if st.blankBroom {
                for k in [ParamKind.C, .E, .P] where s.S > s[k] { s[k] = s.S }
                if !st.minusO && s.S > s.O { s.O = s.S }
            } else {
                for k in [ParamKind.C, .E, .P] where s.S > s[k] { s.S = s[k] }
                if !st.minusO && s.S > s.O { s.S = s.O }
            }
        case .E:
            if s.E > sndLength {
                s.E = sndLength
            } else {
                for k in [ParamKind.S, .C, .P, .O] where s.E < s[k] {
                    if st.blankBroom { s[k] = s.E } else { s.E = s[k] }
                }
            }
        case .O:
            if !st.minusO && s.O < s.S {
                s.O = s.S
            } else if s.O > s.C {
                s.O = s.C
            } else if s.O > s.E {
                s.O = s.E
            } else if s.O > sndLength {
                s.O = sndLength
            }
        case .P:
            if s.P < 0 {
                s.P = 0
            } else if s.P < s.S {
                s.P = s.S
            } else if s.P > s.C {
                s.P = s.C
            } else if s.P > s.E {
                s.P = s.E
            } else if s.P > sndLength {
                s.P = sndLength
            }
        case .C:
            if s.C < 0 {
                s.C = 0
            } else {
                for k in [ParamKind.S, .P, .O] where s.C < s[k] { s.C = s[k] }
                if s.C > s.E {
                    s.C = s.E
                } else if s.C > sndLength {
                    s.C = sndLength
                }
            }
        }
    }

    // MARK: cambio de notación de E (changeE)

    /// Convierte E a la notación `newSetE` (1 = desde el final, -1 = desde Left Blank).
    /// `preservePosition=true` mantiene la posición en el wav; `false` solo invierte el signo.
    /// No toca las filas que ya tienen el signo correcto.
    public mutating func convertENotation(to newSetE: Int, preservePosition: Bool) {
        if newSetE >= 0 {
            if u.E >= 0 { return }
            if preservePosition {
                var e = cut3(sndLength * 1000.0 - s.E * 1000.0)
                if e < 0 { e = 0 }
                u.E = e
            } else {
                u.E = -u.E
                s.E = ParamRow.uToSec(u, sndLength: sndLength).E
            }
        } else {
            if u.E < 0 { return }
            if preservePosition {
                u.E = cut3(-(s.E - s.S) * 1000.0)
            } else {
                u.E = -u.E
                s.E = ParamRow.uToSec(u, sndLength: sndLength).E
            }
        }
    }
}
