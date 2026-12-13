//
//  TextViewTests.swift
//  iosMathTextTests
//
//  MathTextView specifics: in-place updates, first render, and on macOS selection colors and TextKit 1/2.
//  Not on tvOS, whose text views can't be selected.
//

#if os(iOS) || os(macOS)
import XCTest
@testable import iosMathText
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

@MainActor
final class TextViewTests: XCTestCase {

    override func setUp() { MathImageCache.removeAll() }

    /// Layout width of the equation at character `index`.
    func equationWidth(_ textView: MathTextView, at index: Int) -> CGFloat {
        #if canImport(UIKit)
        let start = textView.position(from: textView.beginningOfDocument, offset: index)!
        let end = textView.position(from: start, offset: 1)!
        return textView.firstRect(for: textView.textRange(from: start, to: end)!).width
        #else
        guard #available(macOS 12.0, *), let layoutManager = textView.textLayoutManager, let contentManager = layoutManager.textContentManager,
              let start = contentManager.location(contentManager.documentRange.location, offsetBy: index),
              let end = contentManager.location(start, offsetBy: 1), let range = NSTextRange(location: start, end: end) else { return -1 }
        layoutManager.ensureLayout(for: range)
        var width: CGFloat = 0
        layoutManager.enumerateTextSegments(in: range, type: .standard, options: []) { _, frame, _, _ in width += frame.width; return true }
        return width
        #endif
    }

    func attachmentIndices(_ textView: MathTextView) -> [Int] {
        let string = content(textView).string as NSString
        return (0..<string.length).filter { string.character(at: $0) == 0xFFFC }
    }

    func selectedRange(_ textView: MathTextView) -> NSRange {
        #if canImport(UIKit)
        return textView.selectedRange
        #else
        return textView.selectedRange()
        #endif
    }

    func select(_ range: NSRange, in textView: MathTextView) {
        #if canImport(UIKit)
        textView.selectedRange = range
        #else
        textView.setSelectedRange(range)
        #endif
    }

    // MARK: - First render

    func testFirstRender() throws {
        if #unavailable(macOS 12.0) { throw XCTSkip("needs TextKit 2 to measure the layout") }
        let window = makeWindow()
        let textView = makeTextView(in: window)
        show("Inline $x^2 + 1$ text\n$$\\frac{a}{b}$$\nBroken $\\frac{1}{$ here", in: textView)
        let string = content(textView).string as NSString
        XCTAssertEqual(mathAttachments(content(textView)).count, 2)
        XCTAssertTrue(string.contains("$\\frac{1}{$"), "broken LaTeX shown as text")
        let widths = attachmentIndices(textView).map { equationWidth(textView, at: $0) }
        XCTAssertTrue(widths.allSatisfy { $0 > 10 }, "equations have a real width in the layout: \(widths)")
        let display = attachmentIndices(textView).last!
        XCTAssertEqual((content(textView).attribute(.paragraphStyle, at: display, effectiveRange: nil) as? NSParagraphStyle)?.alignment, .center)
    }

    // MARK: - Updates in place

    func testUpdateKeepsSelectionAndResizesEquations() throws {
        if #unavailable(macOS 12.0) { throw XCTSkip("needs TextKit 2 to measure the layout") }
        let window = makeWindow(width: 400, height: 600)
        let textView = makeTextView(in: window, width: 400, height: 600)
        let text = (0..<40).map { "Paragraph \($0): text $x_{\($0)}^2 + \\frac{a}{b}$ and more words." }.joined(separator: "\n")
        show(text, in: textView)
        select(NSRange(location: 120, length: 15), in: textView)
        let index = attachmentIndices(textView)[1]
        let width = equationWidth(textView, at: index)

        textView.setMathFont(name: textView.mathFont.name, inlineScale: 1.5, displayScale: 1.2)
        relayout(textView)
        XCTAssertEqual(selectedRange(textView), NSRange(location: 120, length: 15), "selection kept (used to jump to the end)")
        XCTAssertGreaterThan(equationWidth(textView, at: index), width * 1.2, "equation grew with the scale")

        textView.setMathFont(name: textView.mathFont.name, inlineScale: 1.1, displayScale: 1.2)
        relayout(textView)
        XCTAssertEqual(equationWidth(textView, at: index), width, accuracy: 0.5, "and back")
        #if canImport(AppKit)
        XCTAssertNotNil(textView.textLayoutManager, "still on TextKit 2")
        #endif
    }

