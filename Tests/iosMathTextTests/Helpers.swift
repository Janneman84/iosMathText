//
//  Helpers.swift
//  iosMathTextTests
//
//  Shared helpers so the tests read the same on iOS, tvOS and macOS.
//

import XCTest
@testable import iosMathText
#if canImport(UIKit)
import UIKit
typealias TestWindow = UIWindow
typealias TestColor = UIColor
typealias TestFont = UIFont
#else
import AppKit
typealias TestWindow = NSWindow
typealias TestColor = NSColor
typealias TestFont = NSFont
#endif

/// The text color the views use by default in these tests (dynamic, so it differs between light and dark).
let dynamicTextColor: TestColor = {
    #if canImport(UIKit)
    return .label
    #else
    return .labelColor
    #endif
}()

/// The math attachments in a string, in text order.
func mathAttachments(_ string: NSAttributedString) -> [MathTextAttachment] {
    var result = [MathTextAttachment]()
    string.enumerateAttribute(.attachment, in: NSRange(location: 0, length: string.length)) { value, _, _ in
        if let attachment = value as? MathTextAttachment { result.append(attachment) }
    }
    return result
}

/// Average luminance (0...1) of the opaque, non-red pixels of an image, i.e. the parts drawn in the text color.
/// Red is skipped so `\color{#FF0000}{...}` parts of an equation don't count.
func textLuminance(_ image: CGImage) -> Double {
    let width = image.width, height = image.height
    var buffer = [UInt8](repeating: 0, count: width * height * 4)
    let context = CGContext(data: &buffer, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    var sum = 0.0, count = 0.0
    for i in stride(from: 0, to: buffer.count, by: 4) {
        let alpha = Double(buffer[i+3]); guard alpha > 200 else { continue }
        let r = Double(buffer[i]) / alpha, g = Double(buffer[i+1]) / alpha, b = Double(buffer[i+2]) / alpha
        if r > 0.6 && g < 0.4 && b < 0.4 { continue }
        sum += 0.299*r + 0.587*g + 0.114*b; count += 1
    }
    return count > 0 ? sum / count : -1
}

/// The bitmap of an equation image as rendered (not resampled).
func cgImage(_ image: MTImage) -> CGImage {
    #if canImport(UIKit)
    return image.cgImage!
    #else
    return (image.representations.first as! NSBitmapImageRep).cgImage!
    #endif
}

// MARK: - Windows and views

@MainActor
func makeWindow(dark: Bool = false, width: CGFloat = 600, height: CGFloat = 400) -> TestWindow {
    #if canImport(UIKit)
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: height))
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.isHidden = false
    return window
    #else
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.titled], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    return window
    #endif
}

/// Switches the window's appearance and lets the views pick it up.
@MainActor
func setDark(_ window: TestWindow, _ dark: Bool) {
    #if canImport(UIKit)
    window.overrideUserInterfaceStyle = dark ? .dark : .light
    window.layoutIfNeeded()
    #else
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    #endif
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
}

@MainActor
func makeLabel(in window: TestWindow, fontSize: CGFloat = 17, width: CGFloat = 600, height: CGFloat = 200) -> MathLabel {
    let label = MathLabel(frame: CGRect(x: 0, y: 0, width: width, height: height))
    label.font = .systemFont(ofSize: fontSize)
    label.textColor = dynamicTextColor
    #if canImport(UIKit)
    label.numberOfLines = 0
    window.addSubview(label)
    #else
    label.maximumNumberOfLines = 0
    window.contentView!.addSubview(label)
    #endif
    return label
}

@MainActor
func makeTextView(in window: TestWindow, fontSize: CGFloat = 17, width: CGFloat = 600, height: CGFloat = 300) -> MathTextView {
    let textView = MathTextView(frame: CGRect(x: 0, y: 0, width: width, height: height))
    textView.font = .systemFont(ofSize: fontSize)
    textView.textColor = dynamicTextColor
    #if os(iOS)
    textView.isEditable = false
    #elseif canImport(AppKit)
    textView.isEditable = false
    #endif
    #if canImport(UIKit)
    window.addSubview(textView)
    #else
    window.contentView!.addSubview(textView)
    #endif
    return textView
}

/// Sets plain text (with the view's font and color) and lays out, which renders the equations.
@MainActor
func show(_ text: String, in label: MathLabel) {
    #if canImport(UIKit)
    label.text = text
    label.layoutIfNeeded()
    #else
    label.stringValue = text
    label.layoutSubtreeIfNeeded()
    #endif
}

@MainActor
func show(_ text: String, in textView: MathTextView) {
    let attributes: [NSAttributedString.Key: Any] = [.font: textView.font ?? TestFont.systemFont(ofSize: 17), .foregroundColor: dynamicTextColor]
    #if canImport(UIKit)
    textView.attributedText = NSAttributedString(string: text, attributes: attributes)
    textView.layoutIfNeeded()
    #else
    textView.textStorage!.setAttributedString(NSAttributedString(string: text, attributes: attributes))
    textView.layoutSubtreeIfNeeded()
    #endif
}

@MainActor
func relayout(_ label: MathLabel) {
    #if canImport(UIKit)
    label.layoutIfNeeded()
    #else
    label.layoutSubtreeIfNeeded()
    #endif
}

@MainActor
func relayout(_ textView: MathTextView) {
    #if canImport(UIKit)
    textView.layoutIfNeeded()
    #else
    textView.layoutSubtreeIfNeeded()
    #endif
}

/// What the view currently holds (equations as attachments).
@MainActor
func content(_ label: MathLabel) -> NSAttributedString {
    #if canImport(UIKit)
    return label.attributedText
    #else
    return label.attributedStringValue
    #endif
}

@MainActor
func content(_ textView: MathTextView) -> NSAttributedString {
    #if canImport(UIKit)
    return textView.attributedText
    #else
    return textView.attributedString()
    #endif
}

/// The text with equations turned back into LaTeX, via the views' public getters.
@MainActor
func latexText(_ label: MathLabel) -> String {
    #if canImport(UIKit)
    return label.text
    #else
    return label.stringValue
    #endif
}

@MainActor
func latexText(_ textView: MathTextView) -> String {
    #if canImport(UIKit)
    return textView.text
    #else
    return textView.string
    #endif
}
