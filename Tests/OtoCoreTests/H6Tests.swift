import XCTest
@testable import OtoCore

final class H6Tests: XCTestCase {
    // MARK: WAV

    private func wav16(_ s: [Int16], channels: Int = 1, rate: Int = 8000) -> Data {
        WavIO.encode(samples: s.map { Float($0) / 32768 }, channels: channels, sampleRate: rate, bits: 16, isFloat: false)
    }

    func testWavRoundTripAndCrop() {
        let d = wav16([0, 100, -100, 32767, -32768, 5])
        let (info, x) = WavIO.decode(d)!
        XCTAssertEqual(info.channels, 1); XCTAssertEqual(info.sampleRate, 8000); XCTAssertEqual(info.frameCount, 6)
        XCTAssertEqual(x[3], 32767.0 / 32768.0)
        XCTAssertEqual(x[4], -1)
        let c = WavIO.crop(d, start: 1, end: 3)!      // inclusive: 3 muestras
        let (ci, cx) = WavIO.decode(c)!
        XCTAssertEqual(ci.frameCount, 3)
        XCTAssertEqual(cx, Array(x[1...3]))
        XCTAssertEqual(WavIO.decode(WavIO.crop(d, start: 2, end: -1)!)!.1, Array(x[2...]))
        XCTAssertNil(WavIO.crop(d, start: 4, end: 2))
        XCTAssertNil(WavIO.parse(Data("basura".utf8)))
    }

    func testMonoAndDC() {
        let st = WavIO.encode(samples: [1, 0, 0.5, -0.5, 0.25, 0.25], channels: 2, sampleRate: 8000, bits: 16, isFloat: false)
        let mono = WavIO.toMono(st)!
        let (mi, mx) = WavIO.decode(mono)!
        XCTAssertEqual(mi.channels, 1)
        XCTAssertEqual(mx, [0.5, 0, 0.25])
        XCTAssertNil(WavIO.toMono(mono))
        // una señal con continua: tras el filtro la media cae
        let dc = WavIO.encode(samples: [Float](repeating: 0.5, count: 2000), channels: 1, sampleRate: 8000, bits: 16, isFloat: false)
        let y = WavIO.decode(WavIO.removeDC(dc)!)!.1
        XCTAssertEqual(y[0], 0.99 * 0.5, accuracy: 1e-3)
        XCTAssertLessThan(abs(y[1999]), 1e-3)
    }

    func test24BitPreserved() {
        let src: [Float] = [0, 0.25, -0.25, 0.999]
        let d = WavIO.encode(samples: src, channels: 1, sampleRate: 44100, bits: 24, isFloat: false)
        let (i, x) = WavIO.decode(d)!
        XCTAssertEqual(i.bits, 24)
        for k in src.indices { XCTAssertEqual(x[k], src[k], accuracy: 1.0 / 8_000_000) }
    }

    // MARK: cruce por cero

    func testZeroCrossLandsOnRisingCrossingBeforePeak() {
        let rate = 8000.0
        let x = (0..<4000).map { Float(sin(2 * Double.pi * 100 * Double($0) / rate)) }
        let p = ZeroCross.snap(x, rate: rate, position: 0.2303)   // cerca de un pico
        let i = Int((p * rate).rounded())
        XCTAssertLessThanOrEqual(x[i], 0)
        XCTAssertGreaterThan(x[i + 1], 0)
        XCTAssertLessThan(abs(p - 0.2303), 0.0125)                 // dentro de ~1 periodo
        XCTAssertEqual(ZeroCross.snap([], rate: rate, position: 1), 1)
    }

    func testYinFindsSine() {
        let rate = 16000.0
        let x = (0..<3200).map { Float(sin(2 * Double.pi * 200 * Double($0) / rate)) }
        let f = Pitch.yin(x, from: 0, to: 3200, rate: rate)!
        XCTAssertEqual(f, 200, accuracy: 2)
        let noise = (0..<3200).map { _ in Float.random(in: -1...1) }
        XCTAssertNil(Pitch.yin(noise, from: 0, to: 3200, rate: rate))
    }

    // MARK: alias

    func testParseOtomei() {
        XCTAssertEqual(AliasTools.parseOtomei("ka2").otomei, "ka"); XCTAssertEqual(AliasTools.parseOtomei("ka2").suffix, "2")
        XCTAssertEqual(AliasTools.parseOtomei("a ka2").otomei, "a ka"); XCTAssertEqual(AliasTools.parseOtomei("a ka2").suffix, "2")
        XCTAssertEqual(AliasTools.parseOtomei("か2").otomei, "か"); XCTAssertEqual(AliasTools.parseOtomei("か2").suffix, "2")
        XCTAssertEqual(AliasTools.parseOtomei("あ か_x").otomei, "あ か"); XCTAssertEqual(AliasTools.parseOtomei("あ か_x").suffix, "_x")
        XCTAssertEqual(AliasTools.parseOtomei("C:/voice/ka3", kind: "F").otomei, "ka")
        XCTAssertEqual(AliasTools.parseOtomei("").suffix, "")
    }

    func testTransformRules() {
        let rows = [(fid: "a", alias: ""), (fid: "ka", alias: "ka2"), (fid: "ki", alias: "XXki")]
        XCTAssertEqual(AliasTools.transform(rows: rows, rule: "%f2", delPre: 0, delPost: 0, aliasMax: 0).aliases, ["a2", "ka2", "ki2"])
        XCTAssertEqual(AliasTools.transform(rows: rows, rule: "%a!", delPre: 2, delPost: 0, aliasMax: 0).aliases, ["!", "2!", "ki!"])
        XCTAssertEqual(AliasTools.transform(rows: rows, rule: "%m-%s", delPre: 0, delPost: 0, aliasMax: 0).aliases, ["a-", "ka-2", "XXki-"])
    }

