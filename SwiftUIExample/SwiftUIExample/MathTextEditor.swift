//
//  MathTextEditor.swift
//  SwiftUIExample
//
//  SwiftUI bridge for iosMathText's MathTextView (UITextView on iOS/tvOS, NSTextView on macOS).
//
//  Things to keep in mind about MathTextView when bridging it:
//
//  - Reading `text` (UIKit) / `string` (AppKit) is not a plain property read: it rebuilds the LaTeX
//    source by replacing every equation image with its LaTeX code. So never compare or read it in
//    update(UI|NS)View; keep track of the last synced value in the coordinator instead.
//  - Setting the text re-parses all LaTeX into (new) equation attachments, which also resets the
//    selection and scroll position. Only set it when the binding really changed, and never while
//    the user is editing (on UIKit, a set while first responder skips parsing altogether).
//  - While editing, the view shows raw LaTeX. When editing ends (resigning first responder) the
//    view re-parses its text by itself. That happens synchronously inside resignFirstResponder(),
//    and so do our delegate callbacks that write to bindings, so resigning is deferred out of the
//    SwiftUI update pass to avoid "Modifying state during view update".
//  - setMathFont() only schedules a re-render on the next layout pass, so it's cheap, but it's
//    still only called when the values actually changed.
//  - MathTextView turns smart quotes/dashes in LaTeX into ASCII, but autocorrect and text replacement
//    still silently change LaTeX (e.g. `i` becomes `I`). This editor is mainly for typing LaTeX, so
//    all these typing aids are turned off.
//
//  The `text` binding is updated when editing ends, not on every keystroke.
//  `isEditing` is driven by the view; setting it to false from SwiftUI ends editing.
//

import SwiftUI
import iosMathText

struct MathTextEditor {
    @Binding var text: String
    @Binding var isEditing: Bool
    var mathFontName: String
    var mathScale: Double
    #if os(tvOS)
    /// Lets SwiftUI scroll the text view with remote move commands, see MathTextScroller.
    var scroller: MathTextScroller?
    #endif

    @MainActor
    final class Coordinator: NSObject {
        var parent: MathTextEditor
        /// The text value the view and the binding last agreed on.
        var lastSyncedText: String
        var lastMathFontName: String?
        var lastMathScale: Double?

        init(_ parent: MathTextEditor) {
            self.parent = parent
            self.lastSyncedText = parent.text
        }

        func applyMathFontIfNeeded(to textView: MathTextView) {
            guard parent.mathFontName != lastMathFontName || parent.mathScale != lastMathScale else { return }
            lastMathFontName = parent.mathFontName
            lastMathScale = parent.mathScale
            let scale = CGFloat(parent.mathScale)
            textView.setMathFont(name: parent.mathFontName, inlineScale: scale, displayScale: scale * 1.1)
        }

        func setEditing(_ editing: Bool) {
            if parent.isEditing != editing {
                parent.isEditing = editing
            }
        }

        /// Called when editing finished, with the LaTeX source of the view's text.
        func didFinishEditing(text: String) {
            lastSyncedText = text
            if parent.text != text {
                parent.text = text
            }
            setEditing(false)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
}

// MARK: - UIKit (iOS / tvOS)

#if canImport(UIKit)
import UIKit

extension MathTextEditor: UIViewRepresentable {

    func makeUIView(context: Context) -> MathTextView {
        let textView = MathTextView(frame: .zero, textContainer: nil)
        let coordinator = context.coordinator
        textView.delegate = coordinator

        textView.font = .preferredFont(forTextStyle: .body)
        textView.adjustsFontForContentSizeCategory = true
        textView.textColor = .label
        textView.backgroundColor = .clear
        textView.isScrollEnabled = true
        textView.textContainerInset = UIEdgeInsets(top: 16, left: 12, bottom: 16, right: 12)

        // Fill whatever space SwiftUI offers instead of sizing to the text.
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            textView.setContentHuggingPriority(.defaultLow, for: axis)
            textView.setContentCompressionResistancePriority(.defaultLow, for: axis)
        }

        #if os(iOS)
        textView.isEditable = true
        textView.alwaysBounceVertical = true
        textView.keyboardDismissMode = .interactive
        textView.autocorrectionType = .no
        textView.autocapitalizationType = .none
        textView.spellCheckingType = .no
        textView.smartQuotesType = .no
        textView.smartDashesType = .no
        textView.smartInsertDeleteType = .no
        #elseif os(tvOS)
        // Not editable on tvOS. Focus and scrolling are handled on the SwiftUI side, see MathTextScroller.
        scroller?.textView = textView
        #endif

        coordinator.applyMathFontIfNeeded(to: textView)
        textView.text = text
        coordinator.lastSyncedText = text
        return textView
    }

