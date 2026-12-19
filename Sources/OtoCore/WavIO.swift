import Foundation

public struct WavInfo: Equatable {
    public var isFloat: Bool
    public var channels: Int
    public var sampleRate: Int
    public var bits: Int
    public var blockAlign: Int
    public var dataOffset: Int
    public var dataLength: Int
    public var fmtChunk: [UInt8]      // chunk "fmt " completo (cabecera + cuerpo + relleno)
    public var frameCount: Int { blockAlign > 0 ? dataLength / blockAlign : 0 }
}

/// E/S mínima de WAV PCM (8/16/24/32 bits) y float32, sin AVFoundation, para poder probarla en CI.
public enum WavIO {
    private static func le16(_ b: [UInt8], _ o: Int) -> Int { Int(b[o]) | Int(b[o + 1]) << 8 }
    private static func le32(_ b: [UInt8], _ o: Int) -> Int { le16(b, o) | le16(b, o + 2) << 16 }
    private static func tag(_ b: [UInt8], _ o: Int) -> String { String(decoding: b[o..<o + 4], as: UTF8.self) }

    public static func parse(_ d: Data) -> WavInfo? { parse(bytes: [UInt8](d)) }

    static func parse(bytes b: [UInt8]) -> WavInfo? {
        guard b.count >= 12, tag(b, 0) == "RIFF", tag(b, 8) == "WAVE" else { return nil }
        var pos = 12
        var info: WavInfo? = nil
        while pos + 8 <= b.count {
            let id = tag(b, pos)
            let size = le32(b, pos + 4)
            let body = pos + 8
            if id == "fmt " {
                guard size >= 16, body + size <= b.count else { return nil }
                var t = le16(b, body)
                if t == 0xFFFE, size >= 26 { t = le16(b, body + 24) }
                guard t == 1 || t == 3 else { return nil }
                let end = min(b.count, body + size + (size & 1))
                info = WavInfo(isFloat: t == 3, channels: le16(b, body + 2), sampleRate: le32(b, body + 4),
                               bits: le16(b, body + 14), blockAlign: le16(b, body + 12),
                               dataOffset: 0, dataLength: 0, fmtChunk: Array(b[pos..<end]))
            } else if id == "data" {
                guard var i = info, i.channels > 0, i.blockAlign > 0 else { return nil }
                i.dataOffset = body
                i.dataLength = min(size, b.count - body)
                i.dataLength -= i.dataLength % i.blockAlign
                let okBits = i.isFloat ? i.bits == 32 : [8, 16, 24, 32].contains(i.bits)
                return okBits ? i : nil
            }
            pos = body + size + (size & 1)
        }
        return nil
    }

    private static func u32(_ v: Int) -> [UInt8] { [UInt8(v & 255), UInt8((v >> 8) & 255), UInt8((v >> 16) & 255), UInt8((v >> 24) & 255)] }

    private static func assemble(fmtChunk: [UInt8], data: [UInt8]) -> Data {
        var out: [UInt8] = Array("RIFF".utf8)
        out += u32(4 + fmtChunk.count + 8 + data.count + (data.count & 1))
        out += Array("WAVE".utf8) + fmtChunk + Array("data".utf8) + u32(data.count) + data
        if data.count & 1 == 1 { out.append(0) }
        return Data(out)
    }

    /// Conserva las muestras [start, end] (ambas inclusivas, como `snack crop`). end < 0 = hasta el final.
    public static func crop(_ d: Data, start: Int, end: Int) -> Data? {
        let b = [UInt8](d)
        guard let i = parse(bytes: b), i.frameCount > 0 else { return nil }
        let s = max(0, start)
        let e = min(end < 0 ? i.frameCount - 1 : end, i.frameCount - 1)
        guard s <= e else { return nil }
        let a = i.dataOffset + s * i.blockAlign
        let z = i.dataOffset + (e + 1) * i.blockAlign
        return assemble(fmtChunk: i.fmtChunk, data: Array(b[a..<z]))
    }