    func testTransformDuplicateNumbering() {
        let rows = [(fid: "a", alias: "x"), (fid: "b", alias: "x"), (fid: "c", alias: "x"), (fid: "d", alias: "y")]
        let r = AliasTools.transform(rows: rows, rule: "%a%r", delPre: 0, delPost: 0, aliasMax: 0)
        XCTAssertEqual(r.aliases, ["x", "x2", "x3", "y"])
        let m = AliasTools.transform(rows: rows, rule: "%a%r", delPre: 0, delPost: 0, aliasMax: 2)
        XCTAssertEqual(m.aliases[0], "x"); XCTAssertEqual(m.aliases[1], "x2"); XCTAssertEqual(m.deleteCandidates, [2])
    }

    // MARK: orden

    func testSortByFIDSelectionOrder() {
        let rows = [(fid: "b", S: 5.0), (fid: "a", S: 9.0), (fid: "a", S: 3.0), (fid: "c", S: 1.0)]
        let p = AliasTools.sortByFIDOrder(rows)
        XCTAssertEqual(p.map { rows[$0].fid }, ["a", "a", "b", "c"])
        XCTAssertEqual(rows[p[0]].S, 3.0)                    // a con S menor primero
    }

    func testSortByVowel() {
        // clave = nombre + prefijo + número: "ka" < "ka2" < "kai" (i ka) < "ke"
        let rows = [(fid: "x", alias: "ke"), (fid: "x", alias: "i ka"), (fid: "x", alias: "ka"), (fid: "x", alias: "ka2")]
        let p = AliasTools.sortByVowelOrder(rows)
        XCTAssertEqual(p.map { rows[$0].alias }, ["ka", "ka2", "i ka", "ke"])
    }

    func testSortKeepsRawLinesInPlace() {
        var f = OtoFile.parse(text: "# top\nb.wav=,1,1,1,1,1\n# mid\na.wav=,2,2,2,2,2\n")
        f.sortByFID()
        XCTAssertEqual(f.serialize(), "# top\na.wav=,2,2,2,2,2\n# mid\nb.wav=,1,1,1,1,1\n")
    }

    // MARK: complementos

    func testComplementAliases() {
        var f = OtoFile.parse(text: "ka.wav=,1,1,1,1,1\n_x.wav=,1,1,1,1,1\n")
        XCTAssertEqual(f.complementAliases(external: ["a ka"]), 6)   // ya existe "a ka"
        let a = f.entries.map { $0.alias }
        XCTAssertEqual(a, ["", "i ka", "u ka", "e ka", "o ka", "n ka", "- ka", ""])
    }

    func testComplementWo() {
        var f = OtoFile.parse(text: "お.wav=,1,1,1,1,1\n")
        XCTAssertEqual(f.complementWo(), 1)
        XCTAssertEqual(f.entries.map { $0.alias }, ["", "を"])
    }

    // MARK: "_", ust, merge

    func testUnderscoreRenames() {
        let names = ["a.wav", "_b.wav", "c.wav", "a.frq", "a_wav.dat", "readme.txt"]
        XCTAssertEqual(AliasTools.underscoreRenames(fileNames: names, ext: "wav", whole: false).map { $0.from }, ["a.wav", "c.wav"])
        XCTAssertEqual(AliasTools.underscoreRenames(fileNames: names, ext: "wav", whole: true).map { $0.to }, ["_a.frq", "_a.wav", "_a_wav.dat", "_c.wav"])
        var f = OtoFile.parse(text: "a.wav=,1,1,1,1,1\n_b.wav=,1,1,1,1,1\n")
        f.prefixUnderscore()
        XCTAssertEqual(f.entries.map { $0.wav }, ["_a.wav", "_b.wav"])
    }

    func testUstPickup() {
        let lyrics = AliasTools.parseUstLyrics("[#0000]\r\nLyric=か\r\nLyric=R\r\nLyric=か\r\n")
        XCTAssertEqual(lyrics, ["か", "R"])
        let rows = [(fid: "x", alias: "か"), (fid: "x", alias: "かa"), (fid: "x", alias: "かき"), (fid: "R", alias: "")]
        XCTAssertEqual(AliasTools.ustTargets(lyrics: lyrics, rows: rows, limit: 0), [true, true, false, true])
        XCTAssertEqual(AliasTools.ustTargets(lyrics: ["か"], rows: rows, limit: 1), [true, false, false, false])
        var f = OtoFile.parse(text: "a.wav=か,1,1,1,1,1\nb.wav=き,1,1,1,1,1\n")
        f.keepEntries([true, false])
        XCTAssertEqual(f.entries.count, 1)
    }

    func testMerge() {
        var base = OtoFile.parse(text: "a.wav=a,1,1,1,1,1\nb.wav=b,2,2,2,2,2\nc.wav=c,3,3,3,3,3\n")
        let other = OtoFile.parse(text: "a.wav=a,9,9,9,9,9\na.wav=a2,8,8,8,8,8\nz.wav=z,7,7,7,7,7\n")
        let r = base.merge(other, wavExists: { $0 != "z.wav" })
        XCTAssertEqual(r.updated, 1); XCTAssertEqual(r.appended, 1); XCTAssertEqual(r.missingWav, ["z"])
        XCTAssertEqual(base.serialize(), "a.wav=a,9,9,9,9,9\na.wav=a2,8,8,8,8,8\nb.wav=b,2,2,2,2,2\nc.wav=c,3,3,3,3,3\n")
    }
}
