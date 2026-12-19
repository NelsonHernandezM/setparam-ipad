import XCTest
@testable import OtoCore

final class OtoFileTests: XCTestCase {
    func testParseAndRoundTripUnchanged() {
        let text = "# comentario\r\na.wav=a,10,120.5,-30,45,5\r\n\r\nb.wav=,0,0,0,0,0\r\n"
        let f = OtoFile.parse(text: text)
        XCTAssertEqual(f.entries.count, 2)
        XCTAssertEqual(f.entries[0].u, Params(S: 10, O: 5, P: 45, C: 120.5, E: -30))
        XCTAssertEqual(f.serialize(), text)
    }

    func testOnlyModifiedEntryChanges() {
        let text = "a.wav=a,10,120.50,-30,45,5\nb.wav=b,1,2,3,4,5\n"
        var f = OtoFile.parse(text: text)
        if case .entry(var e) = f.lines[1] { e.u.S = 7.25; f.lines[1] = .entry(e) }
        XCTAssertEqual(f.serialize(), "a.wav=a,10,120.50,-30,45,5\nb.wav=b,7.25,2,3,4,5\n")
    }

    func testAliasWithCommaAndEmptyFields() {
        let f = OtoFile.parse(text: "a.wav=x,y,1,,3,4,5\n")
        XCTAssertEqual(f.entries[0].alias, "x,y")
        XCTAssertEqual(f.entries[0].u.C, 0)
    }

    func testShiftJISDetectionAndUTF8Output() {
        // "あ.wav=あ,1,2,3,4,5" en Shift-JIS
        var bytes: [UInt8] = [0x82, 0xA0]
        bytes += Array(".wav=".utf8) + [0x82, 0xA0] + Array(",1,2,3,4,5\r\n".utf8)
        let f = OtoFile.parse(Data(bytes))
        XCTAssertEqual(f.sourceEncoding, .shiftJIS)
        XCTAssertEqual(f.entries[0].wav, "あ.wav")
        XCTAssertEqual(f.entries[0].alias, "あ")
        let out = f.data()   // UTF-8 por defecto
        XCTAssertEqual(String(data: out, encoding: .utf8), "あ.wav=あ,1,2,3,4,5\r\n")
        XCTAssertEqual(OtoFile.parse(out).sourceEncoding, .utf8)
        XCTAssertEqual(OtoFile.parse(f.data(encoding: .shiftJIS)).entries[0].alias, "あ")
    }

    func testUTF8BOM() {
        let d = Data([0xEF, 0xBB, 0xBF]) + Data("a.wav=a,1,2,3,4,5\n".utf8)
        XCTAssertEqual(OtoFile.parse(d).sourceEncoding, .utf8BOM)
    }

    func testFormatNumber() {
        XCTAssertEqual(OtoFile.formatNumber(12.5), "12.5")
        XCTAssertEqual(OtoFile.formatNumber(100), "100")
        XCTAssertEqual(OtoFile.formatNumber(-0.0), "0")
        XCTAssertEqual(OtoFile.formatNumber(-1375), "-1375")
    }
}