    /// Muestras intercaladas normalizadas a -1...1.
    public static func decode(_ d: Data) -> (WavInfo, [Float])? {
        let b = [UInt8](d)
        guard let i = parse(bytes: b) else { return nil }
        let bytes = i.bits / 8
        let n = i.dataLength / bytes
        var out = [Float](repeating: 0, count: n)
        var o = i.dataOffset
        for k in 0..<n {
            switch (i.isFloat, i.bits) {
            case (true, _):
                out[k] = Float(bitPattern: UInt32(le32(b, o)))
            case (_, 8): out[k] = (Float(b[o]) - 128) / 128
            case (_, 16): out[k] = Float(Int16(truncatingIfNeeded: le16(b, o))) / 32768
            case (_, 24):
                var v = Int(b[o]) | Int(b[o + 1]) << 8 | Int(b[o + 2]) << 16
                if v & 0x800000 != 0 { v -= 0x1000000 }
                out[k] = Float(v) / 8388608
            default: out[k] = Float(Int32(truncatingIfNeeded: le32(b, o))) / 2147483648
            }
            o += bytes
        }
        return (i, out)
    }

    public static func encode(samples: [Float], channels: Int, sampleRate: Int, bits: Int, isFloat: Bool) -> Data {
        let bytes = bits / 8
        let blockAlign = channels * bytes
        var fmt: [UInt8] = Array("fmt ".utf8) + u32(16)
        fmt += [UInt8(isFloat ? 3 : 1), 0, UInt8(channels & 255), UInt8(channels >> 8)]
        fmt += u32(sampleRate) + u32(sampleRate * blockAlign) + [UInt8(blockAlign & 255), UInt8(blockAlign >> 8), UInt8(bits & 255), UInt8(bits >> 8)]
        var data: [UInt8] = []
        data.reserveCapacity(samples.count * bytes)
        for s in samples {
            switch (isFloat, bits) {
            case (true, _): data += u32(Int(s.bitPattern))
            case (_, 8): data.append(UInt8(max(0, min(255, Int((s * 128).rounded()) + 128))))
            case (_, 16):
                let v = max(-32768, min(32767, Int((s * 32768).rounded())))
                data += [UInt8(v & 255), UInt8((v >> 8) & 255)]
            case (_, 24):
                let v = max(-8388608, min(8388607, Int((s * 8388608).rounded())))
                data += [UInt8(v & 255), UInt8((v >> 8) & 255), UInt8((v >> 16) & 255)]
            default:
                let v = max(-2147483648, min(2147483647, Int((Double(s) * 2147483648).rounded())))
                data += u32(v & 0xFFFFFFFF)
            }
        }
        return assemble(fmtChunk: fmt, data: data)
    }

    /// Estéreo -> mono por promedio de canales (`snack convert -channels Mono`). nil si ya es mono o no es válido.
    public static func toMono(_ d: Data) -> Data? {
        guard let (i, x) = decode(d), i.channels > 1 else { return nil }
        let n = x.count / i.channels
        var m = [Float](repeating: 0, count: n)
        let inv = 1 / Float(i.channels)
        for k in 0..<n { var s: Float = 0; for c in 0..<i.channels { s += x[k * i.channels + c] }; m[k] = s * inv }
        return encode(samples: m, channels: 1, sampleRate: i.sampleRate, bits: i.bits, isFloat: i.isFloat)
    }

    /// Quita la componente continua con el filtro IIR de SetParam: b = [0.99, -0.99], a = [1, -0.99].
    public static func removeDC(_ d: Data) -> Data? {
        guard let (i, x) = decode(d) else { return nil }
        var y = x
        for c in 0..<i.channels {
            var xp = 0.0, yp = 0.0
            var k = c
            while k < x.count {
                let xn = Double(x[k])
                let yn = 0.99 * xn - 0.99 * xp + 0.99 * yp
                y[k] = Float(yn)
                xp = xn; yp = yn
                k += i.channels
            }
        }
        return encode(samples: y, channels: i.channels, sampleRate: i.sampleRate, bits: i.bits, isFloat: i.isFloat)
    }
}
