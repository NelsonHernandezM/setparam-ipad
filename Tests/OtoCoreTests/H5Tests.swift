import XCTest
@testable import OtoCore

final class H5Tests: XCTestCase {
    private func rows() -> [TableRow] {
        [TableRow(wav: "a.wav", alias: "あ", u: Params(S: 10, O: 1, P: 3, C: 4, E: -5)),
         TableRow(wav: "b.wav", alias: "い", u: Params(S: 20, O: 2, P: 30, C: 40, E: 50)),
         TableRow(wav: "b.wav", alias: "い2", u: Params(S: 21, O: 2.5, P: 31, C: 41, E: 51))]
    }

    func testCopyTextAndParse() {
        let t = TableOps.copyText(rows: rows(), rect: CellRect(r0: 0, r1: 1, c0: 1, c1: 3))
        XCTAssertEqual(t, "10,1,3\n20,2,30\n")
        XCTAssertEqual(TableOps.parseClipboard(t), [["10", "1", "3"], ["20", "2", "30"]])
        XCTAssertEqual(TableOps.copyText(rows: rows(), rect: CellRect(r0: 0, r1: 0, c0: 0, c1: 0)), "a\n")
        XCTAssertEqual(TableOps.copyText(rows: rows(), rect: CellRect(r0: 0, r1: 0, c0: 6, c1: 6)), "あ\n")
    }

    func testPasteTilingAndSingleCellReplication() {
        let single = TableOps.pasteValues(clip: [["7"]], region: CellRect(r0: 0, r1: 1, c0: 1, c1: 2))
        XCTAssertEqual(single.count, 4)
        XCTAssertTrue(single.allSatisfy { $0.text == "7" })
        let clip = [["1", "2"], ["3", "4"]]
        let vals = TableOps.pasteValues(clip: clip, region: CellRect(r0: 0, r1: 2, c0: 1, c1: 2))
        XCTAssertEqual(vals.map { $0.text }, ["1", "2", "3", "4", "1", "2"])   // la 3ª fila repite la 1ª
        let region = TableOps.pasteRegion(selection: CellRect(r0: 1, r1: 1, c0: 1, c1: 1), clip: clip, rowCount: 3)
        XCTAssertEqual(region, CellRect(r0: 1, r1: 2, c0: 1, c1: 2))
        let clipped = TableOps.pasteRegion(selection: CellRect(r0: 2, r1: 2, c0: 5, c1: 5), clip: clip, rowCount: 3)
        XCTAssertEqual(clipped, CellRect(r0: 2, r1: 2, c0: 5, c1: 6))
    }

    func testSearch() {
        let r = rows()
        XCTAssertEqual(TableOps.find(rows: r, keyword: "い", full: true, from: CellPos(row: 0, col: 0), forward: true), CellPos(row: 1, col: 6))
        XCTAssertEqual(TableOps.find(rows: r, keyword: "い", full: false, from: CellPos(row: 1, col: 6), forward: true), CellPos(row: 2, col: 6))
        XCTAssertEqual(TableOps.find(rows: r, keyword: "い", full: false, from: CellPos(row: 1, col: 6), forward: false), CellPos(row: 2, col: 6))   // hacia atrás con vuelta
        XCTAssertEqual(TableOps.find(rows: r, keyword: "b", full: true, from: CellPos(row: 2, col: 6), forward: true), CellPos(row: 1, col: 0))   // da la vuelta
        XCTAssertEqual(TableOps.find(rows: r, keyword: "2.5", full: true, from: CellPos(row: 0, col: 0), forward: true), CellPos(row: 2, col: 2))
        XCTAssertNil(TableOps.find(rows: r, keyword: "zzz", full: false, from: CellPos(row: 0, col: 0), forward: true))
    }

    func testSameWavRangeAndShift() {
        XCTAssertEqual(TableOps.sameWavRange(wavs: ["a.wav", "b.wav", "b.wav", "c.wav"], around: 2), 1...2)
        var u = Params(S: 100, O: 0, P: 0, C: 0, E: 500)
        TableOps.shiftOther(&u, diff: 25)
        XCTAssertEqual(u.S, 125); XCTAssertEqual(u.E, 475)
        var v = Params(S: 100, O: 0, P: 0, C: 0, E: 500)
        TableOps.shiftOther(&v, diff: -150)
        XCTAssertEqual(v.S, 0)               // el original dejaría -50
        XCTAssertEqual(v.E, 649.999)
        var w = Params(S: 100, E: -300)
        TableOps.shiftOther(&w, diff: 10)
        XCTAssertEqual(w.E, -300)            // E negativa no se toca
    }

    func testDuplicateAndDelete() {
        var f = OtoFile.parse(text: "a.wav=a,1,2,3,4,5\nb.wav=b,1,2,3,4,5\nb.wav=b2,1,2,3,4,5\n")
        XCTAssertFalse(f.deleteEntry(line: 0))            // único de su wav: no se puede borrar
        XCTAssertEqual(f.duplicateEntry(line: 0), 1)
        XCTAssertEqual(f.entries.count, 4)
        XCTAssertTrue(f.deleteEntry(line: 0))             // ahora a.wav tiene otra entrada
        XCTAssertEqual(f.entries.count, 3)
        XCTAssertEqual(f.serialize(), "a.wav=a,1,2,3,4,5\nb.wav=b,1,2,3,4,5\nb.wav=b2,1,2,3,4,5\n")
    }

    func testStructuralUndoRecord() {
        let h = UndoHistory()
        let a = OtoFile.parse(text: "a.wav=a,1,2,3,4,5\n").lines
        let b = OtoFile.parse(text: "a.wav=a,1,2,3,4,5\na.wav=a,1,2,3,4,5\n").lines
        h.record(UndoRecord(label: "dup", changes: [], lines: LinesChange(before: a, after: b)))
        XCTAssertEqual(h.popUndo()?.lines?.before, a)
    }
}
