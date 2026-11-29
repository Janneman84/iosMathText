//
//  MathTextAttachment.swift
//  iosMathText
//
//  Created by Jan de Vries on 13/06/2026.
//

import iosMath

#if canImport(UIKit)
import UIKit
internal typealias MTColor = UIColor
internal typealias MTFont = UIFont
internal typealias MTImage = UIImage
/// The view's appearance (light/dark, contrast) that colors are resolved against when rendering an equation.
internal typealias MTAppearance = UITraitCollection
#elseif canImport(AppKit)
import AppKit
internal typealias MTColor = NSColor
internal typealias MTFont = NSFont
internal typealias MTImage = NSImage
/// The view's appearance (light/dark, contrast) that colors are resolved against when rendering an equation.
internal typealias MTAppearance = NSAppearance
#else
// Fallback for environments without UI frameworks (like Linux)
#error("Unsupported platform: requires UIKit or AppKit")
#endif


class MathTextAttachment: NSTextAttachment {

    /// One iosMath label reused for rendering every equation. All its properties are set on each render, and it's laid out
    /// explicitly before drawing: iosMath only builds the display list in layoutSubviews/layout, so without that a reused
    /// label would draw the previous equation (or this one at the previous position).
    @MainActor
    private static let mtMathUILabel = MTMathUILabel()

#if canImport(UIKit)
    private var renderingMode: UIImage.RenderingMode = .alwaysTemplate
    private(set) var color: MTColor = .label
#elseif canImport(AppKit)
    private(set) var color: MTColor = .labelColor
#endif

    /// Appearance of the view the image was last rendered for. Dynamic colors (e.g. `.label`) are resolved against it.
    private var appearance: MTAppearance?
    /// Identifies the rendered appearance, so a change (e.g. light → dark) can be detected even though the color object stays the same.
    private(set) var appearanceKey: String = ""

    private static func appearanceKey(for appearance: MTAppearance) -> String {
        #if canImport(UIKit)
        return "\(appearance.userInterfaceStyle.rawValue)-\(appearance.accessibilityContrast.rawValue)"
        #elseif canImport(AppKit)
        return appearance.name.rawValue
        #endif
    }

    /// Whether the rendered image has colors baked in, so it must be re-rendered when the appearance changes.
    /// On iOS/tvOS equations without `\color` are template images that the system tints when drawing, so they don't.
    private var imageDependsOnAppearance: Bool {
        #if canImport(UIKit)
        return renderingMode == .alwaysOriginal
        #elseif canImport(AppKit)
        return true
        #endif
    }

    private(set) var latex: String = ""
    private(set) var latexWithTags: String = "" // LaTeX + open/close tags
    private(set) var font: String = MTFontNameLatinModern

    private(set) var scale: CGFloat = 2
    private(set) var fontSize: CGFloat = 14
    private(set) var mode: MTMathUILabelMode = .text
    
    @MainActor
    func update(latex: String? = nil, substring: String? = nil, font: String? = nil, fontSize: CGFloat? = nil, color: MTColor? = nil, scale: CGFloat? = nil, mode: MTMathUILabelMode? = nil, appearance: MTAppearance? = nil, updateImage: Bool = true) -> Bool {

        let dontUpdateImage = !updateImage
        var updateImage = image == nil
        
        if let substring {
            self.latexWithTags = substring
        }
        if let latex, self.latex != latex {
            self.latex = latex
            #if os(iOS)
            MathPasteboardObserver.shared.register(self)
            #endif
            #if canImport(UIKit)
            renderingMode = latex.contains("color") ? .alwaysOriginal : .alwaysTemplate
            #endif
            updateImage = true
        }
        if let font, self.font != font {
            self.font = font
            updateImage = true
        }
        if let fontSize, self.fontSize != fontSize {
            self.fontSize = fontSize
            updateImage = true
        }
        if let scale, self.scale != scale {
            self.scale = scale
            updateImage = true
        }
        if let mode, self.mode != mode {
            self.mode = mode
            updateImage = true
        }
        if let color, self.color != color {
            self.color = color
            #if canImport(UIKit)
            if renderingMode == .alwaysOriginal {
                updateImage = true
            }
            #elseif canImport(AppKit)
            updateImage = true
            #endif
        }
        // Appearance changes (e.g. light → dark) are handled by the views, which pass their own appearance here.
        if let appearance {
            let key = Self.appearanceKey(for: appearance)
            self.appearance = appearance
            if self.appearanceKey != key {
                self.appearanceKey = key
                if imageDependsOnAppearance {
                    updateImage = true
                }
            }
        }

        if updateImage && !dontUpdateImage {
            image = cachedOrNewImage() ?? image
        }
        
        return updateImage
    }

