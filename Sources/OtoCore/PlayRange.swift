import Foundation

/// Posiciones usables como inicio/fin de un rango de reproducción (0..6 como en SetParam).
public enum PlayPos: Int, CaseIterable, Codable {
    case fileHead = 0, S = 1, O = 2, P = 3, C = 4, E = 5, fileTail = 6
}

public struct PlayPreset: Equatable, Codable {
    public var start: PlayPos
    public var end: PlayPos
    public init(start: PlayPos, end: PlayPos) { self.start = start; self.end = end }
}

public enum PlayRange {
    /// Ctrl+F1..F5 con los valores de fábrica de SetParam (globalVar.tcl, setPlayRange,N,*).
    public static let factoryPresets: [PlayPreset] = [
        PlayPreset(start: .fileHead, end: .S),
        PlayPreset(start: .S, end: .O),
        PlayPreset(start: .S, end: .P),
        PlayPreset(start: .S, end: .C),
        PlayPreset(start: .S, end: .E),
    ]

    /// Preset por defecto de ESTA app: el de Ctrl+F5 (Left Blank -> Right Blank).
    public static let defaultPresetIndex = 4

    public static func seconds(_ p: PlayPos, s: Params, sndLength: Double) -> Double {
        switch p {
        case .fileHead: return 0
        case .S: return s.S
        case .O: return s.O
        case .P: return s.P
        case .C: return s.C
        case .E: return s.E
        case .fileTail: return sndLength
        }
    }

    /// Rango de muestras [start, end). Como `int(sampleRate * sec)` del original. nil si queda vacío.
    public static func sampleRange(_ preset: PlayPreset, s: Params, sndLength: Double,
                                   sampleRate: Double, sampleCount: Int) -> (start: Int, end: Int)? {
        let a = Int(sampleRate * seconds(preset.start, s: s, sndLength: sndLength))
        let bRaw = preset.end == .fileTail ? sampleCount : Int(sampleRate * seconds(preset.end, s: s, sndLength: sndLength))
        let start = Swift.max(0, Swift.min(a, sampleCount))
        let end = Swift.max(0, Swift.min(bRaw, sampleCount))
        return end > start ? (start, end) : nil
    }

    /// Toque en la forma de onda (clickPlayRange): reproduce entre el parámetro más cercano a la izquierda
    /// y el más cercano a la derecha del punto tocado. Devuelve segundos.
    public static func clickRange(at sec: Double, s: Params, sndLength: Double) -> (start: Double, end: Double) {
        var ldis = sec, rdis = sndLength - sec
        var left = 0.0, right = sndLength
        for k in [ParamKind.S, .C, .E, .P, .O] {
            let p = s[k]
            if p < sec && sec - p < ldis { ldis = sec - p; left = p }
            if sec < p && p - sec < rdis { rdis = p - sec; right = p }
        }
        return (left, right)
    }

    /// Botón central sobre un marcador (playRange "" S / S kind).
    public static func middleClickPreset(_ kind: ParamKind) -> PlayPreset {
        switch kind {
        case .S: return PlayPreset(start: .fileHead, end: .S)
        case .O: return PlayPreset(start: .S, end: .O)
        case .P: return PlayPreset(start: .S, end: .P)
        case .C: return PlayPreset(start: .S, end: .C)
        case .E: return PlayPreset(start: .S, end: .E)
        }
    }
}