    // MARK: - Smart quotes/dashes in LaTeX become ASCII (parseMath), also when typed

    #if os(iOS)
    func testEndingEditingNormalizesTypedLatex() {
        let window = makeWindow()
        let textView = makeTextView(in: window)
        textView.isEditable = true
        show("Start", in: textView)
        XCTAssertTrue(textView.becomeFirstResponder())
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        textView.selectedRange = NSRange(location: 5, length: 0)
        textView.insertText(" It’s $f’(x)$ – see $\\text{“a”}$ and $f’") // as typed with smart quotes/dashes; the last $ isn't closed
        XCTAssertTrue(textView.resignFirstResponder())
        relayout(textView)
        XCTAssertEqual(latexText(textView), "Start It’s $f'(x)$ – see $\\text{“a”}$ and $f’", "only complete math blocks, outside \\text")
        XCTAssertEqual(mathAttachments(content(textView)).count, 2)
    }
    #elseif os(macOS)
    func testEndingEditingNormalizesTypedLatex() {
        let window = makeWindow()
        let textView = makeTextView(in: window)
        textView.isEditable = true
        show("Start", in: textView)
        window.makeFirstResponder(textView)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertTrue(textView.isEditing)
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        textView.insertText(" It’s $f’(x)$ – see $\\text{“a”}$ and $f’", replacementRange: textView.selectedRange()) // as typed
        window.makeFirstResponder(nil)
        relayout(textView)
        XCTAssertEqual(latexText(textView), "Start It’s $f'(x)$ – see $\\text{“a”}$ and $f’", "only complete math blocks, outside \\text")
        XCTAssertEqual(mathAttachments(content(textView)).count, 2)
    }
    #endif

    func testTextSetFromCodeGetsAsciiLatex() {
        let window = makeWindow()
        let textView = makeTextView(in: window)
        show("It’s $f’(x)$", in: textView)
        XCTAssertEqual(latexText(textView), "It’s $f'(x)$", "only the math changes")
    }

    #if canImport(AppKit)
    // MARK: - macOS: selection colors

    func testEquationsFollowSelectionColor() throws {
        guard #available(macOS 12.0, *) else { throw XCTSkip("TextKit 2") }
        let window = makeWindow()
        let textView = makeTextView(in: window)
        textView.textStorage!.setAttributedString(NSAttributedString(string: "A $a$ B $b$ C $c$",
            attributes: [.font: NSFont.systemFont(ofSize: 17), .foregroundColor: NSColor.systemRed]))
        textView.layoutSubtreeIfNeeded()
        // Select the 1st and 3rd equation (attachments at 2, 6 and 10). TextKit 2 only calls the plural method.
        textView.setSelectedRanges([NSValue(range: NSRange(location: 2, length: 1)), NSValue(range: NSRange(location: 10, length: 1))],
                                   affinity: .downstream, stillSelecting: false)
        XCTAssertEqual(mathAttachments(content(textView)).map { $0.color == .systemRed }, [false, true, false])
        textView.setSelectedRanges([NSValue(range: NSRange(location: 0, length: 0))], affinity: .downstream, stillSelecting: false)
        XCTAssertEqual(mathAttachments(content(textView)).map { $0.color == .systemRed }, [true, true, true], "red again after deselecting")
        XCTAssertNotNil(textView.textLayoutManager, "selecting doesn't switch the view to TextKit 1")
    }