    /// Returns a new attachment with the same LaTeX, settings and image.
    ///
    /// Attachments are reference types and get rendered per view (font size, color, scale), so two views must never
    /// share one: updating it for one view would change the image shown in the other. `parseMath()` uses this to give
    /// each view its own copies of attachments that come in through an attributed string, e.g. `b.attributedText = a.attributedText`.
    /// The image is shared rather than re-rendered, which is safe because rendered images are never mutated, only replaced.
    /// If the receiving view uses the same settings, `update()` finds nothing changed and doesn't render again.
    @MainActor
    func copyForNewOwner() -> MathTextAttachment {
        let copy = MathTextAttachment()
        if #available(iOS 15.0, tvOS 15.0, macOS 12.0, *) {
            copy.allowsTextAttachmentView = allowsTextAttachmentView
        }
        // Sets LaTeX, tags and mode, and registers the same notification observers as the original
        _ = copy.update(latex: latex, substring: latexWithTags, mode: mode, updateImage: false)
        copy.font = font
        copy.fontSize = fontSize
        copy.scale = scale
        copy.color = color
        copy.appearance = appearance
        copy.appearanceKey = appearanceKey
        copy.image = image
        #if canImport(AppKit)
        copy.bounds = bounds // set alongside the image in createMathLabelImage()
        #endif
        return copy
    }

    #if canImport(AppKit)
    private var internalImage: MTImage?
    
    override var image: MTImage? {
        get {
            internalImage
        }
        set {
            if internalImage != newValue {
                internalImage = newValue
                // Set up the drawing mode right away rather than waiting for a bounds query: NSTextField (MathLabel) only
                // queries the bounds of equations that don't fit, so otherwise equations that do fit never get the pixel
                // perfect cell and look blurry. Too-wide equations still get scaled down via the cell's cellFrame().
                // When the cell is already in use it holds the image, so it needs the new one too.
                applyDrawingMode()
                if appliedImageIsScaledDown == nil {
                    super.image = newValue // drawing mode couldn't be set up (not on the main thread)
                }
            }
        }
    }

    /// On Mac, NSTextAtachment images may look blurry because they're not aligned to the pixel grid. This can be fixed by using a custom NSTextAttachmentCell.
    /// However when an equation image is too wide to fit it should be scaled down, and the custom cell prevents that.
    /// When the image is scaled down it's not pixel perfect anymore anyway so just don't use the custom cell then.
    ///
    /// Set from `adjustBounds()` on every bounds query, so the drawing mode is only changed when this value actually changes.
    var imageIsScaledDown: Bool = false
    {
        didSet {
            if appliedImageIsScaledDown != imageIsScaledDown {
                applyDrawingMode()
            }
        }
    }

    /// The `imageIsScaledDown` value the current drawing mode was set up for; nil until first set up.
    private var appliedImageIsScaledDown: Bool?

    /// Draws the image either through the pixel perfect cell or, when scaled down, as a plain attachment image.
    private func applyDrawingMode() {
        // NSCell must be created on the main thread. Text layout normally happens there; if this is ever called
        // from another thread (e.g. measuring text in the background), keep the current drawing mode instead of crashing.
        // It gets applied on the next bounds query on the main thread, as appliedImageIsScaledDown stays different.
        guard Thread.isMainThread else { return }
        appliedImageIsScaledDown = imageIsScaledDown
        if imageIsScaledDown {
            super.image = internalImage
            attachmentCell = nil
        } else {
            super.image = nil
            var cell: PixelPerfectAttachmentCell!
            MainActor.assumeIsolated { [internalImage] in
                cell = PixelPerfectAttachmentCell(imageCell: internalImage)
            }
            attachmentCell = cell
        }
    }
    #else
    var imageIsScaledDown: Bool = false // unused on iOS
    #endif
    
    // MARK: - Image cache

    /// A rendered image as stored in the cache.
    final class CachedImage {
        let image: MTImage
        /// On macOS the attachment's bounds (which carry the baseline offset) are set while rendering, so a cache hit restores them.
        let baselineOffset: CGFloat
        init(image: MTImage, baselineOffset: CGFloat) {
            self.image = image
            self.baselineOffset = baselineOffset
        }
    }

    /// Rendered images, shared by all attachments and views with the same LaTeX and render settings, so reused table cells,
    /// re-parsing (e.g. after editing or toggling ignore$) and repeated equations don't render again. Limited by bytes,
    /// and emptied automatically by the system under memory pressure. See `MathImageCache`.
    @MainActor static let imageCache: NSCache<NSString, CachedImage> = {
        let cache = NSCache<NSString, CachedImage>()
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()

    /// LaTeX that iosMath couldn't parse, so it isn't rendered (and logged) again every time the text is set.
    @MainActor static var failedLatex = Set<String>()

    @MainActor
    private func cachedOrNewImage() -> MTImage? {
        guard !Self.failedLatex.contains(latex) else { return nil }
        let key = cacheKey() as NSString
        if let cached = Self.imageCache.object(forKey: key) {
            #if canImport(AppKit)
            bounds = .init(x: 0, y: 0-cached.baselineOffset, width: cached.image.size.width, height: cached.image.size.height)
            #endif
            return cached.image
        }
        guard let image = createMathLabelImage() else { return nil }
        #if canImport(UIKit)
        let baselineOffset: CGFloat = 0 // stored in the UIImage itself
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        #elseif canImport(AppKit)
        let baselineOffset = 0-bounds.origin.y
        let cost = image.representations.reduce(0) { $0 + (($1 as? NSBitmapImageRep).map { $0.bytesPerRow * $0.pixelsHigh } ?? 0) }
        #endif
        Self.imageCache.setObject(CachedImage(image: image, baselineOffset: baselineOffset), forKey: key, cost: cost)
        return image
    }

    /// Everything that affects the rendered image. Template images (iOS equations without `\color`) are tinted when drawn,
    /// so their color and appearance don't matter; otherwise the color is resolved for the view's appearance.
    @MainActor
    private func cacheKey() -> String {
        var colorKey = "template"
        if imageDependsOnAppearance {
            colorKey = withAppearance { Self.componentsKey(of: resolvedColor) } + "|" + appearanceKey
        }
        return [latex, font, "\(fontSize)", "\(scale)", "\(mode.rawValue)", colorKey].joined(separator: "\u{1F}")
    }

    /// The text color as it will be drawn. Call within `withAppearance` on macOS, where colors resolve against the current appearance.
    private var resolvedColor: MTColor {
        #if canImport(UIKit)
        return appearance.map { color.resolvedColor(with: $0) } ?? color
        #elseif canImport(AppKit)
        return color.usingColorSpace(.sRGB) ?? color
        #endif
    }

    private static func componentsKey(of color: MTColor) -> String {
        #if canImport(UIKit)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return "\(color)" }
        #elseif canImport(AppKit)
        guard let rgb = color.usingColorSpace(.sRGB) else { return "\(color)" }
        let r = rgb.redComponent, g = rgb.greenComponent, b = rgb.blueComponent, a = rgb.alphaComponent
        #endif
        return "\(r),\(g),\(b),\(a)"
    }

    // MARK: - Rendering

    /// Runs `body` with dynamic colors (e.g. `.label`) resolving against the view's appearance rather than whatever
    /// appearance happens to be current, so it's correct for views/windows that override light/dark mode.
    @MainActor
    private func withAppearance<T>(_ body: () -> T) -> T {
        guard let appearance, imageDependsOnAppearance else {
            return body()
        }
        var result: T?
        #if canImport(UIKit)
        appearance.performAsCurrent {
            result = body()
        }
        #elseif canImport(AppKit)
        if #available(macOS 11.0, *) {
            appearance.performAsCurrentDrawingAppearance {
                result = body()
            }
        } else {
            let previous = NSAppearance.current
            NSAppearance.current = appearance
            result = body()
            NSAppearance.current = previous
        }
        #endif
        return result!
    }

    @MainActor
    private func createMathLabelImage() -> MTImage? {
        withAppearance { renderMathLabelImage() }
    }

    @MainActor
    private func renderMathLabelImage() -> MTImage? {

        let label = Self.mtMathUILabel
        #if canImport(UIKit)
        if renderingMode == .alwaysOriginal {
            // Resolve dynamic colors (e.g. .label) for the view's appearance up front. UIKit draws a view with its own
            // traits, and this label isn't in a window, so its traits don't reliably reflect the view's appearance
            // (it rendered dark-mode equations in light-mode colors when the window was dark from the start).
            label.textColor = appearance.map { color.resolvedColor(with: $0) } ?? color
        } else {
            label.textColor = .black // template images only use the alpha channel; the system tints them when drawing
        }
        label.contentScaleFactor = scale
        #elseif canImport(AppKit)
        label.textColor = color
        label.appearance = appearance // AppKit draws a view with its own effective appearance
        #endif
        
        label.mode = mode
        // Only the font is set: iosMath's fontSize setter would make another copy of the font at that size, and its
        // fontSize is otherwise only used by its own layoutSubviews positioning, which is done below instead.
        label.font = Self.mathFont(named: font, size: fontSize) ?? label.font
        // label.backgroundColor = .systemTeal.withAlphaComponent(0.75)
        label.latex = latex

        if label.error != nil {
            Self.failedLatex.insert(latex)
            print("iosMath error processing \"\(latex)\": \(label.error?.localizedDescription ?? "unknown")" )
            return nil
        }

        // Typeset once. iosMath builds the display list in layoutSubviews/layout. Previously intrinsicContentSize typeset the
        // equation once more just to get its size, which made up about a third of the render time.
        #if canImport(UIKit)
        label.setNeedsLayout()
        label.layoutIfNeeded()
        #elseif canImport(AppKit)
        label.needsLayout = true
        label.layoutSubtreeIfNeeded()
        #endif
        guard let displayList = label.displayList else { return nil }

        // Size and position the equation as iosMath's sizeThatFits() and layoutSubviews() would (left aligned), with the
        // size rounded up to whole pixels. You need at least a little bit of insets to prevent clipping.
        let inset = max(1/scale, round(fontSize * 0.025 * scale)/scale)
        let (top, left, bottom, right) = (inset, inset, inset*2, inset)
        let size = CGSize(
            width: ceil((displayList.width + left + right)*scale)/scale,
            height: ceil((displayList.ascent + displayList.descent + top + bottom)*scale)/scale
        )
        let contentHeight = max(displayList.ascent + displayList.descent, fontSize/2) // iosMath's minimum height
        let centeredBaseline = (size.height - bottom - top - contentHeight)/2 + displayList.descent + bottom
        #if canImport(UIKit)
        // Put the baseline on a whole pixel, so the declared baseline offset is exact. This keeps equations aligned with the
        // surrounding text as before, when layer.render(in:) drew the glyphs a pixel higher than iosMath positioned them.
        displayList.position = CGPoint(x: left, y: round(centeredBaseline*scale)/scale)
        #elseif canImport(AppKit)
        displayList.position = CGPoint(x: left, y: centeredBaseline) // as cacheDisplay(in:to:) drew it before, pixel for pixel
        #endif
        let baselineOffset = floor(displayList.position.y*scale)/scale

        // Draw the display list directly instead of the label (which would lay out, and so typeset, again)
        #if canImport(UIKit)

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        format.preferredRange = .standard // 8 bits per channel like the old image context; extended range would only add memory
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            displayList.draw(context.cgContext)
        }
        // Nudge fixes baseline sometimes being off a pixel.
        // Add some randomness for identification purposes when copying.
        let nudge = CGFloat.random(in: 0.445..<0.455)/scale
        guard let cgImage = image.cgImage else { return nil }
        return UIImage(
            cgImage: cgImage, // drawn in iosMath's (Core Text) coordinates, hence .downMirrored
            scale: scale,
            orientation: .downMirrored)
        .withBaselineOffset(fromBottom: baselineOffset + nudge)
        .withRenderingMode(renderingMode)

        #elseif canImport(AppKit)

        self.bounds = .init(x: 0, y: 0-baselineOffset, width: size.width, height: size.height)

        // A bitmap with the same pixel density cacheDisplay(in:to:) used before
        label.frame = CGRect(origin: .zero, size: size)
        guard let bitmapRep = label.bitmapImageRepForCachingDisplay(in: label.bounds),
              let context = NSGraphicsContext(bitmapImageRep: bitmapRep) else {
            return nil
        }
        bitmapRep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        // context.cgContext.setFillColor(NSColor.systemOrange.cgColor); context.cgContext.fill(CGRect(origin: .zero, size: size)) // background, useful for testing
        displayList.draw(context.cgContext) // MTMathUILabel isn't flipped, so neither is this
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(bitmapRep)
        return image

        #endif
    }

    /// Math fonts by name and size. iosMath's font manager creates a new copy of the font on every lookup.
    @MainActor static var mathFonts: [String: iosMath.MTFont] = [:]

    @MainActor
    private static func mathFont(named name: String, size: CGFloat) -> iosMath.MTFont? {
        let key = "\(name)|\(size)"
        if let cached = mathFonts[key] {
            return cached
        }
        let mtFont = MTFontManager.fontManager.font(withName: name, size: size)
        assert(mtFont != nil, "Invalid mathFont.name provided: \'\(name)\'. Import 'iosMath' to access consts that start with \'MTFontName\'.")
        mathFonts[key] = mtFont
        return mtFont
    }

    @available(iOS 15.0, tvOS 15.0, macOS 12.0, *) // fallback for older iOS below
    override func attachmentBounds(for attributes: [NSAttributedString.Key : Any], location: any NSTextLocation, textContainer: NSTextContainer?, proposedLineFragment: CGRect, position: CGPoint) -> CGRect {
        return image == nil ? .zero : adjustBounds(
            super.attachmentBounds(
                for: attributes,
                location: location,
                textContainer: textContainer,
                proposedLineFragment: proposedLineFragment,
                position: position),
            lineFragment: proposedLineFragment)
    }
    
    //This override will only get called in case TextView uses TextKit 1,
    //i.e. iOS 14 or lower or forcing to use TextKit 1 text layout in constructor or storyboard.
    override func attachmentBounds(for textContainer: NSTextContainer?, proposedLineFragment lineFrag: CGRect, glyphPosition position: CGPoint, characterIndex charIndex: Int) -> CGRect {
        return image == nil ? .zero : adjustBounds(
            super.attachmentBounds(
                for: textContainer,
                proposedLineFragment: lineFrag,
                glyphPosition: position,
                characterIndex: charIndex),
            lineFragment: lineFrag)
    }
    
    /// Scales down bounds when too wide.
    func adjustBounds(_ initialBounds: CGRect, lineFragment: CGRect) -> CGRect {

        guard let image = self.image, lineFragment.size.width <= image.size.width else {
            imageIsScaledDown = false
            return initialBounds
        }

        imageIsScaledDown = true
        let scalingFactor = lineFragment.size.width / image.size.width
        return CGRect(
            x: initialBounds.origin.x,
            y: initialBounds.origin.y,
            width: (image.size.width * scalingFactor) - 1, // leave a little more room for a zero width space to fit behind instead of under
            height: image.size.height * scalingFactor
        )
    }

}

