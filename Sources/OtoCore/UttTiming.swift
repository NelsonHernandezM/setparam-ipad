import Foundation

/// F8 "Utterance timing check": port de playUttTiming/doUttTimingSettings.
/// Pista de clicks (un pulso recortado, repetido) + segmento S..E de cada wav mezclado de modo que
/// la preutterance P caiga justo sobre el último click.
public enum UttTiming {
    public struct Item {
        public var samples: [Float]
        public var S: Int, P: Int, E: Int       // posiciones en muestras
        public init(samples: [Float], S: Int, P: Int, E: Int) { self.samples = samples; self.S = S; self.P = P; self.E = E }
    }

    public struct Result {
        public var samples: [Float]
        public var mixStart: Int      // posición (en la pista) donde empieza el último segmento mezclado
        public var sourceStart: Int   // muestra del wav que corresponde a mixStart (para el cursor)
    }

    public static func beatLength(rate: Double, tempo: Int) -> Int { Int(rate * 60.0 / Double(tempo)) }

    /// Resample lineal (el click de SetParam se mezcla a la frecuencia del proyecto).
    public static func resample(_ x: [Float], from a: Double, to b: Double) -> [Float] {
        guard a != b, !x.isEmpty else { return x }
        let n = Int(Double(x.count) * b / a)
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let p = Double(i) * a / b
            let i0 = Int(p), f = Float(p - Double(i0))
            let v0 = x[min(i0, x.count - 1)], v1 = x[min(i0 + 1, x.count - 1)]
            out[i] = v0 + (v1 - v0) * f
        }
        return out
    }

    /// clickSnd: un pulso (click recortado a `beat` muestras) concatenado `preCount` veces más (total preCount+1 pulsos).
    public static func clickTrack(click: [Float], beat: Int, preCount: Int) -> [Float] {
        var one = Array(click.prefix(beat))
        if one.count < beat { one += [Float](repeating: 0, count: beat - one.count) }
        var t: [Float] = []
        for _ in 0...max(0, preCount) { t += one }
        return t
    }

    public static func build(items: [Item], click: [Float], rate: Double, tempo: Int, preCount: Int, mix: Float) -> Result {
        let beat = beatLength(rate: rate, tempo: tempo)
        let track = clickTrack(click: click, beat: beat, preCount: preCount)
        var out: [Float] = []
        var lastMix = 0, lastS = 0
        for it in items {
            var S = it.S
            let P = it.P
            let sAndP = P - S
            let base = out.count
            var mixStart = preCount * beat - sAndP + base
            if sAndP > beat {
                mixStart = (preCount - 1) * beat + base
                S = P - beat
            } else if sAndP > beat / 2 {
                mixStart = (preCount - 1) * beat + beat / 2 + base
                S = P - beat / 2
            }
            var seg: [Float] = []
            if S < it.E, !it.samples.isEmpty {
                let a = max(0, S), b = min(it.E, it.samples.count - 1)
                if a <= b { seg = Array(it.samples[a...b]) }
            }
            out += track
            if !seg.isEmpty {
                let need = mixStart + seg.count
                if need > out.count { out += [Float](repeating: 0, count: need - out.count) }
                for i in 0..<seg.count {
                    let d = mixStart + i
                    if d < 0 { continue }
                    out[d] = (1 - mix) * out[d] + mix * seg[i]
                }
            }
            lastMix = mixStart; lastS = S
        }
        return Result(samples: out, mixStart: lastMix, sourceStart: lastS)
    }
}
