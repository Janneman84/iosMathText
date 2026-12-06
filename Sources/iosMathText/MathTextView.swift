//
//  MathTextView.swift
//  iosMathTextView
//
//  Created by Jan de Vries on 13/06/2026.
//

#if canImport(UIKit)
import UIKit
import iosMath

@available(*, deprecated, message: "renamed to 'MathTextView'")
open class iosMathTextView: MathTextView {}

/// TextView that scans for LaTeX tags in the text and replaces them with LaTeX styled inline images of the containing equations.
/// Set math font with `mathFont` or `setMathFont()`, then set either `text` or `attributedText` like normal.
///
/// If you are using parsers for e.g. Markdown or HTML you should first preparse the text for math with the `preparseMath()` (attributed) string extension.
/// This prevents other parsers from messing with the LaTeX code. Once finished parsing set the text or attributedText to this view.
///
open class MathTextView: UITextView, UIGestureRecognizerDelegate  {

    // MARK: - Initializer overrides
    
    public override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        initialize()
    }
    
    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        initialize()
    }
    
    
    var initialized = false
    
    func initialize() {
        guard !initialized else { return }
        initialized = true
        desiredTextAlignment = textAlignment
        
        NotificationCenter.default.addObserver(self, selector: #selector(scheduleUpdateMath), name: UIContentSizeCategory.didChangeNotification, object: nil)
        if #available(iOS 17.0, tvOS 17.0, *) {
            registerForTraitChanges(Self.mathAppearanceTraits) { (view: MathTextView, _: UITraitCollection) in
                view.scheduleUpdateMath()
            }
        }
        #if os(iOS)
        NotificationCenter.default.addObserver(self, selector: #selector(didBeginEditing), name: UITextView.textDidBeginEditingNotification, object: self)
        NotificationCenter.default.addObserver(self, selector: #selector(didEndEditing), name: UITextView.textDidEndEditingNotification, object: self)
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tapGesture.cancelsTouchesInView = false
        tapGesture.delegate = self
        addGestureRecognizer(tapGesture)
        // Dragged text gets the equations' LaTeX (see MathTextDragDelegate). Only if the app hasn't set its own drag delegate.
        if textDragDelegate == nil {
            textDragDelegate = mathDragDelegate
        }
        #endif
    }
    
    
    // MARK: - Public Interface
    
    /// Instance MathTextView with the math font properties.
    /// - Parameters:
    ///   - mathFontName: Add `import iosMath` and you should be able to access consts that start with `MTFontName`.  Defaults to MTFontNameLatinModern.
    ///   - inlineScale: Sets the size factor of the math font relative to the text. Use a value over 5 for absolute size. Defaults to 1.1.
    ///   - displayScale: Same as inlineScale but for centered isolated math. Defaults to 1.2.
    ///   - ignore$: Set to true to not look for LaTeX between $ .. $ and $$ ... $$.
    @objc public convenience init(mathFontName: String, inlineScale: CGFloat, displayScale: CGFloat, ignore$: Bool = false) {
        self.init(frame: .zero)
        self.ignore$ = ignore$
        self.mathFont = (name: mathFontName, inlineScale: inlineScale, displayScale: displayScale)
    }

    /// Sets the math font properties.
    /// - Parameters:
    ///   - name: Add `import iosMath` and you should be able to access consts that start with `MTFontName`.  Defaults to MTFontNameLatinModern.
    ///   - inlineScale: Sets the size factor of the math font relative to the text. Use a value over 5 for absolute size. Defaults to 1.1.
    ///   - displayScale: Same as inlineScale but for centered isolated math. Defaults to 1.2.
    @objc open func setMathFont(name: String, inlineScale: CGFloat, displayScale: CGFloat) {
        mathFontName = name
        mathFontScaleInline = max(0, inlineScale)
        mathFontScaleDisplay = max(0, displayScale)
        scheduleUpdateMath()
    }

    /// Sets the math font properties with a tuple, alternative to setMathFont().
    /// - Parameters:
    ///   - name: Add `import iosMath` and you should be able to access consts that start with `MTFontName`.  Defaults to MTFontNameLatinModern.
    ///   - inlineScale: Sets the size factor of the math font relative to the text. Use a value over 5 for absolute size. Defaults to 1.1.
    ///   - displayScale: Same as inlineScale but for centered isolated math. Defaults to 1.2.
    open var mathFont: (name: String, inlineScale: CGFloat, displayScale: CGFloat) = (MTFontNameLatinModern, 1.1, 1.2) { didSet {
        mathFontName = mathFont.name
        mathFontScaleInline = max(0, mathFont.inlineScale)
        mathFontScaleDisplay = max(0, mathFont.displayScale)
        scheduleUpdateMath()
    }}
    
    /// Set true to not look for LaTeX between $ ... $ and $$ .... $$.
    @objc public var ignore$: Bool = false { didSet {
        var isEditing = false
        #if os(iOS)
        isEditing = isEditable && isFirstResponder
        #endif
        if oldValue != ignore$, attributedText != nil, !isEditing {
            attributedText = replaceAttachmentsWithLatex(updateSelection: false)
        }
    }}
    
    
    // MARK: - Custom Private Properties

    // When text only contains a centered equation textAlignment gets changed to .centered.
    // Use tempAlignment to set the textAlignment back to its original alignment.
    var desiredTextAlignment: NSTextAlignment!
    var layingoutSubviews = false
    var updateScheduled = false
    
    var mathFontName: String = MTFontNameLatinModern
    var mathFontScaleInline: CGFloat = 1.1
    var mathFontScaleDisplay: CGFloat = 1.2
    
    
    // MARK: - Property overrides
    
    open override var text: String! {
        get {
            return replaceAttachmentsWithLatex(updateSelection: false)?.string
        }
        set {
            updateScheduled = false
            super.textAlignment = desiredTextAlignment
            super.text = newValue
        }
    }

    open override var attributedText: NSAttributedString! {
        get {
            return super.attributedText
        }
        set {
            updateScheduled = false
            super.textAlignment = desiredTextAlignment ?? textAlignment
            
            let unparsedMath = newValue?.unparseMath()
            if !isFirstResponder, let latexedAttributedText = unparsedMath?.parseMath(
                ignore$: ignore$
            ) {
                super.attributedText = latexedAttributedText
                scheduleUpdateMath()
            } else {
                super.attributedText = unparsedMath
            }
            
            // when setting attributed string with no attributes the alignment gets set to natural
            if textAlignment == .natural {
                desiredTextAlignment = .natural
            }
        }
    }
    
    open override var textAlignment: NSTextAlignment {
        get {
            return super.textAlignment
        }
        set {
            desiredTextAlignment = newValue
            super.textAlignment = newValue
            if let centeredDisplayMath = attributedText?.centerDisplayMath() {
                super.attributedText = centeredDisplayMath
            }
        }
    }
    
    open override var font: UIFont! {
        didSet {
            if font?.pointSize != oldValue?.pointSize {
                scheduleUpdateMath()
            }
        }
    }
    
    open override var textColor: UIColor! {
        didSet {
            if textColor != oldValue {
                scheduleUpdateMath()
            }
        }
    }
    
    
    // MARK: - Method overrides

    /// Traits that affect how equations are rendered: light/dark and contrast (colors baked into `\color` equations) and pixel density.
    @available(iOS 17.0, tvOS 17.0, *)
    static var mathAppearanceTraits: [UITrait] {
        [UITraitUserInterfaceStyle.self, UITraitAccessibilityContrast.self, UITraitDisplayScale.self]
    }

    // Re-render when this view's own appearance changes, which also covers windows/views with an overrideUserInterfaceStyle.
    // iOS 17+ uses registerForTraitChanges() instead (see initialize()).
    open override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if #available(iOS 17.0, tvOS 17.0, *) { return }
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection)
            || traitCollection.displayScale != previousTraitCollection?.displayScale {
            scheduleUpdateMath()
        }
    }

    
    open override func setNeedsLayout() {
        if !layingoutSubviews {
            super.setNeedsLayout()
        }
    }
    
    // This makes sure after calling layoutSubtreeIfNeeded() the frame gets updated instantly/correctly.
    open override func layoutIfNeeded() {
        updateMath()
        super.layoutIfNeeded()
    }

    open override func layoutSubviews() {
        layingoutSubviews = true
        updateMath()
        super.layoutSubviews()
        layingoutSubviews = false
    }
    
    
    // MARK: - Custom methods
    
    @objc func scheduleUpdateMath() {
        guard !updateScheduled else { return }
        updateScheduled = true
        setNeedsLayout()
    }
    
    func updateMath() {
        guard updateScheduled else { return }
        updateScheduled = false
        let scale = mathPixelDensity
        // Update in place rather than reassigning attributedText: that re-laid out the whole text and lost the selection.
        textStorage.updateMathInPlace(
            pixelDensity: scale,
            mathFontName: mathFontName,
            mathFontScaleInline: mathFontScaleInline,
            mathFontScaleDisplay: mathFontScaleDisplay,
            appearance: mathAppearance
        )
    }

    
    // MARK: - Editing
    
    @objc func didBeginEditing() {
        // selectedRange isn't available yet, so wait
        DispatchQueue.main.async() { [self] in
            _ = replaceAttachmentsWithLatex(updateSelection: true)
        }
    }
    
    @objc func didEndEditing() {
        attributedText = attributedText // trigger setter
    }
    
    /// Replaces all text attachments with their LaTeX string, preserving surrounding formatting and keeping the cursor position intact.
    func replaceAttachmentsWithLatex(updateSelection: Bool) -> NSMutableAttributedString? {
        guard attributedText != nil else { return nil }
        let mutableAttributedText = NSMutableAttributedString(attributedString: self.attributedText)
        let fullRange = NSRange(location: 0, length: mutableAttributedText.length)
        
        let originalSelectedRange = self.selectedRange
        var targetLocation = originalSelectedRange.location
        var targetLength = originalSelectedRange.length
        
        // 1. Structural tuple to store all planned modifications
        var modifications: [(range: NSRange, replacement: NSAttributedString)] = []
        
        // Step A: Scan for NSTextAttachments
        mutableAttributedText.enumerateAttributes(in: fullRange, options: []) { (attributes, range, stop) in
            if let attachment = attributes[.attachment] as? MathTextAttachment {
                let replacementText = attachment.latexWithTags
                
                var cleanAttributes = attributes
                cleanAttributes.removeValue(forKey: .attachment)
                
                // Remove paragraph style / text alignment to prevent layout shifts
                cleanAttributes.removeValue(forKey: .paragraphStyle)
                
                let replacementString = NSAttributedString(string: replacementText, attributes: cleanAttributes)
                modifications.append((range: range, replacement: replacementString))
            }
        }
        
        // Step B: Remove the narrow no-break spaces inserted by parseMath(), not ones from the original text
        for spacerRange in mutableAttributedText.mathSpacerRanges() {
            modifications.append((range: spacerRange, replacement: NSAttributedString(string: "")))
        }
        
        // 2. Sort all modifications by location in descending order (reversed)
        // This prevents indices from shifting while looping
        modifications.sort { $0.range.location > $1.range.location }
        
        // 3. Execute modifications backwards and correct the cursor position
        for mod in modifications {
            mutableAttributedText.replaceCharacters(in: mod.range, with: mod.replacement)
            
            // Calculate length delta (new text length minus old range length)
            let delta = mod.replacement.length - mod.range.length
            
            // Shift cursor location if the modification happened before the cursor
            if mod.range.location < originalSelectedRange.location {
                targetLocation += delta
            }
            
            // Adjust selection length if the modification happened inside the current selection
            if mod.range.location >= originalSelectedRange.location &&
               (mod.range.location + mod.range.length) <= (originalSelectedRange.location + originalSelectedRange.length) {
                targetLength += delta
            }
        }
        
        if updateSelection {
            // 4. Update text view content and safely assign the adjusted selection range
            super.attributedText = mutableAttributedText
            
            let safeLocation = max(0, min(targetLocation, mutableAttributedText.length))
            let safeLength = max(0, min(targetLength, mutableAttributedText.length - safeLocation))
            select(self)
            self.selectedRange = NSRange(location: safeLocation, length: safeLength)
            self.scrollRangeToVisible(self.selectedRange)
        }
        
        return mutableAttributedText
    }
    
    #if os(iOS)
    // Allow the system's text selection gestures to run alongside your tap gesture
    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }
    
    // Process tapping on an equation to place the cursor accordingly
    @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
        guard gesture.state == .recognized, isEditable else { return }
        
        let touchLocation = gesture.location(in: self)
        guard let textPosition = closestPosition(to: touchLocation) else { return }
        let characterIndex = offset(from: beginningOfDocument, to: textPosition)
        
        // Scenario A: Tapping the left half. The index is exactly the attachment's index.
        if characterIndex < attributedText.length {
            let attributes = attributedText.attributes(at: characterIndex, effectiveRange: nil)
            if attributes[.attachment] != nil {
                // Cursor should be placed directly after the attachment, so index + 1
                selectedRange = NSRange(location: characterIndex + 1, length: 0)
                becomeFirstResponder()
                return
            }
        }
        
        // Scenario B: Tapping the right half. The engine already returns the index AFTER the attachment.
        // The attachment itself is located one position back (characterIndex - 1).
        let previousIndex = characterIndex - 1
        if previousIndex >= 0 && previousIndex < attributedText.length {
            let attributes = attributedText.attributes(at: previousIndex, effectiveRange: nil)
            if attributes[.attachment] != nil {
                // The characterIndex we received is already directly after the attachment.
                // No +1 needed here, preventing the cursor from jumping too far.
                selectedRange = NSRange(location: characterIndex, length: 0)
                becomeFirstResponder()
                return
            }
        }
    }

    // MARK: - Look Up / Translate

    // When the selection contains equations, the edit menu's "Look Up" and "Translate" (and other system actions that use the
    // selected text, such as Share) get the text with the equations' LaTeX instead of gaps.
    // UIKit's edit menu actions ask for the selected text via text(in:), where each equation is a single attachment character.
    // Equations are only attachments while not editing (editing shows their LaTeX), so returning LaTeX for exactly the selected
    // range never reaches the keyboard, autocorrect or dictation.
    open override func text(in range: UITextRange) -> String? {
        guard let latex = latexForSelection(matching: range) else {
            return super.text(in: range)
        }
        return latex
    }

    /// The selected text with the equations' LaTeX, if `range` is exactly the selection and it contains equations.
    func latexForSelection(matching range: UITextRange) -> String? {
        let selection = selectedRange
        guard selection.length > 0, let attributedText, NSMaxRange(selection) <= attributedText.length,
              offset(from: beginningOfDocument, to: range.start) == selection.location,
              offset(from: range.start, to: range.end) == selection.length,
              selectionContainsMath else { return nil }
        return attributedText.attributedSubstring(from: selection).replaceAttachmentsWithLatex().string
    }

    var selectionContainsMath: Bool {
        let range = selectedRange
        guard range.length > 0, let attributedText, NSMaxRange(range) <= attributedText.length else { return false }
        var found = false
        attributedText.enumerateAttribute(.attachment, in: range, options: []) { value, _, stop in
            if value is MathTextAttachment { found = true; stop.pointee = true }
        }
        return found
    }

    // MARK: - Dragging

    /// Strong reference: `textDragDelegate` is weak.
    private let mathDragDelegate = MathTextDragDelegate()

    /// Drag items for `range` when it contains equations: one item with the text with the equations' LaTeX and, for a single
    /// equation, also its image. UIKit's own drag has an attachment character per equation (or nothing for a single equation).
    func dragItemsWithLatex(for range: UITextRange) -> [UIDragItem]? {
        guard let attributedText else { return nil }
        let location = offset(from: beginningOfDocument, to: range.start)
        let nsRange = NSRange(location: location, length: offset(from: range.start, to: range.end))
        guard nsRange.length > 0, location >= 0, NSMaxRange(nsRange) <= attributedText.length else { return nil }
        let dragged = attributedText.attributedSubstring(from: nsRange)
        let attachments = mathAttachments(in: dragged)
        guard !attachments.isEmpty else { return nil }

        let provider = NSItemProvider(object: dragged.replaceAttachmentsWithLatex().string as NSString)
        if nsRange.length == 1, let image = attachments.first?.image {
            provider.registerObject(image, visibility: .all)
        }
        return [UIDragItem(itemProvider: provider)]
    }

    private func mathAttachments(in string: NSAttributedString) -> [MathTextAttachment] {
        var result: [MathTextAttachment] = []
        string.enumerateAttribute(.attachment, in: NSRange(location: 0, length: string.length), options: []) { value, _, _ in
            if let attachment = value as? MathTextAttachment { result.append(attachment) }
        }
        return result
    }

    open override func copy(_ sender: Any?) {

        // Find text attachments and replace them with their respective LaTeX string,
        // then include the selected images and add it all to the pasteboard.
        
        var items = [[String: Any]]()
        let mutableAttributedSubstring = NSMutableAttributedString(attributedString: attributedText.attributedSubstring(from: selectedRange))
        
        mutableAttributedSubstring.enumerateAttribute(.attachment, in: NSRange(0..<mutableAttributedSubstring.length) , options: []) { (value, range, pointer) in
            if let textAttachment = value as? MathTextAttachment, let image = textAttachment.image {
                items.append(["public.png" : image])
            }
        }

        // Must be a String: an attributed string isn't a valid property list type for plain text, and UIPasteboard throws
        items.insert(["public.utf8-plain-text" : mutableAttributedSubstring.replaceAttachmentsWithLatex().string], at: 0)
        MathPasteboardObserver.shared.pasteboard.items = items // the general pasteboard (replaceable for testing)

    }
    #endif
}
#endif

#if os(iOS)
/// Installed as MathTextView's `textDragDelegate` (unless the app sets its own) so dragged text has the equations' LaTeX.
final class MathTextDragDelegate: NSObject, UITextDragDelegate {
    func textDraggableView(_ textDraggableView: UIView & UITextDraggable, itemsForDrag dragRequest: UITextDragRequest) -> [UIDragItem] {
        guard let textView = textDraggableView as? MathTextView,
              let items = textView.dragItemsWithLatex(for: dragRequest.dragRange) else {
            return dragRequest.suggestedItems
        }
        return items
    }
}
#endif