/// The cache of rendered equation images, shared by all `MathLabel` and `MathTextView` instances.
///
/// Equations with the same LaTeX, math font, size and color are only rendered once. The cache is limited by memory and is
/// also emptied automatically by the system under memory pressure.
@MainActor
public enum MathImageCache {

    /// The maximum memory used by cached images, in bytes. Defaults to 32 MB. Set to 0 for no limit (other than memory pressure).
    public static var costLimit: Int {
        get { MathTextAttachment.imageCache.totalCostLimit }
        set { MathTextAttachment.imageCache.totalCostLimit = newValue }
    }

    /// Removes all cached images, fonts and remembered parse failures, e.g. after registering a custom math font under an existing name.
    public static func removeAll() {
        MathTextAttachment.imageCache.removeAllObjects()
        MathTextAttachment.failedLatex.removeAll()
        MathTextAttachment.mathFonts.removeAll()
    }
}

#if os(iOS)
/// When copying an equation image by long pressing it, adds the equation's LaTeX string to the pasteboard as well.
///
/// One observer for all equations: previously every attachment observed the pasteboard itself, so each copy made
/// every equation alive in the app read the pasteboard (and decode its image), e.g. ~0.9 s with 200 equations.
/// Now the pasteboard is read at most once per change, and only while equations exist.
@MainActor
final class MathPasteboardObserver {

