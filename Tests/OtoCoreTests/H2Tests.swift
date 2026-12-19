import XCTest
@testable import OtoCore

final class H2Tests: XCTestCase {
    // MARK: pirámide

    private func lcg(_ n: Int) -> [Float] {
        var x: UInt32 = 12345
        return (0..<n).map { _ in
            x = x &* 1664525 &+ 1013904223
            return Float(Int32(bitPattern: x >> 8) % 20000) / 20000.0
        }
    }

    private func brute(_ s: [Float], _ s0: Int, _ s1: Int, _ buckets: Int) -> [Peak] {
        let per = Double(max(1, s1 - s0)) / Double(buckets)
        return (0..<buckets).map { i in
            var a = s0 + Int(Double(i) * per), b = s0 + Int(Double(i + 1) * per)
            if b <= a { b = a + 1 }
            a = max(0, min(a, s.count)); b = max(0, min(b, s.count))
            if b <= a { return Peak(min: 0, max: 0) }
            return Peak(min: s[a..<b].min()!, max: s[a..<b].max()!)
        }
    }

    func testPyramidMatchesBruteForce() {
        let s = lcg(50_000)
        let p = WaveformPyramid(samples: s)
        for (a, b, n) in [(0, 50_000, 100), (0, 50_000, 700), (1234, 20_000, 333), (49_000, 60_000, 50), (0, 3000, 400), (5, 6, 1)] {
            XCTAssertEqual(p.peaks(from: a, to: b, buckets: n), brute(s, a, b, n), "range \(a)-\(b) x\(n)")
        }
    }

    func testPyramidEmpty() {
        XCTAssertTrue(WaveformPyramid(samples: []).peaks(from: 0, to: 10, buckets: 4).isEmpty)
    }

    // MARK: rangos de reproducción

    func testFactoryPresetsAndDefault() {
        XCTAssertEqual(PlayRange.factoryPresets.count, 5)
        XCTAssertEqual(PlayRange.factoryPresets[4], PlayPreset(start: .S, end: .E))
        XCTAssertEqual(PlayRange.defaultPresetIndex, 4)
    }

    func testSampleRangeTruncatesLikeInt() {
        let s = Params(S: 0.1, O: 0.2, P: 0.3, C: 0.4, E: 0.9)
        let r = PlayRange.sampleRange(PlayPreset(start: .S, end: .E), s: s, sndLength: 1.0, sampleRate: 44100, sampleCount: 44100)
        XCTAssertEqual(r?.start, Int(44100 * 0.1))
        XCTAssertEqual(r?.end, Int(44100 * 0.9))
        let tail = PlayRange.sampleRange(PlayPreset(start: .C, end: .fileTail), s: s, sndLength: 1.0, sampleRate: 44100, sampleCount: 44100)
        XCTAssertEqual(tail?.end, 44100)
        XCTAssertNil(PlayRange.sampleRange(PlayPreset(start: .E, end: .S), s: s, sndLength: 1.0, sampleRate: 44100, sampleCount: 44100))
    }

    func testClickRange() {
        let s = Params(S: 0.1, O: 0.2, P: 0.3, C: 0.5, E: 0.9)
        let r = PlayRange.clickRange(at: 0.4, s: s, sndLength: 1.0)
        XCTAssertEqual(r.start, 0.3, accuracy: 1e-12)
        XCTAssertEqual(r.end, 0.5, accuracy: 1e-12)
        let head = PlayRange.clickRange(at: 0.05, s: s, sndLength: 1.0)
        XCTAssertEqual(head.start, 0)
        XCTAssertEqual(head.end, 0.1, accuracy: 1e-12)
        let tail = PlayRange.clickRange(at: 0.95, s: s, sndLength: 1.0)
        XCTAssertEqual(tail.start, 0.9, accuracy: 1e-12)
        XCTAssertEqual(tail.end, 1.0)
    }

    // MARK: undo

    func testUndoRedo() {
        let h = UndoHistory()
        let a = Params(S: 1), b = Params(S: 2)
        h.record(UndoRecord(label: "x", changes: [EntryChange(line: 3, before: a, after: b)]))
        XCTAssertTrue(h.canUndo); XCTAssertFalse(h.canRedo)
        XCTAssertEqual(h.popUndo()?.changes.first?.before, a)
        XCTAssertTrue(h.canRedo)
        XCTAssertEqual(h.popRedo()?.changes.first?.after, b)
        h.record(UndoRecord(label: "noop", changes: [EntryChange(line: 1, before: a, after: a)]))
        XCTAssertEqual(h.undoStack.count, 1)   // un cambio nulo no se registra
        h.popUndo()
        h.record(UndoRecord(label: "y", changes: [EntryChange(line: 1, before: a, after: b)]))
        XCTAssertFalse(h.canRedo)              // un registro nuevo borra el rehacer
    }
}
