import XCTest
@testable import OtoCore

/// Valores calculados a mano desde proc-setParam.tcl (setParam, u2sec, sec2u). len = 2.0 s.
/// Base: u = S125 O125 P375 C625 E-1000  ->  s = S.125 O.25 P.5 C.75 E1.125 (exactos en binario).
final class ParamRowTests: XCTestCase {
    func base(e: Double = -1000) -> ParamRow {
        ParamRow(u: Params(S: 125, O: 125, P: 375, C: 625, E: e), sndLength: 2.0)
    }

    func testUToSec() {
        let r = base()
        XCTAssertEqual(r.s, Params(S: 0.125, O: 0.25, P: 0.5, C: 0.75, E: 1.125))
        XCTAssertEqual(base(e: 500).s.E, 1.5)
    }

    func testDefaultSettings() {
        let st = EditSettings()
        XCTAssertEqual(st.setS, 0)
        XCTAssertEqual(st.setE, -1)
        XCTAssertEqual(st.setP, 1)
        XCTAssertFalse(st.minusO)
        XCTAssertTrue(st.blankBroom)
    }

    func testMoveSKeepsRelative() {   // setS=0
        var r = base()
        let diff = r.setParam(.S, atSeconds: 0.25, settings: EditSettings())
        XCTAssertEqual(r.u, Params(S: 250, O: 125, P: 375, C: 625, E: -1000))
        XCTAssertEqual(r.s, Params(S: 0.25, O: 0.375, P: 0.625, C: 0.875, E: 1.25))
        XCTAssertEqual(diff, 125)
    }

    func testMoveSKeepsRelativeWithPositiveE() {
        var r = base(e: 500)
        r.setParam(.S, atSeconds: 0.25, settings: EditSettings())
        XCTAssertEqual(r.u.S, 250)
        XCTAssertEqual(r.u.E, 375)   // cut3(500 - 125 + 0.0005)
        XCTAssertEqual(r.s.E, 1.625)
    }

    func testMoveSKeepsAbsolute() {   // setS=1
        var st = EditSettings(); st.setS = 1
        var r = base()
        r.setParam(.S, atSeconds: 0.5, settings: st)
        XCTAssertEqual(r.u, Params(S: 500, O: 0, P: 0, C: 250, E: -625))
        XCTAssertEqual(r.s.O, 0.5)   // O empujado por blankBroom
    }

    func testMovePWithSetP0() {
        var st = EditSettings(); st.setP = 0
        var r = base()
        r.setParam(.P, atSeconds: 0.75, settings: st)
        XCTAssertEqual(r.u, Params(S: 375, O: 125, P: 375, C: 625, E: -1000))
        XCTAssertEqual(r.s, Params(S: 0.375, O: 0.5, P: 0.75, C: 1.0, E: 1.375))
    }

    func testClampCToE() {
        var r = base()
        r.setParam(.C, atSeconds: 5.0, settings: EditSettings())
        XCTAssertEqual(r.s.C, 1.125)
        XCTAssertEqual(r.u.C, 1000)
    }

    func testTruncationAndNegativeZero() {
        XCTAssertEqual(cut3(-0.0001).sign, .plus)
        XCTAssertEqual(cut3(1.9999), 1.999)
        XCTAssertEqual(cut3(-1.9999), -1.999)
    }

    func testConvertENotation() {
        var r = base(e: 500)               // E desde el final: s.E = 1.5
        r.convertENotation(to: -1, preservePosition: true)
        XCTAssertEqual(r.u.E, -1375)       // -(1.5-0.125)*1000
        r.convertENotation(to: 1, preservePosition: true)
        XCTAssertEqual(r.u.E, 500)
        var q = base(e: -1000)
        q.convertENotation(to: 1, preservePosition: false)
        XCTAssertEqual(q.u.E, 1000)
    }

    func testCellChange() {
        XCTAssertEqual(CellChange.apply(current: 10, mode: .add, value: 2.5, restriction: .none, restrictionValue: nil), 12.5)
        XCTAssertNil(CellChange.apply(current: 10, mode: .subtract, value: 2, restriction: .atLeast, restrictionValue: 11))
        XCTAssertEqual(CellChange.apply(current: 10.9, mode: .toInteger, value: nil, restriction: .none, restrictionValue: nil), 10)
        XCTAssertEqual(CellChange.apply(current: 3, mode: .set, value: 7, restriction: .equal, restrictionValue: 3), 7)
    }
}