    static let shared = MathPasteboardObserver()

    /// The pasteboard to watch. Replaceable for testing.
    var pasteboard: UIPasteboard = .general

    /// Equations that may have been copied. Weak, so attachments are removed automatically when they're freed.
    private let attachments = NSHashTable<MathTextAttachment>.weakObjects()

    private init() {
        NotificationCenter.default.addObserver(forName: UIPasteboard.changedNotification, object: nil, queue: .main) { notification in
            let changedPasteboardName = (notification.object as? UIPasteboard)?.name
            MainActor.assumeIsolated {
                MathPasteboardObserver.shared.pasteboardChanged(changedPasteboardName)
            }
        }
    }

    func register(_ attachment: MathTextAttachment) {
        attachments.add(attachment)
    }

    private func pasteboardChanged(_ changedPasteboardName: UIPasteboard.Name?) {
        if let changedPasteboardName, changedPasteboardName != pasteboard.name {
            return // another pasteboard changed, e.g. a named one the app uses
        }
        let candidates = attachments.allObjects.filter { $0.image?.baselineOffsetFromBottom != nil }
        guard !candidates.isEmpty,
              pasteboard.string == nil, // prevents infinite looping, as the items written below include a string
              let pbImage = pasteboard.image,
              let pbOffset = pbImage.baselineOffsetFromBottom else { return }

        // The baseline offset includes a small random nudge, which is abused to identify the equation the image came from
        guard let match = candidates.first(where: {
            $0.image!.size == pbImage.size && Float($0.image!.baselineOffsetFromBottom!) == Float(pbOffset)
        }) else { return }

        var items: [String: Any] = [:]
        items["public.utf8-plain-text"] = match.latexWithTags
        items[pbImage.cgImage?.utType as? String ?? "public.png"] = pbImage
        pasteboard.items = [items]
    }
}
#endif


