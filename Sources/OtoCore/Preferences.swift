import Foundation

/// Preferencias de la app. Los valores por defecto son los de SetParam 4.0-b170506 (globalVar.tcl / setParam.tcl)
/// salvo las tres que pidió el usuario: reproducción por defecto = Ctrl+F5, setE = -1 y setS = 0.
/// Estructura plana a propósito: `decode` mezcla lo guardado con los valores por defecto, así que añadir
/// campos en versiones futuras no pierde los ajustes existentes.
public struct Preferences: Codable, Equatable {
    // — Edición (menú Options) —
    public var setS: Int = 0              // CAMBIADO (original 1): al mover Left Blank, mantener posiciones relativas
    public var setE: Int = -1             // CAMBIADO (original 1): Right Blank desde Left Blank
    public var setP: Int = 1
    public var minusO: Bool = false
    public var blankBroom: Bool = true
    public var cutBlank: Bool = false
    public var timingAdjMode: Bool = false
    public var clickPlayRangeMode: Bool = true
    public var autoFocus: String = "P"    // S, O, P, C, E o none

    // — Reproducción —
    public var playPresets: [PlayPreset] = PlayRange.factoryPresets
    public var defaultPlayPreset: Int = PlayRange.defaultPresetIndex   // CAMBIADO: Ctrl+F5 (índice 4)
    public var uttTempo: Int = 100
    public var uttPreCount: Int = 3
    public var uttMix: Double = 0.5
    public var sampleRate: Int = 44100

    // — Archivo —
    public var autoBackupMinutes: Int = 5
    public var undoLimitMB: Int = 50
    public var waveFileExt: String = "wav"
    public var dirHistoryMax: Int = 30
    public var writeShiftJIS: Bool = false          // decisión del proyecto: UTF-8 por defecto

    // — Vista —
    public var showWhole: Bool = true
    public var playbackGainDB: Double = 0    // 0...24 dB, solo al escuchar; no toca los wavs
    public var mixWithOthers: Bool = true    // no pausar la música de otras apps al reproducir
    public var toolbarOrder: [String] = []   // vacío = orden por defecto
    public var lockOthers: Bool = false      // solo se puede arrastrar Left Blank (S)
    public var hideBottom: Bool = false      // oculta campos de parámetros y tabla
    public var waveScale: Int = 32768
    public var zoomRate: Int = 100
    public var timeUnitBar: Bool = false            // "Sec." o "Bar"
    public var bpm: Double = 120
    public var bpmOffset: Double = 0
    public var showSpec: Bool = false
    public var showPow: Bool = false
    public var showF0: Bool = false

    // — Espectrograma —
    public var specTopFreq: Int = 8000
    public var specFFTLen: Int = 512
    public var specWinLen: Int = 128
    public var specWindow: String = "Hamming"
    public var specPreemph: Double = 0.97
    public var specColorMap: String = "grey"
    public var specContrast: Int = 0
    public var specBrightness: Int = 0

    // — Potencia —
    public var powFrameLength: Double = 0.02
    public var powWindow: String = "Hanning"
    public var powPreemph: Double = 0.97
    public var powWindowLength: Double = 0.01

    // — F0 —
    public var f0Method: String = "ESPS"            // en iPad se usa estimador propio (ver docs)
    public var f0FrameLength: Double = 0.01
    public var f0WindowLength: Double = 0.01
    public var f0Max: Double = 800
    public var f0Min: Double = 60
    public var f0ShowMax: Double = 400
    public var f0ShowMin: Double = 60
    public var f0Unit: String = "semitone"
    public var f0FixShowRange: Bool = true

    // — Corrección en cruce por cero (pZeroCross) —
    public var zeroCrossS: Bool = true
    public var zeroCrossC: Bool = true
    public var zeroCrossE: Bool = true
    public var zeroCrossP: Bool = true
    public var zeroCrossO: Bool = true

    public init() {}

    public var editSettings: EditSettings {
        var e = EditSettings()
        e.setS = setS; e.setE = setE; e.setP = setP; e.minusO = minusO; e.blankBroom = blankBroom
        return e
    }

    // MARK: persistencia

    public func encoded() -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        return (try? enc.encode(self)) ?? Data()
    }

    /// Mezcla lo guardado con los valores por defecto (campos ausentes -> defecto; campos corruptos -> defecto global).
    public static func decode(_ data: Data) -> Preferences {
        guard let saved = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let dd = try? JSONEncoder().encode(Preferences()),
              var dict = (try? JSONSerialization.jsonObject(with: dd)) as? [String: Any] else { return Preferences() }
        for (k, v) in saved where dict[k] != nil { dict[k] = v }
        guard let merged = try? JSONSerialization.data(withJSONObject: dict),
              let p = try? JSONDecoder().decode(Preferences.self, from: merged) else { return Preferences() }
        return p
    }
}
