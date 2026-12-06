//
//  ViewAndCacheTests.swift
//  iosMathTextTests
//

import XCTest
@testable import iosMathText

@MainActor
final class ViewAndCacheTests: XCTestCase {

    override func setUp() { MathImageCache.removeAll() }
    override func tearDown() { MathImageCache.costLimit = 32 * 1024 * 1024 }

    // MARK: - Round-tripping LaTeX through the views

    func testViewsReturnOriginalLatexIncludingNarrowSpaces() {
        let nnbsp = "\u{202F}"
        let original = "Bonjour\(nnbsp)!\n$x^2$\nfin à 9:41\(nnbsp)PM $y$\nend"
        let window = makeWindow()
        let label = makeLabel(in: window)
        show(original, in: label)
        XCTAssertEqual(mathAttachments(content(label)).count, 2)
        XCTAssertEqual(latexText(label), original)

        let textView = makeTextView(in: window)
        show(original, in: textView)
        XCTAssertEqual(mathAttachments(content(textView)).count, 2)
        XCTAssertEqual(latexText(textView), original)
    }

    // MARK: - Attachments are never shared between views

    func testViewsWithDifferentSizesDontAffectEachOther() {
        let window = makeWindow()
        let a = makeLabel(in: window, fontSize: 17)
        show("Area $x^2 + y^2$ and $\\frac{a}{b}$", in: a)
        let aAttachments = mathAttachments(content(a))
        let aSizes = aAttachments.map(\.fontSize), aImages = aAttachments.map(\.image)

        // Pass A's attributed text (with its attachments) to B, at another font size
        let b = makeLabel(in: window, fontSize: 13)
        let shared = NSMutableAttributedString(attributedString: content(a))
        shared.addAttribute(.font, value: TestFont.systemFont(ofSize: 13), range: NSRange(location: 0, length: shared.length))
        #if canImport(UIKit)
        b.attributedText = shared
        #else
        b.attributedStringValue = shared
        #endif
        relayout(b)
        let bAttachments = mathAttachments(content(b))

        XCTAssertEqual(bAttachments.count, 2)
        for (x, y) in zip(aAttachments, bAttachments) { XCTAssertFalse(x === y, "views must not share attachment objects") }
        XCTAssertEqual(aAttachments.map(\.fontSize), aSizes, "A keeps its size")
        for (image, attachment) in zip(aImages, aAttachments) { XCTAssertTrue(image === attachment.image, "A's images untouched") }
        XCTAssertNotEqual(bAttachments.map(\.fontSize), aSizes, "B rendered at its own size")
    }

    // MARK: - Image cache

    func testSameEquationSharesOneImage() {
        let window = makeWindow()
        let a = mathAttachments({ let l = makeLabel(in: window); show("$x^2 + y^2$ and $x^2 + y^2$", in: l); return content(l) }())
        let b = mathAttachments({ let l = makeLabel(in: window); show("Other $x^2 + y^2$", in: l); return content(l) }())
        let c = mathAttachments({ let l = makeLabel(in: window, fontSize: 30); show("Bigger $x^2 + y^2$", in: l); return content(l) }())
        XCTAssertNotNil(a[0].image)
        XCTAssertTrue(a[0].image === a[1].image, "same equation twice in one view: one image")
        XCTAssertTrue(a[0].image === b[0].image, "same equation in another view: the same image")
        XCTAssertFalse(a[0].image === c[0].image, "other size: its own image")
    }

    func testRemoveAllClearsEverything() {
        let window = makeWindow()
        show("$a$ and $\\frac{1}{$", in: makeLabel(in: window))
        XCTAssertFalse(MathTextAttachment.failedLatex.isEmpty)
        XCTAssertFalse(MathTextAttachment.mathFonts.isEmpty)
        MathImageCache.removeAll()
        XCTAssertTrue(MathTextAttachment.failedLatex.isEmpty)
        XCTAssertTrue(MathTextAttachment.mathFonts.isEmpty)
        let label = makeLabel(in: window)
        show("$a$", in: label)
        XCTAssertNotNil(mathAttachments(content(label)).first?.image, "renders again after emptying")
    }

    func testCostLimit() {
        XCTAssertEqual(MathImageCache.costLimit, 32 * 1024 * 1024)
        MathImageCache.costLimit = 1 // effectively no cache
        let window = makeWindow()
        let a = mathAttachments({ let l = makeLabel(in: window); show("$a^2$", in: l); return content(l) }())
        let b = mathAttachments({ let l = makeLabel(in: window); show("$a^2$", in: l); return content(l) }())
        XCTAssertNotNil(a[0].image)
        XCTAssertNotNil(b[0].image, "still renders when the cache can't hold anything")
    }

    #if canImport(AppKit) && !canImport(UIKit)
    func testCacheHitRestoresBoundsOnMac() {
        let window = makeWindow()
        let first = mathAttachments({ let l = makeLabel(in: window); show("$\\frac{a}{b}$", in: l); return content(l) }())[0]
        let second = mathAttachments({ let l = makeLabel(in: window); show("Again $\\frac{a}{b}$", in: l); return content(l) }())[0]
        XCTAssertTrue(first.image === second.image, "cache hit")
        XCTAssertEqual(first.bounds, second.bounds, "baseline offset (bounds) restored on a cache hit")
        XCTAssertNotEqual(first.bounds.origin.y, 0)
    }
    #endif
}
