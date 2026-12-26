import Foundation
import XCTest
import Checkout

final class CheckoutTests: XCTestCase {
    func testJournalSurvivesRestart() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let first = try Journal(url: file).prepare()
        XCTAssertEqual(try Journal(url: file).prepare(), first)
    }
    func testCorruptionDoesNotTriggerANewPurchase() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("partial".utf8).write(to: file)
        XCTAssertThrowsError(try Journal(url: file).prepare())
    }
    func testLateFailureCannotReplaceSuccess() {
        let order = Order()
        var screen = Screen()
        let first = screen.begin(order)
        let second = screen.begin(order)
        screen.receive(.confirmed, for: second)
        screen.receive(.absent, for: first)
        XCTAssertEqual(screen.outcome, .confirmed)
    }
    func testLateSuccessCannotConfirmAnotherOrder() {
        var screen = Screen()
        let a = screen.begin(Order())
        let b = screen.begin(Order())
        screen.receive(.confirmed, for: a)
        XCTAssertEqual(screen.outcome, .unknown)
        screen.receive(.absent, for: b)
        XCTAssertEqual(screen.outcome, .absent)
    }
    func testUnavailableLookupDoesNotEraseProof() {
        var screen = Screen()
        let order = Order()
        let send = screen.begin(order)
        screen.receive(.confirmed, for: send)
        let check = screen.begin(order)
        screen.receive(.unknown, for: check)
        XCTAssertEqual(screen.outcome, .confirmed)
    }
    func testIdentitySurvivesABA() {
        var screen = Screen()
        let order = Order()
        let old = screen.begin(order)
        _ = screen.begin(Order())
        let latest = screen.begin(order)
        screen.receive(.confirmed, for: old)
        XCTAssertEqual(screen.outcome, .unknown)
        screen.receive(.conflict, for: latest)
        XCTAssertEqual(screen.outcome, .conflict)
    }
}
