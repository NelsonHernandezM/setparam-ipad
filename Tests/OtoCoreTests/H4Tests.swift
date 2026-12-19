import XCTest
@testable import OtoCore

final class H4Tests: XCTestCase {
    func testUserOverridesAndOriginalDefaults() {
        let p = Preferences()
        // las tres preferencias pedidas por el usuario
        XCTAssertEqual(p.setE, -1)
        XCTAssertEqual(p.setS, 0)
        XCTAssertEqual(p.defaultPlayPreset, 4)
        XCTAssertEqual(p.playPresets[p.defaultPlayPreset], PlayPreset(start: .S, end: .E))
        // el resto = valores originales (globalVar.tcl / setParam.tcl)
        XCTAssertEqual(p.setP, 1)
        XCTAssertFalse(p.minusO)
        XCTAssertTrue(p.blankBroom)
        XCTAssertFalse(p.cutBlank)
        XCTAssertFalse(p.timingAdjMode)
        XCTAssertTrue(p.clickPlayRangeMode)
        XCTAssertEqual(p.autoFocus, "P")
        XCTAssertEqual(p.undoLimitMB, 50)
        XCTAssertEqual(p.autoBackupMinutes, 5)
        XCTAssertEqual(p.uttTempo, 100)
        XCTAssertEqual(p.uttPreCount, 3)
        XCTAssertEqual(p.uttMix, 0.5)
        XCTAssertEqual(p.specFFTLen, 512)
        XCTAssertEqual(p.specWinLen, 128)
        XCTAssertEqual(p.specTopFreq, 8000)
        XCTAssertEqual(p.specPreemph, 0.97)
        XCTAssertEqual(p.powFrameLength, 0.02)
        XCTAssertEqual(p.f0Min, 60)
        XCTAssertEqual(p.f0Max, 800)
        XCTAssertEqual(p.bpm, 120)
        XCTAssertEqual(p.waveScale, 32768)
        XCTAssertTrue(p.showWhole)
        XCTAssertFalse(p.showSpec || p.showPow || p.showF0)
        XCTAssertTrue(p.zeroCrossS && p.zeroCrossC && p.zeroCrossE && p.zeroCrossP && p.zeroCrossO)
        XCTAssertEqual(p.playPresets, PlayRange.factoryPresets)
    }

    func testRoundTripAndMerge() {
        var p = Preferences()
        p.setS = 1; p.setE = 1; p.uttTempo = 140; p.playPresets[2] = PlayPreset(start: .O, end: .C)
        XCTAssertEqual(Preferences.decode(p.encoded()), p)
        // JSON antiguo con solo un campo: el resto toma el valor por defecto
        let partial = Data(#"{"uttTempo": 80, "campoDesconocido": 5}"#.utf8)
        let q = Preferences.decode(partial)
        XCTAssertEqual(q.uttTempo, 80)
        XCTAssertEqual(q.setE, -1)
        // JSON corrupto -> valores por defecto
        XCTAssertEqual(Preferences.decode(Data("basura".utf8)), Preferences())
        XCTAssertEqual(Preferences.decode(Data(#"{"setS":"x"}"#.utf8)), Preferences())
    }

    func testEditSettingsFromPrefs() {
        var p = Preferences(); p.minusO = true; p.setP = 0
        let e = p.editSettings
        XCTAssertEqual(e.setS, 0); XCTAssertEqual(e.setE, -1); XCTAssertEqual(e.setP, 0); XCTAssertTrue(e.minusO)
    }

    // MARK: F8

    func testClickTrackLength() {
        let t = UttTiming.clickTrack(click: [1, 1, 1], beat: 4, preCount: 3)
        XCTAssertEqual(t.count, 16)                       // (preCount + 1) pulsos
        XCTAssertEqual(Array(t.prefix(4)), [1, 1, 1, 0])  // se rellena con ceros si el click es más corto
    }

    func testPreutteranceLandsOnLastClick() {
        // beat = 100 muestras (rate 6000, tempo 3600 -> 6000*60/3600 = 100)
        let beat = UttTiming.beatLength(rate: 6000, tempo: 3600)
        XCTAssertEqual(beat, 100)
        let snd = [Float](repeating: 1, count: 1000)
        let item = UttTiming.Item(samples: snd, S: 100, P: 130, E: 400)   // S..P = 30 < media pulsación
        let r = UttTiming.build(items: [item], click: [Float](repeating: 0, count: 100), rate: 6000,
                                tempo: 3600, preCount: 3, mix: 0.5)
        XCTAssertEqual(r.mixStart, 3 * 100 - 30)
        XCTAssertEqual(r.sourceStart, 100)
        XCTAssertEqual(r.samples.count, 571)               // la pista (400) se alarga hasta 270 + 301 muestras del segmento
        XCTAssertEqual(r.samples[269], 0)
        XCTAssertEqual(r.samples[270], 0.5)                 // 0.5*0 + 0.5*1
        XCTAssertEqual(r.samples[300], 0.5)                 // = mixStart + (P - S): la P cae en el pulso nº preCount
    }

    func testLongSAndPIsLimitedToABeat() {
        let item = UttTiming.Item(samples: [Float](repeating: 1, count: 2000), S: 100, P: 400, E: 900)  // S..P = 300 > beat
        let r = UttTiming.build(items: [item], click: [], rate: 6000, tempo: 3600, preCount: 3, mix: 1)
        XCTAssertEqual(r.sourceStart, 300)                 // S = P - beat
        XCTAssertEqual(r.mixStart, 200)                    // (preCount-1)*beat
    }

    func testSecondItemIsAppended() {
        let a = UttTiming.Item(samples: [Float](repeating: 1, count: 500), S: 0, P: 10, E: 50)
        let r = UttTiming.build(items: [a, a], click: [], rate: 6000, tempo: 3600, preCount: 1, mix: 1)
        XCTAssertEqual(r.mixStart, 200 + (1 * 100 - 10))   // base = longitud de la primera pista (2 pulsos)
    }
}