#if canImport(AppKit)

/// When using no or regular NSTextAttachmentCell NSTextAttachments images can look a bit blurry.
/// This happens because they're not snapped to the pixel grid. To fix this you can use this custom class.
/// It overrides the draw() method, which lets you control the frame so you can round it to pixels.
///
/// To keep the baseline offset correction working, cellBaselineOffset() needed to be overridden too.
/// This works a bit funny though, because it's not always called. When it does not get called the regular bounds work fine.
/// However when it does get called you'll need to read these bounds and return it. But, the problem is whatever you
/// return in cellBaselineOffset() gets effectively rounded down, so on retina this may cause the offset being off a pixel.
///
/// Also, if the height is not a rounded number this will also cause the offset being off. So there are two corrections to consider.
///
/// Important to know is that (unlike cellBaselineOffset()) the draw() method does not affect the spacing of the text lines.
/// This means you want to keep the (baseline) corrections there as small as possible. So, if the correction is 1 let the
/// cellBaselineOffset() take care of it, if it's 0.5 let the draw() method take care of it.
///
/// TODO if 3x scaling ever becomes a thing this will need to be tested
///
public class PixelPerfectAttachmentCell: NSTextAttachmentCell {
    
    // No fancy corrections needed as long as cellBaselineOffset() is not called.
    var drawBaselineOffsetCorrection: CGFloat = 0

