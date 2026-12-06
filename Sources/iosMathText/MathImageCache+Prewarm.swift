//
//  MathImageCache+Prewarm.swift
//  iosMathText
//

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension MathImageCache {

    /// Renders the equations in `text` into the cache the way `label` would show them, so a label with the same settings
    /// later finds them there instead of rendering them. Useful to prepare upcoming table or collection view cells,
    /// e.g. in `tableView(_:prefetchRowsAt:)`.
    ///
    /// Everything that affects the rendered images is taken from `label`: its font and text color, math font and scales,
    /// `ignore$`, screen scale and light/dark appearance. Pass a label configured like the one that will show the text;
    /// for equations using `\color` it should also be in the same window (so it has the same appearance).
    ///
    /// Rendering happens on the main thread, so this moves the work earlier rather than off the main thread.
    public static func prewarm(_ text: String, like label: MathLabel) {
        _ = prewarmAttachments(NSAttributedString(string: text), like: label)
    }

    /// Renders the equations in `attributedText` into the cache the way `label` would show them.
    /// See `prewarm(_:like:)` for details.
    public static func prewarm(_ attributedText: NSAttributedString, like label: MathLabel) {
        _ = prewarmAttachments(attributedText, like: label)
    }

    /// `prewarm(_:like:)`, returning the rendered attachments in text order (their images are the cached ones). For tests.
    static func prewarmAttachments(_ attributedText: NSAttributedString, like label: MathLabel) -> [MathTextAttachment] {
        // As MathLabel.updateMath(): the label's font and color fill in where the text has no attributes of its own
        render(attributedText, ignore$: label.ignore$, scale: label.mathPixelDensity,
               mathFontName: label.mathFontName, inlineScale: label.mathFontScaleInline, displayScale: label.mathFontScaleDisplay,
               fallbackFontSize: label.font?.pointSize, fallbackColor: label.textColor, appearance: label.mathAppearance)
    }

    /// Renders the equations in `text` into the cache the way `textView` would show them.
    /// See `prewarm(_:like:)` for details.
    public static func prewarm(_ text: String, like textView: MathTextView) {
        _ = prewarmAttachments(text, like: textView)
    }

    /// `prewarm(_:like:)` for a text view, returning the rendered attachments in text order. For tests.
    static func prewarmAttachments(_ text: String, like textView: MathTextView) -> [MathTextAttachment] {
        // Setting `text` on a text view gives it the view's font and text color as attributes
        var attributes: [NSAttributedString.Key: Any] = [:]
        if let font = textView.font { attributes[.font] = font }
        if let textColor = textView.textColor { attributes[.foregroundColor] = textColor }
        return prewarmAttachments(NSAttributedString(string: text, attributes: attributes), like: textView)
    }

    /// Renders the equations in `attributedText` into the cache the way `textView` would show them.
    /// See `prewarm(_:like:)` for details.
    public static func prewarm(_ attributedText: NSAttributedString, like textView: MathTextView) {
        _ = prewarmAttachments(attributedText, like: textView)
    }

    /// `prewarm(_:like:)` for a text view, returning the rendered attachments in text order. For tests.
    static func prewarmAttachments(_ attributedText: NSAttributedString, like textView: MathTextView) -> [MathTextAttachment] {
        // As MathTextView.updateMath(): no fallbacks, attributes come from the text itself
        render(attributedText, ignore$: textView.ignore$, scale: textView.mathPixelDensity,
               mathFontName: textView.mathFontName, inlineScale: textView.mathFontScaleInline, displayScale: textView.mathFontScaleDisplay,
               fallbackFontSize: nil, fallbackColor: nil, appearance: textView.mathAppearance)
    }

    private static func render(_ attributedText: NSAttributedString, ignore$: Bool, scale: CGFloat,
                               mathFontName: String, inlineScale: CGFloat, displayScale: CGFloat,
                               fallbackFontSize: CGFloat?, fallbackColor: MTColor?, appearance: MTAppearance) -> [MathTextAttachment] {
        // Parsing creates new attachments; rendering them fills the cache. The attachments themselves aren't kept.
        let parsed = attributedText.unparseMath().parseMath(ignore$: ignore$)
        _ = parsed.renderMathAttachments(pixelDensity: scale, mathFontName: mathFontName,
                                         mathFontScaleInline: inlineScale, mathFontScaleDisplay: displayScale,
                                         fallbackFontSize: fallbackFontSize, fallbackColor: fallbackColor, appearance: appearance)
        var attachments: [MathTextAttachment] = []
        parsed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: parsed.length), options: []) { value, _, _ in
            if let attachment = value as? MathTextAttachment { attachments.append(attachment) }
        }
        return attachments
    }
}

// The pixel density and appearance the views render with. Used by their updateMath() and by prewarm(), so both always match.
#if canImport(UIKit)
extension MathLabel {
    var mathPixelDensity: CGFloat { traitCollection.displayScale }
    var mathAppearance: MTAppearance { traitCollection }
}
extension MathTextView {
    var mathPixelDensity: CGFloat { traitCollection.displayScale }
    var mathAppearance: MTAppearance { traitCollection }
}
#elseif canImport(AppKit)
extension MathLabel {
    var mathPixelDensity: CGFloat { window?.backingScaleFactor ?? 2.0 }
    var mathAppearance: MTAppearance { effectiveAppearance }
}
extension MathTextView {
    var mathPixelDensity: CGFloat { window?.backingScaleFactor ?? 2.0 }
    var mathAppearance: MTAppearance { effectiveAppearance }
}
#endif
