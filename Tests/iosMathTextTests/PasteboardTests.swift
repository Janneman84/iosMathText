//
//  PasteboardTests.swift
//  iosMathTextTests
//
//  Writes to the general pasteboard don't land in a test process without a host app,
//  so these tests swap in a named pasteboard (MathPasteboardObserver.shared.pasteboard).
//

#if os(iOS)
import XCTest
import UIKit
@testable import iosMathText

@MainActor
final class PasteboardTests: XCTestCase {

    let pasteboard = UIPasteboard(name: UIPasteboard.Name("iosMathText.tests"), create: true)!

    override func setUp() {
        MathImageCache.removeAll()
        MathPasteboardObserver.shared.pasteboard = pasteboard
        pasteboard.items = []
    }

    override func tearDown() {
        MathPasteboardObserver.shared.pasteboard = .general
    }

    func postChange() {
        NotificationCenter.default.post(name: UIPasteboard.changedNotification, object: pasteboard)
    }

    // MARK: - "Copy image" adds the LaTeX

    func testCopyingAnEquationImageAddsItsLatex() {
        let window = makeWindow()
        let label = makeLabel(in: window)
        show("Before $x^2 + 1$ after", in: label)
        pasteboard.image = mathAttachments(content(label))[0].image // what "Copy image" does
        postChange()
        XCTAssertEqual(pasteboard.string, "$x^2 + 1$")
        XCTAssertTrue(pasteboard.hasImages, "image kept")
    }

    func testUnrelatedImageGetsNoLatex() {
        let window = makeWindow()
        show("Keep $y^3$ alive", in: makeLabel(in: window))
        pasteboard.image = UIGraphicsImageRenderer(size: CGSize(width: 30, height: 20)).image { context in
            UIColor.red.setFill(); context.fill(CGRect(x: 0, y: 0, width: 30, height: 20))
        }
        postChange()
        XCTAssertNil(pasteboard.string)
    }

    // MARK: - Copying text from MathTextView

    func copySelection(of text: String) {
        let window = makeWindow()
        let textView = makeTextView(in: window)
        show(text, in: textView)
        textView.selectedRange = NSRange(location: 0, length: content(textView).length)
        textView.copy(nil) // used to throw: the plain text was an attributed string
    }

    func testCopyTextWithEquation() {
        copySelection(of: "Area $x^2 + y^2$ end")
        XCTAssertEqual(pasteboard.string, "Area $x^2 + y^2$ end", "plain text with the LaTeX")
        XCTAssertTrue(pasteboard.hasImages, "equation image included")
    }

    func testCopyGivesAsciiLatex() {
        copySelection(of: "It’s $f’(x)$ – see $\\text{“a”}$")
        XCTAssertEqual(pasteboard.string, "It’s $f'(x)$ – see $\\text{“a”}$", "only the math outside \\text changes")
    }

    func testCopyKeepsNarrowSpaces() {
        let nnbsp = "\u{202F}"
        copySelection(of: "Bonjour\(nnbsp)!\n$x$\nfin")
        XCTAssertEqual(pasteboard.string, "Bonjour\(nnbsp)!\n$x$\nfin")
    }

    func testCopyTextWithoutEquation() {
        copySelection(of: "Just text")
        XCTAssertEqual(pasteboard.string, "Just text")
        XCTAssertFalse(pasteboard.hasImages)
    }
}
#endif
