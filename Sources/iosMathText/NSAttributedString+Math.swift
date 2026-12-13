//
//  NSAttributedString+Math.swift
//  iosMathText
//
//  Created by Jan de Vries on 13/06/2026.
//

import iosMath

extension NSAttributedString.Key {
    /// Marks the narrow no-break space (U+202F) that `parseMath()` inserts after an equation followed by a newline.
    /// Only spaces carrying this attribute are removed when converting back to LaTeX, so U+202F characters
    /// that are part of the original text (French punctuation, number/time formatting) are preserved.
    static let mathSpacer = NSAttributedString.Key("iosMathText.mathSpacer")
}

extension NSAttributedString {

    /// The narrow no-break space inserted after an equation to work around a layout glitch.
    static let mathSpacerCharacter: unichar = 0x202F

    /// Ranges of the narrow no-break spaces inserted by `parseMath()`, in ascending order.
    /// Only U+202F characters carrying the `.mathSpacer` attribute are returned, so other text
    /// that happens to inherit the attribute is never removed.
    func mathSpacerRanges() -> [NSRange] {
        var ranges = [NSRange]()
        let string = self.string as NSString
        enumerateAttribute(.mathSpacer, in: NSRange(location: 0, length: length), options: []) { value, range, _ in
            guard value != nil else { return }
            for location in range.location..<NSMaxRange(range) where string.character(at: location) == Self.mathSpacerCharacter {
                ranges.append(NSRange(location: location, length: 1))
            }
        }
        return ranges
    }

