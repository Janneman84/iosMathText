//
//  EditMenuTests.swift
//  iosMathTextTests
//
//  iOS edit menu "Look Up" / "Translate" get the selected text via text(in:). When the selection contains equations,
//  MathTextView returns it with the equations' LaTeX instead of attachment characters (gaps).
//  A test process doesn't get UIKit's real edit menu, so this tests text(in:) itself.
//

#if os(iOS)
import XCTest
import UIKit
@testable import iosMathText

@MainActor
final class EditMenuTests: XCTestCase {

    override func setUp() { MathImageCache.removeAll() }

    let text = "The area $x^2 + y^2$ is big"

    func textView(selecting range: NSRange? = nil) -> (UIWindow, MathTextView) {
        let window = makeWindow()
        let textView = makeTextView(in: window)
        show(text, in: textView)
        textView.selectedRange = range ?? NSRange(location: 0, length: content(textView).length)
        return (window, textView)
    }

    func textRange(_ textView: MathTextView, _ range: NSRange) -> UITextRange {
        let start = textView.position(from: textView.beginningOfDocument, offset: range.location)!
        return textView.textRange(from: start, to: textView.position(from: start, offset: range.length)!)!
    }

    func testSelectedTextComesWithLatex() throws {
        let (_, textView) = textView()
        let selection = try XCTUnwrap(textView.selectedTextRange)
        XCTAssertEqual(textView.text(in: selection), "The area $x^2 + y^2$ is big", "what Look Up and Translate get: LaTeX, not a gap")
    }

    func testOtherRangesAreUnchanged() {
        let (_, textView) = textView()
        // A range that isn't the selection (e.g. context around it) keeps the raw text
        let raw = textView.text(in: textRange(textView, NSRange(location: 0, length: 10)))
        XCTAssertEqual(raw, "The area \u{FFFC}")
    }

    func testSelectionWithoutMathIsUnchanged() throws {
        let (_, textView) = textView(selecting: NSRange(location: 0, length: 8))
        XCTAssertFalse(textView.selectionContainsMath)
        XCTAssertEqual(textView.text(in: try XCTUnwrap(textView.selectedTextRange)), "The area")
    }
}
#endif
