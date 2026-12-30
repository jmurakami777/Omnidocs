import Foundation
import Testing
@testable import FormulaCore

struct TypedTextTests {
    @Test(arguments: [
        ("12", 12, nil), ("-1.5", -1.5, nil), ("1,234.5", 1234.5, "#,##0.00"), ("50%", 0.5, "0%"), ("(3)", -3, nil),
        ("$5", 5, "$#,##0.00"), ("1e3", 1000, "0.00E+00"), ("1 1/2", 1.5, "# ?/?"),
        ("05.02.2027", 46_423, "dd.mm.yyyy"), ("2027-02-05", 46_423, "yyyy-mm-dd"), ("5 Feb 2027", 46_423, "d-mmm-yy"),
        ("12:00", 0.5, "h:mm"), ("6:30 PM", 0.770833333333333, "h:mm AM/PM"), ("30:00:00", 1.25, "[h]:mm:ss"),
    ] as [(String, Double, String?)]) func readsNumbers(_ text: String, _ number: Double, _ format: String?) throws {
        let reading = try #require(NumberText.read(text))
        #expect(abs(reading.number - number) < 1e-9)
        #expect(reading.format == format)
    }

    @Test(arguments: [
        "", "abc", "1,23", "1.2.3.4", "31.02.2027", "25:61", "+", "1a", "12-", "0x10", "nan", "inf", "Öwezow", "٣",
    ]) func leavesTextsAlone(_ text: String) {
        #expect(NumberText.read(text) == nil)
    }

    @Test func daysGoBothWays() {
        for serial in stride(from: 1, through: DateParts.lastSerial, by: 997) where serial != 60 {
            let date = DateParts(day: serial)
            #expect(DateParts.serial(year: date.year, month: date.month, day: date.day) == serial)
        }
    }

    @Test func namesInOtherLanguages() {
        #expect(NumberFormat("[$-419]mmmm").text(.number(46_423))?.lowercased() == "февраль")
        #expect(NumberFormat("[$-FC19]d mmmm").text(.number(46_423)) == "5 февраля")
        #expect(NumberFormat("[$-412]aaaa").text(.number(46_423)) == "금요일")
        #expect(NumberFormat("[$-F800]dddd").text(.number(46_423)) == "Friday")
    }

    @Test(arguments: [
        (".00", 5.25, "5.25"), ("0.00", 1.005, "1.01"), ("#,##0", 999_999.5, "1,000,000"),
        ("0", 1e20, "100000000000000000000"),
        ("0.0E+0", 9.99, "1.0E+1"), ("0,000", 5, "0,005"), ("??0", 5, "  5"), ("# ?/?", 0.99, "1    "),
        ("?/?", 1.5, "3/2"),
        ("0.00 \"TMT\"", 3.5, "3.50 TMT"), ("[h]:mm:ss", 1.5, "36:00:00"), ("0.000", -0.0001, "0.000"),
        ("General\" kg\"", 2.5, "2.5 kg"),
    ]) func showsNumbers(_ format: String, _ number: Double, _ text: String) {
        #expect(NumberFormat(format).text(.number(number)) == text)
    }

    @Test func colorsAndDatesFrom1904() {
        #expect(NumberFormat("0;[Red]-0").look(.number(-1))?.color == "Red")
        #expect(NumberFormat("yyyy-mm-dd").text(.number(0), date1904: true) == "1904-01-01")
        #expect(NumberFormat("yyyy-mm-dd").text(.number(-1)) == nil)
        #expect(NumberFormat("@").isText && NumberFormat("General").isGeneral && NumberFormat("d.m.yy").isTime)
        #expect(!NumberFormat("0.0").isTime)
    }
}