    // With a custom cell, TextKit 1 asks the cell for its frame instead of calling the attachment's attachmentBounds(),
    // so the scale-down check has to happen here as well. Otherwise, once an equation fits and gets this cell, it never
    // scales down again when the view becomes narrower. (NSTextView switches to TextKit 1 e.g. when its layoutManager is accessed.)
    // When the equation no longer fits, adjustBounds() replaces this cell with the plain, scalable attachment image.
    public override func cellFrame(for textContainer: NSTextContainer, proposedLineFragment lineFrag: NSRect, glyphPosition position: NSPoint, characterIndex charIndex: Int) -> NSRect {
        let frame = super.cellFrame(for: textContainer, proposedLineFragment: lineFrag, glyphPosition: position, characterIndex: charIndex)
        guard let mathAttachment = attachment as? MathTextAttachment else { return frame }
        return mathAttachment.adjustBounds(frame, lineFragment: lineFrag)
    }
    
    // - Used for vertical adjustment.
    // - Rounds down the returned values, so no pixel precision on retina
    // - Does adjust text spacing properly, so apply baseline correction as much as possible here
    public override func cellBaselineOffset() -> NSPoint {

        let baselineOffset = attachment?.bounds.origin.y ?? 0
       
        // If baseline offset and/or attachment height is not a rounded number, a correction is needed. Both are combined here.
        let correction = abs(baselineOffset.remainder(dividingBy: 1)) + abs(attachment?.bounds.size.height.remainder(dividingBy: 1) ?? 0)

        // Drawing only happens on the main thread, so the correction is only needed there. Skip it (rather than crash)
        // if this is ever called from another thread, e.g. when measuring text in the background.
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                // The two corrections combined may be 1, in that case the correction may be handled by this method instead of the draw() method.
                drawBaselineOffsetCorrection = correction.remainder(dividingBy: 1)
            }
        }
        return .init(x: 0, y: floor(baselineOffset) + floor(correction)) // Added manual floors so if the internal flooring behaviour changes in the future it won't break.
    }
    
    // - Used for vertical and horizontal adjustment
    // - Does not round down anything, so pixel precision available here
    // - Does not adjust text spacing, so only apply as little correction as possible (a pixel at most)
    public override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {

        let alignedFrame: NSRect
        if let context = NSGraphicsContext.current?.cgContext {
            // Snap to physical pixels using the transform that's actually used for drawing. The frame isn't always in
            // the controlView's coordinates: NSTextField (MathLabel) draws its text already translated to the line's
            // origin, which can be a fraction of a pixel, so converting via the controlView would miss that offset.
            var deviceFrame = context.convertToDeviceSpace(cellFrame)
            deviceFrame.origin.x = deviceFrame.origin.x.rounded()
            deviceFrame.origin.y = deviceFrame.origin.y.rounded()
            alignedFrame = context.convertToUserSpace(deviceFrame)
        } else if let controlView {
            // 1. Convert to physical pixels
            var backingFrame = controlView.convertToBacking(cellFrame)

            // 2. Snap to physical pixels
            backingFrame.origin.x = backingFrame.origin.x.rounded()
            backingFrame.origin.y = backingFrame.origin.y.rounded()

            // 3. Convert back to points
            alignedFrame = controlView.convertFromBacking(backingFrame)
        } else {
            super.draw(withFrame: cellFrame, in: nil)
            return
        }

        super.draw(withFrame: alignedFrame.offsetBy(dx: 0, dy: 0-drawBaselineOffsetCorrection), in: controlView)
    }
}

#endif