    /**
     Checks for LaTeX math tags in the text and replaces them with LaTeX styled inline images of the containing equations. The equation font size will be relative to its surrounding text.

     - Parameter pixelDensity: This is typically obtained with `traitCollection.displayScale`.
     - Parameter mathFontName: Add `import iosMath` and you should be able to access consts that start with `MTFontName`.  Defaults to MTFontNameLatinModern.
     - Parameter mathFontScaleInline: Sets the size factor of the math font relative to the text. Use a value over 5 for absolute size. Defaults to 1.1.
     - Parameter mathFontScaleDisplay: Same as inlineScale but for centered isolated math. Defaults to 1.2.
     - Parameter ignore$: Set to true to not look for LaTeX between $ .. $ and $$ ... $$.
     - Returns: Attributed String
     */
    @MainActor
    func parseMath(
        ignore$: Bool
    ) -> NSAttributedString {
       
        let totalLength = self.length
        guard totalLength > 0 else { return self }

        let tempMutableString = NSMutableAttributedString(attributedString: self)

        // Copying an attributed string doesn't copy its attachments. Replace math attachments that are already in the
        // string (e.g. from `b.attributedText = a.attributedText`) with copies, so this view never updates
        // an attachment that another view is still showing. Only attributes change, so all ranges stay valid.
        tempMutableString.enumerateAttribute(.attachment, in: NSRange(location: 0, length: totalLength), options: []) { value, range, _ in
            if let attachment = value as? MathTextAttachment {
                tempMutableString.addAttribute(.attachment, value: attachment.copyForNewOwner(), range: range)
            }
        }

        guard let matches =
                (ignore$ ? NSMutableAttributedString.parseLatexRegexIgnore$ : NSMutableAttributedString.parseLatexRegex)?
                .matches(in: self.string, options: [], range: NSRange(location: 0, length: totalLength)),
              !matches.isEmpty else {
            return tempMutableString
        }

        // Cache the Swift String and its UTF16 view for fast access outside the loop
        let swiftString = self.string

        for match in matches.reversed() {
            let range = match.range
            guard range.location != NSNotFound else { continue }
            
            // Convert NSRange to native Swift Range<String.Index> in one optimized step
            guard let swiftRange = Range(range, in: swiftString) else { continue }
            let matchedSubstring = swiftString[swiftRange]
            
            // Get the first two characters to check the tag via prefix
            let tag = matchedSubstring.prefix(2)
            let isCentered = tag == "\\[" || tag == "$$"
            let isInsetTwo = isCentered || tag == "\\("
            let inset = isInsetTwo ? 2 : 1

            // Check for invisible text attachment (if the next character is a newline and NOT the last character of the text)
            var addNarrowSpace = false
            let nextIndexInUtf16 = range.location + range.length
            if nextIndexInUtf16 < totalLength {
                let nextCharIndex = String.Index(utf16Offset: nextIndexInUtf16, in: swiftString)
                if nextCharIndex < swiftString.endIndex && swiftString[nextCharIndex] == "\n" {
                    // The newline is only valid if it is not the very last character of the string
                    let afterNewlineIndex = swiftString.index(after: nextCharIndex)
                    addNarrowSpace = afterNewlineIndex < swiftString.endIndex
                }
            }
            
            // Extract the LaTeX code safely using Substring methods without manual index calculations
            guard matchedSubstring.count >= (inset * 2) else { continue }
            let latexSubstring = matchedSubstring.dropFirst(inset).dropLast(inset)
            
            // Typographic quotes, dashes etc. (smart quotes/dashes, pasted text) become ASCII, which iosMath requires,
            // so the text, copy and editing all have the LaTeX as rendered
            let substringStr = String(matchedSubstring).normalizedForMath() // LaTeX + tags
            let latexStr = String(latexSubstring).normalizedForMath()
            let mode: MTMathUILabelMode = isCentered ? .display : .text
            
            let attachment = MathTextAttachment()
            if #available(iOS 15.0, tvOS 15.0, macOS 12.0, *) {
                attachment.allowsTextAttachmentView = false
            }
            _ = attachment.update(latex: latexStr, substring: substringStr, mode: mode, updateImage: false)

            var attrs = self.attributes(at: range.location, effectiveRange: nil)
            
            if isCentered {
                let centeredParagraphStyle: NSMutableParagraphStyle
                if let existingStyle = attrs[.paragraphStyle] as? NSParagraphStyle {
                    centeredParagraphStyle = existingStyle.mutableCopy() as! NSMutableParagraphStyle
                } else {
                    centeredParagraphStyle = NSMutableParagraphStyle()
                }
                centeredParagraphStyle.alignment = .center
                attrs[.paragraphStyle] = centeredParagraphStyle
            }
            
            let replacement = NSMutableAttributedString(attachment: attachment)
            if addNarrowSpace {
                replacement.append(NSAttributedString(string: String(utf16CodeUnits: [Self.mathSpacerCharacter], count: 1)))
            }
            
            replacement.addAttributes(attrs, range: NSRange(location: 0, length: replacement.length))
            if addNarrowSpace {
                // Tag the inserted space so only this one gets removed again in replaceAttachmentsWithLatex()
                replacement.addAttribute(.mathSpacer, value: true, range: NSRange(location: replacement.length - 1, length: 1))
            }
            tempMutableString.replaceCharacters(in: range, with: replacement)
        }
        return tempMutableString
    }
    
    @MainActor
    func updateMath(
        pixelDensity scale: CGFloat,
        mathFontName: String = MTFontNameLatinModern,
        mathFontScaleInline: CGFloat = 1.1,
        mathFontScaleDisplay: CGFloat = 1.2,
        // When fontsize/color can't be found in the attributed string UITextView will default to size 12.0 and black,
        // while UILabel defaults to its font.pointSize/textColor. The latter will have to be provided through the fallback args.
        fallbackFontSize: CGFloat? = nil,
        fallbackColor: MTColor? = nil,
        // The view's traitCollection (UIKit) or effectiveAppearance (AppKit). Colors are resolved against it,
        // and equations with baked-in colors are re-rendered when it changes (e.g. light → dark).
        appearance: MTAppearance? = nil
    ) -> NSAttributedString? {
        let result = renderMathAttachments(pixelDensity: scale, mathFontName: mathFontName, mathFontScaleInline: mathFontScaleInline,
                                           mathFontScaleDisplay: mathFontScaleDisplay, fallbackFontSize: fallbackFontSize,
                                           fallbackColor: fallbackColor, appearance: appearance)
        guard !result.changed.isEmpty else { return nil }
        guard !result.failed.isEmpty else { return self }
        // Copy once and apply all replacements (in reverse order, so earlier ranges stay valid)
        let attributedString = NSMutableAttributedString(attributedString: self)
        for failure in result.failed {
            attributedString.replaceCharacters(in: failure.range, with: failure.text)
        }
        return attributedString
    }

    /// Renders each equation's image for its surrounding font size and color (the attachments are updated in place).
    /// - Returns: The ranges of equations whose image changed, and for equations iosMath couldn't parse, their range with the raw
    ///   LaTeX text to show instead. Both are in descending order, so replacements can be applied one after another.
    @MainActor
    func renderMathAttachments(
        pixelDensity scale: CGFloat,
        mathFontName: String,
        mathFontScaleInline: CGFloat,
        mathFontScaleDisplay: CGFloat,
        fallbackFontSize: CGFloat?,
        fallbackColor: MTColor?,
        appearance: MTAppearance?
    ) -> (changed: [NSRange], failed: [(range: NSRange, text: NSAttributedString)]) {
        var changed: [NSRange] = []
        var failed: [(range: NSRange, text: NSAttributedString)] = []
        enumerateAttribute(.attachment, in: NSRange(location:0, length:length) , options: [.reverse]) { (value, range, pointer) in
            if let mathTextAttachment = value as? MathTextAttachment {
                let color = attribute(.foregroundColor, at: range.location, effectiveRange: nil) as? MTColor ?? (fallbackColor ?? .black)
                let fontScale = mathTextAttachment.mode == .display ? mathFontScaleDisplay : mathFontScaleInline
                let fontSize = (attribute(.font, at: range.location, effectiveRange: nil) as? MTFont)?.pointSize ?? (fallbackFontSize ?? 12.0)
                let mathFontSize = round(fontScale > 5 ? fontScale * scale : fontSize * fontScale * scale) / scale
                if mathTextAttachment.update(font: mathFontName, fontSize: mathFontSize, color: color, scale: scale, appearance: appearance) {
                    changed.append(range)
                }
                //in case of Latex parsing error just show as regular text:
                if mathTextAttachment.image == nil {
                    var attrs = attributes(at: range.location, effectiveRange: nil)
                    attrs.removeValue(forKey: .attachment) // plain text now, don't keep treating it as an attachment
                    failed.append((range, NSAttributedString(string: mathTextAttachment.latexWithTags, attributes: attrs)))
                }
            }
        }
        return (changed, failed)
    }
    
    /// Makes sure all .display equations are centered. Setting textAlignment can mess this up.
    func centerDisplayMath() -> NSAttributedString? {
        var mutable: NSMutableAttributedString?
        
        enumerateAttribute(.attachment, in: NSRange(0..<length) , options: []) { (value, range, pointer) in
            if (value as? MathTextAttachment)?.mode == .display {
                var attrs = attributes(at: range.location, effectiveRange: nil)
                let centeredParagraphStyle: NSMutableParagraphStyle = ((attrs[.paragraphStyle] as? NSObject)?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                if centeredParagraphStyle.alignment != .center {
                    centeredParagraphStyle.alignment = .center
                    attrs[.paragraphStyle] = centeredParagraphStyle
                    if mutable == nil {
                        mutable = self.mutableCopy() as? NSMutableAttributedString
                    }
                    mutable!.setAttributes(attrs, range: range)
                }
            }
        }
        return mutable
    }

    /// Revert to original string by finding text attachments and replace them with their LaTeX strings
    func replaceAttachmentsWithLatex() -> NSMutableAttributedString {
        
        var modifications = [(range: NSRange, string: NSAttributedString)]()
        let mutableAttributedSubstring = NSMutableAttributedString(attributedString: self)

        mutableAttributedSubstring.enumerateAttributes(in: NSRange(0..<mutableAttributedSubstring.length) , options: []) { (attributes, range, pointer) in
            if let textAttachment = attributes[.attachment] as? MathTextAttachment {
                // Keep the surrounding formatting, but the LaTeX is plain text now, not an attachment
                var textAttributes = attributes
                textAttributes.removeValue(forKey: .attachment)
                modifications.append((range, NSAttributedString(string: textAttachment.latexWithTags, attributes: textAttributes)))
            }
        }

        // Remove only the narrow no-break spaces inserted by parseMath(), not ones from the original text
        for spacerRange in mutableAttributedSubstring.mathSpacerRanges() {
            modifications.append((spacerRange, NSAttributedString()))
        }
        
        // Apply back to front so earlier ranges stay valid
        modifications.sort { $0.range.location > $1.range.location }
        for modification in modifications {
            mutableAttributedSubstring.replaceCharacters(in: modification.range, with: modification.string)
        }

        return mutableAttributedSubstring
    }

    /// Replaces all text alignment attributes with value `from` and changes it to `to`.
    func alterAlignment(from: NSTextAlignment, to: NSTextAlignment) -> NSAttributedString {
            let mutableString = NSMutableAttributedString(attributedString: self)
            let nsString = mutableString.string as NSString
            let fullRange = NSRange(location: 0, length: mutableString.length)
            
            guard fullRange.length > 0 else { return self }
            
            // Walk through string's paragraphs (separated by \n)
            var location = 0
            while location < nsString.length {
                let paragraphRange = nsString.paragraphRange(for: NSRange(location: location, length: 0))
                
                // Check paragraphStyle of the first character of the specific paragraph
                let currentStyle = mutableString.attribute(.paragraphStyle, at: paragraphRange.location, effectiveRange: nil) as? NSParagraphStyle
                
                if let existingStyle = currentStyle {
                    // Paragraph has an attribute: alter it only if it matches 'from'
                    if existingStyle.alignment == from {
                        let mutableStyle = existingStyle.mutableCopy() as! NSMutableParagraphStyle
                        mutableStyle.alignment = to
                        mutableString.addAttribute(.paragraphStyle, value: mutableStyle, range: paragraphRange)
                    }
                } else {
                    // Paragraph has NO attribute, make new style for just this paragraph
                    let newStyle = NSMutableParagraphStyle()
                    newStyle.alignment = to
                    mutableString.addAttribute(.paragraphStyle, value: newStyle, range: paragraphRange)
                }
                
                // Go to next paragraph
                location = NSMaxRange(paragraphRange)
            }
            
            return NSAttributedString(attributedString: mutableString)
        }
    
    /// Replaces all foreground color attributes with value `from` and changes it to `to`.
    func alterTextColor(from: MTColor, to: MTColor) -> NSAttributedString {
        let mutableString = NSMutableAttributedString(attributedString: self)
        let fullRange = NSRange(location: 0, length: self.length)
        
        mutableString.enumerateAttribute(.foregroundColor, in: fullRange, options: []) { value, range, _ in
            if let currentColor = value as? MTColor, currentColor == from {
                mutableString.addAttribute(.foregroundColor, value: to, range: range)
            }
        }
        
        return NSAttributedString(attributedString: mutableString)
    }
    
    /// Replaces all font attributes with value `from` and changes it to `to`.
    func alterFont(from: MTFont, to: MTFont) -> NSAttributedString {
        let mutableString = NSMutableAttributedString(attributedString: self)
        let fullRange = NSRange(location: 0, length: self.length)
        
        // Calculate how much bigger or smaller the font will be
        let scale = to.pointSize / from.pointSize
        
        let originalFontKey = NSAttributedString.Key("NSOriginalFont")
        
        mutableString.enumerateAttribute(.font, in: fullRange, options: []) { value, range, _ in
            if let currentFont = value as? MTFont, currentFont == from {
                // Remove NSOriginalFont attribute to prevent line height issues.
                mutableString.removeAttribute(originalFontKey, range: range)
                
                // Apply new font
                mutableString.addAttribute(.font, value: to, range: range)
                
                // Search for paragraph styles within this specific range and scale accordingly
                mutableString.enumerateAttribute(.paragraphStyle, in: range, options: []) { pValue, pRange, _ in
                    if let paragraphStyle = pValue as? NSParagraphStyle,
                       let mutableStyle = paragraphStyle.mutableCopy() as? NSMutableParagraphStyle {
                        
                        // Multiply absolute point values with the scale
                        mutableStyle.lineSpacing *= scale
                        mutableStyle.minimumLineHeight *= scale
                        mutableStyle.maximumLineHeight *= scale
                        mutableStyle.paragraphSpacing *= scale
                        mutableStyle.paragraphSpacingBefore *= scale
                        
                        // Overwrite the old style
                        mutableString.addAttribute(.paragraphStyle, value: mutableStyle, range: pRange)
                    }
                }
            }
        }
        return NSAttributedString(attributedString: mutableString)
    }
    
}

