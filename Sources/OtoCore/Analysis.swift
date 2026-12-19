import Foundation

/// Análisis de señal para los paneles de espectrograma, potencia y F0 (H7). Todo en Swift puro para poder
/// probarlo en CI. Sustituye a Snack/ESPS del original: los valores no son idénticos bit a bit.
public enum Analysis {
    public enum WindowKind: String { case hamming = "Hamming", hanning = "Hanning", bartlett = "Bartlett", blackman = "Blackman", rectangle = "Rectangle" }

    public static func kind(_ name: String) -> WindowKind {
        WindowKind(rawValue: name) ?? WindowKind(rawValue: name.capitalized) ?? .hamming
    }

    public static func window(_ kind: WindowKind, length n: Int) -> [Double] {
        guard n > 1 else { return [Double](repeating: 1, count: max(n, 0)) }
        let d = Double(n - 1)
        return (0..<n).map { i in
            let x = Double(i)
            switch kind {
            case .hamming: return 0.54 - 0.46 * cos(2 * .pi * x / d)
            case .hanning: return 0.5 - 0.5 * cos(2 * .pi * x / d)
            case .bartlett: return 1 - abs(2 * x / d - 1)
            case .blackman: return 0.42 - 0.5 * cos(2 * .pi * x / d) + 0.08 * cos(4 * .pi * x / d)
            case .rectangle: return 1
            }
        }
    }

    public static func preEmphasis(_ x: [Float], _ a: Double) -> [Float] {
        guard a != 0, !x.isEmpty else { return x }
        var y = x
        let f = Float(a)
        for i in stride(from: x.count - 1, to: 0, by: -1) { y[i] = x[i] - f * x[i - 1] }
        return y
    }

    /// FFT radix-2 en sitio. re.count debe ser potencia de 2.
    public static func fft(_ re: inout [Double], _ im: inout [Double]) {
        let n = re.count
        guard n > 1, n & (n - 1) == 0 else { return }
        var j = 0
        for i in 1..<n {
            var bit = n >> 1
            while j & bit != 0 { j ^= bit; bit >>= 1 }
            j ^= bit
            if i < j { re.swapAt(i, j); im.swapAt(i, j) }
        }
        var len = 2
        while len <= n {
            let ang = -2 * Double.pi / Double(len)
            let wr = cos(ang), wi = sin(ang)
            var i = 0
            while i < n {
                var cr = 1.0, ci = 0.0
                for k in 0..<(len / 2) {
                    let a = i + k, b = i + k + len / 2
                    let tr = re[b] * cr - im[b] * ci
                    let ti = re[b] * ci + im[b] * cr
                    re[b] = re[a] - tr; im[b] = im[a] - ti
                    re[a] += tr; im[a] += ti
                    let ncr = cr * wr - ci * wi
                    ci = cr * wi + ci * wr
                    cr = ncr
                }
                i += len
            }
            len <<= 1
        }
    }

    // MARK: espectrograma

    public struct Spectrogram {
        public var frames: Int
        public var bins: Int
        public var hop: Int
        public var rate: Double
        public var binHz: Double
        public var db: [Float]        // frames * bins, el bin 0 es la frecuencia más baja
        public var maxDB: Float
    }

    public static func spectrogram(_ x: [Float], rate: Double, fftLen: Int, winLen: Int, window: WindowKind,
                                   preemph: Double, topFreq: Double, hop: Int) -> Spectrogram? {
        guard !x.isEmpty, rate > 0, hop > 0, winLen > 1 else { return nil }
        var n = 2
        while n < fftLen { n <<= 1 }
        let wl = min(winLen, n)
        let w = window_(window, wl)
        let y = preEmphasis(x, preemph)
        let nyquist = rate / 2
        let bins = max(1, min(n / 2, Int(Double(n) / rate * min(topFreq, nyquist))))
        let frames = max(1, (x.count + hop - 1) / hop)
        var out = [Float](repeating: 0, count: frames * bins)
        var re = [Double](repeating: 0, count: n), im = [Double](repeating: 0, count: n)
        var maxDB: Float = -.infinity
        for f in 0..<frames {
            let start = f * hop - wl / 2
            for i in 0..<n { re[i] = 0; im[i] = 0 }
            for i in 0..<wl {
                let k = start + i
                if k >= 0 && k < y.count { re[i] = Double(y[k]) * w[i] }
            }
            fft(&re, &im)
            for b in 0..<bins {
                let p = (re[b] * re[b] + im[b] * im[b]) / Double(wl * wl)
                let v = Float(10 * log10(max(p, 1e-12)))
                out[f * bins + b] = v
                if v > maxDB { maxDB = v }
            }
        }
        return Spectrogram(frames: frames, bins: bins, hop: hop, rate: rate, binHz: rate / Double(n), db: out, maxDB: maxDB)
    }