    func updateUIView(_ textView: MathTextView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self

        #if os(tvOS)
        scroller?.textView = textView
        #endif

        coordinator.applyMathFontIfNeeded(to: textView)

        if text != coordinator.lastSyncedText, !textView.isFirstResponder {
            coordinator.lastSyncedText = text
            textView.text = text
        }

        // Only when editing ended: a non-editable iOS text view is first responder while text is selected, keep that selection.
        #if os(iOS)
        let mayResign = textView.isEditable
        #else
        let mayResign = true // tvOS: unchanged
        #endif
        if !isEditing, textView.isFirstResponder, mayResign {
            // Deferred: resigning makes MathTextView re-parse and calls our delegate, which writes bindings.
            DispatchQueue.main.async { [weak textView] in
                _ = textView?.resignFirstResponder()
            }
        }
    }
}

extension MathTextEditor.Coordinator: UITextViewDelegate {
    func textViewDidBeginEditing(_ textView: UITextView) {
        setEditing(true)
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        // MathTextView's `text` getter returns the LaTeX source, also after it re-parsed the equations.
        didFinishEditing(text: textView.text ?? "")
    }
}

#if os(tvOS)
/// Scrolls the text view in response to remote move commands (D-pad presses and swipes).
///
/// On tvOS the remote can only interact with the focused view, and SwiftUI's focus system doesn't look
/// inside a UIViewRepresentable, not even when the UIKit view returns true from canBecomeFocused.
/// So the representable is made focusable on the SwiftUI side with `.focusable()`, and its
/// `.onMoveCommand` drives scrolling through this object.
/// Pressing up moves focus out of the text view when there's a focusable view above it, even when it
/// isn't scrolled to the top yet. `isAtTop` lets the UI block that (e.g. by disabling the views above).
@MainActor @Observable
final class MathTextScroller {
    @ObservationIgnored fileprivate weak var textView: UITextView?
    private(set) var isAtTop = true

    /// Scrolls up or down by a fraction of the visible height. Left/right are ignored.
    func scroll(_ direction: MoveCommandDirection) {
        guard let textView else { return }
        let step: CGFloat
        switch direction {
        case .up:   step = -textView.bounds.height / 3
        case .down: step = textView.bounds.height / 3
        default:    return
        }
        let insets = textView.adjustedContentInset
        let minY = -insets.top
        let maxY = max(minY, textView.contentSize.height + insets.bottom - textView.bounds.height)
        let y = min(max(textView.contentOffset.y + step, minY), maxY)
        isAtTop = y - minY < 1 // tolerance: the fractional step can leave the offset a hair above the top
        textView.setContentOffset(CGPoint(x: textView.contentOffset.x, y: y), animated: true)
    }
}
#endif
#endif

// MARK: - AppKit (macOS)

#if os(macOS)
import AppKit

extension MathTextEditor: NSViewRepresentable {

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator

        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false

        // NSTextView.scrollableTextView() can't be used as it creates a plain NSTextView,
        // so set up the text view for vertical scrolling and width tracking manually.
        let textView = FocusReportingMathTextView(frame: NSRect(origin: .zero, size: scrollView.contentSize))
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: 12, height: 16)

        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 15)
        textView.textColor = .textColor
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false

        // NSTextView's textDidBeginEditing only fires on the first keystroke, so use first responder changes instead.
        textView.onFirstResponderChange = { [weak coordinator, weak textView] isFirstResponder in
            guard let coordinator, let textView else { return }
            if isFirstResponder {
                // Selecting text in a non-editable view makes it first responder too, but that isn't editing
                if textView.isEditable {
                    coordinator.setEditing(true)
                }
            } else {
                // MathTextView re-parsed in its didEndEditing handler by now; `string` returns the LaTeX source.
                coordinator.didFinishEditing(text: textView.string)
            }
        }

        coordinator.applyMathFontIfNeeded(to: textView)
        textView.string = text // MathTextView parses the LaTeX when its text storage changes
        coordinator.lastSyncedText = text

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? FocusReportingMathTextView else { return }
        let coordinator = context.coordinator
        coordinator.parent = self

        coordinator.applyMathFontIfNeeded(to: textView)

        let isFirstResponder = textView.window?.firstResponder === textView

        if text != coordinator.lastSyncedText, !isFirstResponder {
            coordinator.lastSyncedText = text
            textView.string = text
        }

        if !isEditing, isFirstResponder, textView.isEditable {
            // Only when editing ended: a non-editable view is first responder while text is selected, keep that selection.
            // Deferred: resigning makes MathTextView re-parse and calls back into the coordinator, which writes bindings.
            DispatchQueue.main.async { [weak textView] in
                guard let textView, let window = textView.window, window.firstResponder === textView else { return }
                window.makeFirstResponder(nil)
            }
        }
    }
}

/// MathTextView that reports first responder changes, and only becomes first responder through user interaction.
final class FocusReportingMathTextView: MathTextView {

    var onFirstResponderChange: ((Bool) -> Void)?

    override func becomeFirstResponder() -> Bool {
        // A SwiftUI window makes the first focusable view first responder when it appears, which would put
        // MathTextView into edit mode (showing raw LaTeX) right at launch. Only allow it for clicks and key events
        // (e.g. tabbing into the view).
        switch NSApp.currentEvent?.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown:
            break
        default:
            return false
        }
        let success = super.becomeFirstResponder()
        if success {
            onFirstResponderChange?(true)
        }
        return success
    }

    override func resignFirstResponder() -> Bool {
        let success = super.resignFirstResponder()
        if success {
            onFirstResponderChange?(false)
        }
        return success
    }
}
#endif