extension NSTextStorage {

    /// Like `updateMath()`, but applies the result in place: only the ranges of equations whose image changed are marked as
    /// edited (so only those get laid out and drawn again), and equations that failed to parse are replaced with their LaTeX.
    /// Unlike reassigning the whole text, this keeps the text view's selection and scroll position.
    /// - Returns: Whether anything changed.
    @MainActor
    @discardableResult
    func updateMathInPlace(
        pixelDensity scale: CGFloat,
        mathFontName: String,
        mathFontScaleInline: CGFloat,
        mathFontScaleDisplay: CGFloat,
        fallbackFontSize: CGFloat? = nil,
        fallbackColor: MTColor? = nil,
        appearance: MTAppearance? = nil
    ) -> Bool {
        let result = renderMathAttachments(pixelDensity: scale, mathFontName: mathFontName, mathFontScaleInline: mathFontScaleInline,
                                           mathFontScaleDisplay: mathFontScaleDisplay, fallbackFontSize: fallbackFontSize,
                                           fallbackColor: fallbackColor, appearance: appearance)
        guard !result.changed.isEmpty else { return false }
        let failedLocations = Set(result.failed.map { $0.range.location })
        beginEditing()
        // The attachments already hold their new images; tell the layout their ranges changed so they're measured and drawn again
        for range in result.changed where !failedLocations.contains(range.location) {
            edited(.editedAttributes, range: range, changeInLength: 0)
        }
        // Descending order, so earlier ranges stay valid
        for failure in result.failed {
            replaceCharacters(in: failure.range, with: failure.text)
        }
        endEditing()
        return true
    }
}
