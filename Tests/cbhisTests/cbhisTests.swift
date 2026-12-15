import XCTest
@testable import ClipboardCore

final class ClipboardHistoryTests: XCTestCase {
    private func item(_ text: String) -> [[String: Data]] {
        [["public.utf8-plain-text": Data(text.utf8)]]
    }

    func testKeepsMostRecentThousandAndMovesDuplicatesToFront() {
        var history = ClipboardHistory()
        for number in 0...1000 {
            history.add(items: item("\(number)"))
        }
        XCTAssertEqual(history.entries.count, 1000)
        XCTAssertEqual(history.entries.last?.text, "1")
        history.add(items: item("1"))
        XCTAssertEqual(history.entries.count, 1000)
        XCTAssertEqual(history.entries.first?.text, "1")
        XCTAssertEqual(history.entries.last?.text, "2")
    }

    func testSearchAndPersistencePreserveAllRepresentations() throws {
        var history = ClipboardHistory()
        history.add(items: [["public.utf8-plain-text": Data("Hello World".utf8),
                             "public.html": Data("<b>Hello World</b>".utf8)]])
        history.add(items: [["public.png": Data([0, 1, 2])]])
        history.add(items: [[:]])
        XCTAssertEqual(history.matching("WORLD").count, 1)
        XCTAssertEqual(history.matching("").count, 2)
        let restored = try JSONDecoder().decode(ClipboardHistory.self, from: JSONEncoder().encode(history))
        XCTAssertEqual(restored.entries, history.entries)
    }

    func testDecodingEnforcesLimit() throws {
        let entries = (0...1000).map { ClipboardEntry(items: item("\($0)")) }
        let decoded = try JSONDecoder().decode(ClipboardHistory.self, from: JSONEncoder().encode(entries))
        XCTAssertEqual(decoded.entries.count, 1000)
        XCTAssertEqual(decoded.entries.last?.text, "999")
    }
}
