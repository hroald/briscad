import BriscadCore
import Testing

@Suite struct UnitsTests {
    @Test func parsesBareMillimetres() {
        #expect(LengthFormatter.parse("2400") == 2400)
        #expect(LengthFormatter.parse("2 400") == 2400)
    }

    @Test func parsesUnits() {
        #expect(LengthFormatter.parse("2.4m") == 2400)
        #expect(LengthFormatter.parse("2,4 m") == 2400)
        #expect(LengthFormatter.parse("240 cm") == 2400)
        #expect(LengthFormatter.parse("12.5mm") == 12.5)
    }

    @Test func rejectsGarbage() {
        #expect(LengthFormatter.parse("abc") == nil)
        #expect(LengthFormatter.parse("") == nil)
    }

    @Test func toleranceSnap() {
        #expect(Tolerance.equal(Tolerance.snap(100.004), 100))
        #expect(Tolerance.equal(1.0, 1.005))
        #expect(!Tolerance.equal(1.0, 1.02))
    }
}
