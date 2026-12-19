import Foundation

public enum Pitch {
    /// F0 (Hz) del tramo x[from..<to] con el método YIN, o nil si no hay voz.
    /// Sustituye al ESPS de Snack, que no existe en iPadOS (los resultados pueden diferir ligeramente).
    public static func yin(_ x: [Float], from: Int, to: Int, rate: Double,
                           fmin: Double = 60, fmax: Double = 800, threshold: Double = 0.15) -> Double? {
        let a = max(0, from), b = min(x.count, to)
        let tauMin = max(2, Int(rate / fmax))
        let tauMax = Int(rate / fmin)
        let w = (b - a) - tauMax
        guard w > tauMin, tauMax > tauMin else { return nil }
        var d = [Double](repeating: 0, count: tauMax + 1)
        x.withUnsafeBufferPointer { p in
            for tau in 1...tauMax {
                var s = 0.0
                for j in 0..<w {
                    let diff = Double(p[a + j] - p[a + j + tau])
                    s += diff * diff
                }
                d[tau] = s
            }
        }
        var cm = [Double](repeating: 1, count: tauMax + 1)
        var run = 0.0
        for tau in 1...tauMax {
            run += d[tau]
            cm[tau] = run > 0 ? d[tau] * Double(tau) / run : 1
        }
        var tau = tauMin
        while tau < tauMax {
            if cm[tau] < threshold {
                while tau + 1 < tauMax && cm[tau + 1] < cm[tau] { tau += 1 }
                var t = Double(tau)
                if tau > 1 && tau < tauMax {
                    let s0 = cm[tau - 1], s1 = cm[tau], s2 = cm[tau + 1]
                    let den = s0 + s2 - 2 * s1
                    if den != 0 { t += (s0 - s2) / (2 * den) }
                }
                return t > 0 ? rate / t : nil
            }
            tau += 1
        }
        return nil
    }
}

public enum ZeroCross {
    /// Mueve `position` (s) al cruce por cero ascendente anterior al máximo de la ventana. Port de doZeroCross.
    /// Ventana inicial ±30 ms; si hay F0 se reduce a 1,5 periodos.
    public static func snap(_ x: [Float], rate: Double, position: Double) -> Double {
        let val = Int(rate * position)
        guard val >= 0, val < x.count, !x.isEmpty else { return position }
        var half = Int(0.06 * rate / 2)
        var st = max(0, val - half)
        var en = min(x.count, val + half)
        guard st < en else { return position }
        if let f0 = Pitch.yin(x, from: st, to: en, rate: rate, fmax: 800), f0 > 0 {
            half = Int(1.5 / f0 * rate / 2)
            st = max(0, val - half)
            en = min(x.count, val + half)
            guard st < en else { return position }
        }
        var maxV = x[st]
        var zc = st, maxZC = st
        var prev: Float = 0
        for i in st..<en {
            let w = x[i]
            if i > st && prev <= 0 && 0 < w { zc = i - 1 }
            if maxV < w { maxV = w; maxZC = zc }
            prev = w
        }
        return Double(maxZC) / rate
    }
}
