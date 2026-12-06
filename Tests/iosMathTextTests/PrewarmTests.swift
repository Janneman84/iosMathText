//
//  PrewarmTests.swift
//  iosMathTextTests
//

import XCTest
@testable import iosMathText

@MainActor
final class PrewarmTests: XCTestCase {

    override func setUp() { MathImageCache.removeAll() }

    let text = "Area $x^2 + y^2$ and $$\\frac{a}{b}$$ and $\\color{#FF0000}{c} + d$"

    /// A view showing the text after prewarm() must use the very images prewarm() rendered, so nothing is rendered again.
    func testLabelUsesPrewarmedImages() {
        for dark in [false, true] {
            MathImageCache.removeAll()
            let window = makeWindow(dark: dark)
            let reference = makeLabel(in: window), shown = makeLabel(in: window)
            reference.mathFont.inlineScale = 1.3; shown.mathFont.inlineScale = 1.3
            let prewarmed = MathImageCache.prewarmAttachments(NSAttributedString(string: text), like: reference)
            show(text, in: shown)
            let images = mathAttachments(content(shown))
            XCTAssertEqual(prewarmed.count, 3)
            XCTAssertEqual(images.count, 3)
            for (warm, used) in zip(prewarmed, images) {
                XCTAssertNotNil(warm.image)
                XCTAssertTrue(warm.image === used.image, "cache hit (\(dark ? "dark" : "light")): \(used.latex)")
            }
        }
    }

    func testTextViewUsesPrewarmedImages() {
        for dark in [false, true] {
            MathImageCache.removeAll()
            let window = makeWindow(dark: dark)
            let reference = makeTextView(in: window), shown = makeTextView(in: window)
            let prewarmed = MathImageCache.prewarmAttachments(text, like: reference)
            show(text, in: shown)
            let images = mathAttachments(content(shown))
            XCTAssertEqual(images.count, 3)
            for (warm, used) in zip(prewarmed, images) {
                XCTAssertNotNil(warm.image)
                XCTAssertTrue(warm.image === used.image, "cache hit (\(dark ? "dark" : "light")): \(used.latex)")
            }
        }
    }

    func testOtherSettingsDontHit() {
        let window = makeWindow()
        let reference = makeLabel(in: window, fontSize: 17), bigger = makeLabel(in: window, fontSize: 30)
        let prewarmed = MathImageCache.prewarmAttachments(NSAttributedString(string: "$x^2$"), like: reference)
        show("$x^2$", in: bigger)
        XCTAssertFalse(prewarmed[0].image === mathAttachments(content(bigger))[0].image, "other font size renders its own image")
    }
}