    func testSelectionColorSurvivesReRendering() throws {
        guard #available(macOS 12.0, *) else { throw XCTSkip("TextKit 2") }
        // Red text, an equation selected, then the math font size changes (which re-renders all equations)
        let window = makeWindow()
        let textView = makeTextView(in: window)
        textView.textStorage!.setAttributedString(NSAttributedString(string: "A $a$ B $b$",
            attributes: [.font: NSFont.systemFont(ofSize: 17), .foregroundColor: NSColor.systemRed]))
        textView.layoutSubtreeIfNeeded()
        textView.setSelectedRanges([NSValue(range: NSRange(location: 2, length: 1))], affinity: .downstream, stillSelecting: false)
        XCTAssertEqual(mathAttachments(content(textView)).map { $0.color == .systemRed }, [false, true])

        textView.setMathFont(name: textView.mathFont.name, inlineScale: 1.5, displayScale: 1.2)
        textView.layoutSubtreeIfNeeded()
        let attachments = mathAttachments(content(textView))
        XCTAssertEqual(attachments.map { $0.color == .systemRed }, [false, true], "selected equation keeps the selection color")
        XCTAssertEqual(attachments[0].fontSize, attachments[1].fontSize, "and both have the new size")
    }

    // MARK: - macOS: context menu "Look Up" / "Translate"

