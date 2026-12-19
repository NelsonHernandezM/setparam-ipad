import Foundation

public struct Peak: Equatable {
    public var min: Float
    public var max: Float
    public init(min: Float, max: Float) { self.min = min; self.max = max }
}

/// Pirámide min/max para dibujar formas de onda largas sin recorrer todas las muestras.
/// Nivel 0: bloques de 32 muestras; cada nivel siguiente duplica el bloque. Los resultados son exactos
/// (los bordes parciales se leen de las muestras originales).
public struct WaveformPyramid {
    public static let baseBlock = 32
    public let sampleCount: Int
    private let raw: [Float]
    private let levels: [[Float]]   // por bloque: [min, max] intercalados

    public init(samples: [Float]) {
        raw = samples
        sampleCount = samples.count
        var lv0: [Float] = []
        let b = WaveformPyramid.baseBlock
        let n = (samples.count + b - 1) / b
        lv0.reserveCapacity(n * 2)
        for blk in 0..<n {
            let lo = blk * b
            let hi = Swift.min(lo + b, samples.count)
            var mn = Float.infinity, mx = -Float.infinity
            for i in lo..<hi {
                let v = samples[i]
                if v < mn { mn = v }
                if v > mx { mx = v }
            }
            lv0.append(mn); lv0.append(mx)
        }
        var all: [[Float]] = [lv0]
        while let last = all.last, last.count / 2 > 1 {
            let m = last.count / 2
            var next: [Float] = []
            next.reserveCapacity(((m + 1) / 2) * 2)
            var j = 0
            while j < m {
                var mn = last[2 * j], mx = last[2 * j + 1]
                if j + 1 < m {
                    mn = Swift.min(mn, last[2 * (j + 1)])
                    mx = Swift.max(mx, last[2 * (j + 1) + 1])
                }
                next.append(mn); next.append(mx)
                j += 2
            }
            all.append(next)
        }
        levels = all
    }

    /// Valores min/max de cada uno de los `buckets` tramos entre las muestras [from, to).
    public func peaks(from s0: Int, to s1: Int, buckets: Int) -> [Peak] {
        guard buckets > 0, sampleCount > 0 else { return [] }
        let total = Swift.max(1, s1 - s0)
        let per = Double(total) / Double(buckets)
        var level = -1
        if per >= 64 {
            level = Swift.max(0, Int(log2(per / Double(WaveformPyramid.baseBlock))) - 1)
            level = Swift.min(level, levels.count - 1)
        }
        var out: [Peak] = []
        out.reserveCapacity(buckets)
        for i in 0..<buckets {
            var a = s0 + Int(Double(i) * per)
            var b = s0 + Int(Double(i + 1) * per)
            if b <= a { b = a + 1 }
            a = Swift.max(0, Swift.min(a, sampleCount))
            b = Swift.max(0, Swift.min(b, sampleCount))
            if b <= a { out.append(Peak(min: 0, max: 0)); continue }
            var mn = Float.infinity, mx = -Float.infinity
            if level < 0 {
                for k in a..<b { let v = raw[k]; if v < mn { mn = v }; if v > mx { mx = v } }
            } else {
                let block = WaveformPyramid.baseBlock << level
                let lv = levels[level]
                var k = a
                while k < b && k % block != 0 {
                    let v = raw[k]; if v < mn { mn = v }; if v > mx { mx = v }; k += 1
                }
                while k + block <= b {
                    let bi = k / block
                    mn = Swift.min(mn, lv[2 * bi]); mx = Swift.max(mx, lv[2 * bi + 1])
                    k += block
                }
                while k < b {
                    let v = raw[k]; if v < mn { mn = v }; if v > mx { mx = v }; k += 1
                }
            }
            out.append(Peak(min: mn, max: mx))
        }
        return out
    }
}