    private static func window_(_ k: WindowKind, _ n: Int) -> [Double] { window(k, length: n) }

    // MARK: potencia

    public struct Track { public var step: Double; public var values: [Double?] }   // step en segundos; el centro del frame i es i*step

    /// Potencia en dB por frame: 10·log10(Σ w·x² / Σ w).
    public static func power(_ x: [Float], rate: Double, frameLength: Double, windowLength: Double,
                             window: WindowKind, preemph: Double) -> Track {
        let y = preEmphasis(x, preemph)
        let hop = max(1, Int(frameLength * rate))
        let wl = max(2, Int(windowLength * rate))
        let w = window_(window, wl)
        let sw = w.reduce(0, +)
        let frames = max(1, (y.count + hop - 1) / hop)
        var out: [Double?] = []
        out.reserveCapacity(frames)
        for f in 0..<frames {
            let start = f * hop - wl / 2
            var s = 0.0
            for i in 0..<wl {
                let k = start + i
                if k >= 0 && k < y.count { let v = Double(y[k]); s += w[i] * v * v }
            }
            out.append(10 * log10(max(s / sw, 1e-12)))
        }
        return Track(step: Double(hop) / rate, values: out)
    }

    // MARK: F0

    /// Contorno de F0 (Hz) con YIN sobre señal diezmada a ~16 kHz. nil = sin voz.
    public static func f0(_ x: [Float], rate: Double, frameLength: Double, windowLength: Double,
                          fmin: Double, fmax: Double) -> Track {
        let dec = max(1, Int(rate / 16000))
        let r = rate / Double(dec)
        var d = x
        if dec > 1 {
            d = stride(from: 0, to: x.count - dec + 1, by: dec).map { i in
                var s: Float = 0
                for k in 0..<dec { s += x[i + k] }
                return s / Float(dec)
            }
        }
        let hop = max(1, Int(frameLength * r))
        let tauMax = Int(r / max(fmin, 1))
        let win = max(Int(windowLength * r), tauMax)           // YIN necesita ≥ un periodo del F0 mínimo
        let frames = max(1, (d.count + hop - 1) / hop)
        var out: [Double?] = []
        out.reserveCapacity(frames)
        for f in 0..<frames {
            let c = f * hop
            let a = c - win / 2
            let v = Pitch.yin(d, from: a, to: a + win + tauMax, rate: r, fmin: fmin, fmax: fmax)
            out.append(v)
        }
        return Track(step: Double(hop) / r, values: out)
    }

    /// Posición vertical 0...1 (0 = abajo) de un F0 según la unidad y el rango visible.
    public static func f0Position(_ hz: Double, unit: String, showMin: Double, showMax: Double) -> Double {
        guard hz > 0, showMin > 0, showMax > showMin else { return 0 }
        if unit == "semitone" {
            let a = 12 * log2(showMin), b = 12 * log2(showMax)
            return (12 * log2(hz) - a) / (b - a)
        }
        return (hz - showMin) / (showMax - showMin)
    }

    /// Intensidad 0...1 para pintar un valor dB del espectrograma. `range` dB por debajo del máximo es negro/blanco.
    public static func specIntensity(db: Float, maxDB: Float, contrast: Int, brightness: Int) -> Float {
        let range = Float(max(20, 80 - contrast))
        let v = (db - (maxDB - range)) / range + Float(brightness) / 100
        return min(1, max(0, v))
    }
}