    func contextMenu(for text: String) throws -> (MathTextView, NSMenu) {
        let window = makeWindow(width: 800)
        let textView = makeTextView(in: window, width: 800)
        show(text, in: textView)
        textView.setSelectedRange(NSRange(location: 0, length: content(textView).length))
        window.makeFirstResponder(textView)
        let event = NSEvent.mouseEvent(with: .rightMouseDown, location: textView.convert(NSPoint(x: 20, y: 10), to: nil), modifierFlags: [],
                                       timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        return (textView, try XCTUnwrap(textView.menu(for: event)))
    }

    func isTranslate(_ item: NSMenuItem) -> Bool { item.target.map { "\(type(of: $0))".contains("Translate") } ?? false }
    let ourLookUp = NSSelectorFromString("lookUpWithLatex:")

    func testContextMenuWithoutEquationIsUnchanged() throws {
        let (_, menu) = try contextMenu(for: "Plain words only here")
        let reveal = menu.items.filter { $0.identifier?.rawValue == "_rvMenuItemAction" }
        if reveal.isEmpty { throw XCTSkip("AppKit's Look Up/Translate items aren't available here") }
        XCTAssertTrue(menu.items.contains(where: isTranslate), "Translate kept")
        XCTAssertFalse(menu.items.contains { $0.action == ourLookUp }, "Apple's own Look Up kept")
    }

    func testContextMenuLooksUpLatexAndHidesTranslate() throws {
        let (textView, menu) = try contextMenu(for: "The area $x^2 + y^2$ is big")
        let lookUp = try XCTUnwrap(menu.items.first { $0.action == ourLookUp }, "Look Up replaced (or AppKit's items unavailable)")
        XCTAssertTrue(lookUp.target === textView)
        XCTAssertTrue(lookUp.title.contains("The area $x^2 + y^2$ is big"), "title shows the LaTeX, not gaps: \(lookUp.title)")
        XCTAssertFalse(menu.items.contains(where: isTranslate), "Translate removed")
    }

    func testContextMenuAdjustmentCanBeTurnedOff() throws {
        let window = makeWindow(width: 800)
        let textView = makeTextView(in: window, width: 800)
        textView.adjustsLookUpForMath = false
        show("The area $x^2 + y^2$ is big", in: textView)
        textView.setSelectedRange(NSRange(location: 0, length: content(textView).length))
        window.makeFirstResponder(textView)
        let event = NSEvent.mouseEvent(with: .rightMouseDown, location: textView.convert(NSPoint(x: 20, y: 10), to: nil), modifierFlags: [],
                                       timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        let menu = try XCTUnwrap(textView.menu(for: event))
        if !menu.items.contains(where: { $0.identifier?.rawValue == "_rvMenuItemAction" }) { throw XCTSkip("AppKit's Look Up/Translate items aren't available here") }
        XCTAssertFalse(menu.items.contains { $0.action == ourLookUp }, "AppKit's own Look Up")
        XCTAssertTrue(menu.items.contains(where: isTranslate), "Translate kept")
    }

    func testContextMenuShortensLongSelectionLikeAppKit() throws {
        let (_, menu) = try contextMenu(for: "A much longer sentence with lots of words before the equation $x^2$ and many more words after it")
        let lookUp = try XCTUnwrap(menu.items.first { $0.action == ourLookUp })
        XCTAssertTrue(lookUp.title.contains("…"), "shortened like AppKit's own title: \(lookUp.title)")
        XCTAssertTrue(lookUp.title.contains("A much longer"), lookUp.title)
    }

    // MARK: - macOS: dragging a selection (writeSelection)

    func dragPasteboard(_ text: String, select: (NSString) -> NSRange) -> NSPasteboard {
        let window = makeWindow()
        let textView = makeTextView(in: window)
        show(text, in: textView)
        textView.setSelectedRange(select(content(textView).string as NSString))
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("iosMathText.tests.drag"))
        pasteboard.clearContents()
        XCTAssertTrue(textView.writeSelection(to: pasteboard, types: textView.writablePasteboardTypes)) // what dragging does
        return pasteboard
    }

    func testDraggingTextWithEquationGivesLatex() {
        // Plain text editors (e.g. VS Code) used to get nothing for the equation
        let pasteboard = dragPasteboard("The area $x^2 + y^2$ is big") { NSRange(location: 0, length: $0.length) }
        XCTAssertEqual(pasteboard.string(forType: .string), "The area $x^2 + y^2$ is big")
        XCTAssertEqual(pasteboard.pasteboardItems?.count, 1, "one pasteboard item per dragging item")
    }

    func testDraggingSingleEquationGivesLatexAndImage() {
        let pasteboard = dragPasteboard("The area $x^2 + y^2$ is big") { $0.range(of: "\u{FFFC}") }
        XCTAssertEqual(pasteboard.string(forType: .string), "$x^2 + y^2$")
        // A drag has one dragging item and AppKit throws unless there's exactly one pasteboard item, so text and image share it
        XCTAssertEqual(pasteboard.pasteboardItems?.count, 1, "one pasteboard item per dragging item")
        XCTAssertNotNil(pasteboard.pasteboardItems?.first?.data(forType: .tiff), "image included in that item")
    }

    // MARK: - macOS: wide equations shrink on TextKit 1 and 2

    func checkShrinkCycles(_ textView: MathTextView, window: NSWindow) {
        textView.textStorage!.setAttributedString(NSAttributedString(string: "Before\n$$x_1 + x_2 + x_3 + x_4 + x_5 + x_6 + x_7 + x_8 + x_9 + x_{10} + x_{11} + x_{12}$$\nAfter",
            attributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.labelColor]))
        textView.layoutSubtreeIfNeeded(); window.displayIfNeeded()
        let attachment = mathAttachments(content(textView))[0]
        for (width, shrunk) in [(700.0, false), (120.0, true), (700.0, false), (120.0, true)] {
            textView.frame.size.width = width
            textView.layoutSubtreeIfNeeded(); window.displayIfNeeded()
            XCTAssertEqual(attachment.imageIsScaledDown, shrunk, "width \(width)")
            XCTAssertEqual(attachment.attachmentCell is PixelPerfectAttachmentCell, !shrunk, "pixel perfect cell only when it fits (width \(width))")
        }
    }

    func testWideEquationShrinksOnTextKit2() {
        let window = makeWindow(width: 800)
        checkShrinkCycles(makeTextView(in: window, width: 700), window: window)
    }

    func testWideEquationShrinksOnTextKit1() throws {
        guard #available(macOS 12.0, *) else { throw XCTSkip("needs init(usingTextLayoutManager:)") }
        let window = makeWindow(width: 800)
        let textView = MathTextView(usingTextLayoutManager: false)
        textView.frame = NSRect(x: 0, y: 0, width: 700, height: 300)
        textView.isEditable = false
        window.contentView!.addSubview(textView)
        XCTAssertNil(textView.textLayoutManager, "TextKit 1")
        checkShrinkCycles(textView, window: window)
    }
    #endif
}
#endif
