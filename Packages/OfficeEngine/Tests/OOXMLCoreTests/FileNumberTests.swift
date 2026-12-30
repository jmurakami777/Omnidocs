import Foundation
import Testing
@testable import OOXMLCore

struct FileNumberTests {
    @Test func takesOnlyNumbersThatAFileCanMean() {
        #expect(FileNumber.whole("-12") == -12 && FileNumber.whole("4294967295") == 4_294_967_295)
        #expect(FileNumber.whole("9223372036854775807") == nil && FileNumber.whole("-9223372036854775808") == nil)
        #expect(FileNumber.decimal("12.5") == 12.5)
        for text in ["nan", "inf", "-infinity", "1e300", "x"] { #expect(FileNumber.decimal(text) == nil) }
    }

    @Test func writesEveryNumber() {
        #expect(FileNumber.text(12.6) == "13" && FileNumber.text(-0.2) == "0")
        #expect(FileNumber.text(.nan) == "0" && FileNumber.text(1e300) == "100000000000000")
    }

    @Test func findsAFreeNumber() {
        #expect(FileNumber.next(after: [3, 7, 5]) == 8 && FileNumber.next(after: []) == 1)
        #expect(FileNumber.next(after: [], from: 256) == 256)
        #expect(FileNumber.next(after: [4, Int(UInt32.max), Int(Int32.max)]) == 5)
    }

    @Test func readsAttributes() {
        let element = XMLElement("a", ["b": "7", "c": "1.5"])
        #expect(element.whole("b") == 7 && element.whole("c") == nil && element.whole("d") == nil)
        #expect(element.decimal("c") == 1.5)
    }

    @Test func aTreeCannotTakeAllTheMemory() {
        let data = Data("<a><b c=\"1\"/><b/></a>".utf8)
        #expect(throws: XMLError.tooLarge) { try XMLElement(data, most: 3) }
        #expect((try? XMLElement(data, most: 4))?.elements.count == 2)
        #expect(OfficeError(XMLError.tooLarge) == .tooLarge && OfficeError(XMLError.tooDeep) == .damaged)
    }
}
