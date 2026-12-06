//
//  DragTests.swift
//  iosMathTextTests
//
//  iOS: dragging selected text gives the equations' LaTeX. There's no public way to start a drag in a test, so these ask
//  the text view's drag interaction for its items directly, with a minimal stand-in for the drag session.
//  Use a fresh text view per drag: the drag assistant ignores further drags after the first one.
//

#if os(iOS)
import XCTest
import UIKit
import UniformTypeIdentifiers
@testable import iosMathText

/// Minimal stand-in for a drag session, enough to ask a text view which items it would drag.
private final class FakeDragSession: NSObject, UIDragSession {
    let point: CGPoint
    init(point: CGPoint) { self.point = point }
    var localContext: Any?
    var items: [UIDragItem] = []
    func location(in view: UIView) -> CGPoint { point }
    var allowsMoveOperation: Bool { true }
    var isRestrictedToDraggingApplication: Bool { false }
    func hasItemsConforming(toTypeIdentifiers typeIdentifiers: [String]) -> Bool { false }
    func canLoadObjects(ofClass aClass: any NSItemProviderReading.Type) -> Bool { false }
}

private final class AppDragDelegate: NSObject, UITextDragDelegate {}

@MainActor
final class DragTests: XCTestCase {

    override func setUp() { MathImageCache.removeAll() }

    let text = "The area $x^2 + y^2$ is big"

    /// The items dragging `selection` (in the parsed text) would produce.
    func dragItems(selecting selection: (NSString) -> NSRange, configure: (MathTextView) -> Void = { _ in }) -> [UIDragItem] {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let viewController = UIViewController(); window.rootViewController = viewController; window.makeKeyAndVisible()
        let textView = MathTextView(frame: CGRect(x: 0, y: 100, width: 400, height: 200))
        textView.isEditable = false
        configure(textView)
        viewController.view.addSubview(textView)
        show(text, in: textView)
        _ = textView.becomeFirstResponder()
        textView.selectedRange = selection(content(textView).string as NSString)
        let rect = textView.firstRect(for: textView.selectedTextRange!)
        guard let interaction = textView.interactions.compactMap({ $0 as? UIDragInteraction }).first, let delegate = interaction.delegate else {
            XCTFail("no drag interaction"); return []
        }
        return delegate.dragInteraction(interaction, itemsForBeginning: FakeDragSession(point: CGPoint(x: rect.midX, y: rect.midY)))
    }

    func plainText(_ item: UIDragItem) -> String? {
        var result: String?
        let loaded = expectation(description: "plain text")
        _ = item.itemProvider.loadObject(ofClass: NSString.self) { object, _ in result = object as? String; loaded.fulfill() }
        wait(for: [loaded], timeout: 5)
        return result
    }

    func testDraggingTextWithEquationGivesLatex() {
        // UIKit's own drag had an attachment character for the equation, which plain text editors show as nothing
        let items = dragItems { NSRange(location: 0, length: $0.length) }
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first.flatMap(plainText), "The area $x^2 + y^2$ is big")
    }

    func testDraggingSingleEquationGivesLatexAndImage() {
        let items = dragItems { $0.range(of: "\u{FFFC}") }
        XCTAssertEqual(items.count, 1, "one item with both representations")
        XCTAssertEqual(items.first.flatMap(plainText), "$x^2 + y^2$")
        XCTAssertTrue(items.first?.itemProvider.canLoadObject(ofClass: UIImage.self) ?? false, "image included")
    }

    func testDraggingTextWithoutEquationIsUnchanged() {
        let items = dragItems { _ in NSRange(location: 0, length: 8) } // "The area"
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first.flatMap(plainText), "The area")
    }

    func testAppsOwnDragDelegateIsKept() {
        let window = makeWindow()
        let appDelegate = AppDragDelegate()
        let textView = makeTextView(in: window)
        XCTAssertNotNil(textView.textDragDelegate, "MathTextView installs its own by default")
        textView.textDragDelegate = appDelegate
        XCTAssertTrue(textView.textDragDelegate === appDelegate, "an app's own drag delegate takes over")
    }
}
#endif
