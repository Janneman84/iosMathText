//
//  AppearanceTests.swift
//  iosMathTextTests
//
//  Equations follow each view's own light/dark appearance, including window overrides.
//

import XCTest
@testable import iosMathText

@MainActor
final class AppearanceTests: XCTestCase {

    override func setUp() { MathImageCache.removeAll() }

    /// `\color` equation first: its uncolored part ("+ y") is drawn in the text color.
    let text = "$\\color{#FF0000}{x} + y$ and plain $z^2$"

    func luminance(_ attachment: MathTextAttachment) -> Double { textLuminance(cgImage(attachment.image!)) }

    func testLabelSwitchesLightDarkLight() {
        let window = makeWindow(dark: false)
        let label = makeLabel(in: window)
        show(text, in: label)
        let lightImages = mathAttachments(content(label)).map(\.image)
        XCTAssertLessThan(luminance(mathAttachments(content(label))[0]), 0.35, "light: dark ink")

        setDark(window, true); relayout(label)
        let dark = mathAttachments(content(label))
        XCTAssertGreaterThan(luminance(dark[0]), 0.65, "dark: light ink")
        XCTAssertFalse(dark[0].image === lightImages[0], "\\color equation re-rendered")
        #if canImport(UIKit)
        XCTAssertTrue(dark[1].image === lightImages[1], "plain equation is a template image, shared by light and dark")
        #else
        XCTAssertGreaterThan(luminance(dark[1]), 0.65, "macOS: plain equations are re-rendered too")
        #endif

        setDark(window, false); relayout(label)
        XCTAssertTrue(mathAttachments(content(label))[0].image === lightImages[0], "back to light: cached image reused")
    }

    func testTextViewSwitchesLightDark() {
        let window = makeWindow(dark: false)
        let textView = makeTextView(in: window)
        show(text, in: textView)
        XCTAssertLessThan(luminance(mathAttachments(content(textView))[0]), 0.35)
        setDark(window, true); relayout(textView)
        XCTAssertGreaterThan(luminance(mathAttachments(content(textView))[0]), 0.65)
    }

    func testDarkFromTheStart() {
        // E.g. an app launched in dark mode: the first render must already use dark colors
        for dark in [true, false] {
            MathImageCache.removeAll()
            let window = makeWindow(dark: dark)
            let label = makeLabel(in: window)
            show(text, in: label)
            let textView = makeTextView(in: window)
            show(text, in: textView)
            for (name, attachment) in [("label", mathAttachments(content(label))[0]), ("text view", mathAttachments(content(textView))[0])] {
                if dark {
                    XCTAssertGreaterThan(luminance(attachment), 0.65, "\(name), dark from the start")
                } else {
                    XCTAssertLessThan(luminance(attachment), 0.35, "\(name), light from the start")
                }
            }
        }
    }
}
