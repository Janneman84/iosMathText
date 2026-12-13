# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

iosMathText is a Swift Package (library plus tests, no app target) that renders LaTeX math inline in text views. It wraps [iosMath](https://github.com/kostub/iosMath) (`MTMathUILabel`) and exposes `MathLabel` and `MathTextView` for UIKit (iOS/tvOS) and AppKit (macOS). Supported platforms: iOS 13, tvOS 13, macOS 10.15 — keep APIs compatible with these minimums (use `#available` guards for newer APIs).

## Build

CI ([.github/workflows/ci.yml](.github/workflows/ci.yml)) builds the package and the SwiftUI example and runs the tests on all three platforms. Building uses generic simulator destinations, so no specific simulator needs to be installed:

```sh
xcodebuild build-for-testing -scheme iosMathText -destination 'generic/platform=iOS Simulator'
xcodebuild build-for-testing -scheme iosMathText -destination 'generic/platform=tvOS Simulator'
xcodebuild build-for-testing -scheme iosMathText -destination 'platform=macOS'
```

Run the tests ([Tests/iosMathTextTests](Tests/iosMathTextTests)) with a concrete simulator; list them with `xcrun simctl list devices available` (CI picks one automatically, as names differ between machines):

```sh
xcodebuild test -scheme iosMathText -destination 'platform=iOS Simulator,name=iPhone 17'
xcodebuild test -scheme iosMathText -destination 'platform=tvOS Simulator,name=Apple TV 4K (4th generation)'
xcodebuild test -scheme iosMathText -destination 'platform=macOS'
```

`swift-tools-version` is 6.0 (Xcode 16), the minimum iosMath itself requires; avoid newer Swift syntax such as trailing commas in argument lists (Swift 6.1). Swift 6 language mode, so strict concurrency checking is on.

`swift build` only builds for macOS, so it will not catch UIKit/tvOS errors. Changes touching shared code should be checked against all three destinations — tvOS in particular lacks selection/editing/context-menu APIs (code is gated with `#if os(iOS)`).

## Architecture

**Per-platform files, same public class names.** `MathLabel.swift` / `MathTextView.swift` are wrapped in `#if canImport(UIKit)`; `MathLabelMac.swift` / `MathTextViewMac.swift` in `#if canImport(AppKit)`. Each defines a class with the same name (`MathLabel`, `MathTextView`) subclassing `UILabel`/`UITextView` or `NSTextField`/`NSTextView`. Behavioral changes usually need to be mirrored in both the UIKit and AppKit file. `MTColor`/`MTFont`/`MTImage` typealiases in [MathTextAttachment.swift](Sources/iosMathText/MathTextAttachment.swift) abstract the platform types. `iosMathLabel`/`iosMathTextView` are deprecated aliases.

**Rendering pipeline** (two phases):
1. **Parse** — overriding the `attributedText`/`text` setter calls `unparseMath()` then `parseMath(ignore$:)` ([NSAttributedString+Math.swift](Sources/iosMathText/NSAttributedString+Math.swift)). A regex finds `$$…$$`, `$…$`, `\[…\]`, `\(…\)` (only the latter two when `ignore$` is true) and replaces each with a `MathTextAttachment` that stores the LaTeX but no image yet. `\[` / `$$` become `.display` mode with centered paragraph style; others are `.text` mode.
2. **Update** — `scheduleUpdateMath()` sets a flag and calls `setNeedsLayout()`; `layoutSubviews()`/`layoutIfNeeded()` then call `updateMath()`. `renderMathAttachments()` renders each attachment's image at the surrounding text's font size × scale and its foreground color, updating the attachments in place. `MathLabel` (no text storage) then reassigns its text via `NSAttributedString.updateMath()`; `MathTextView` uses `NSTextStorage.updateMathInPlace()`, which only marks the changed equation ranges as edited, so the selection and scroll position are kept (reassigning the text used to move the selection to the end). On macOS, editing the text storage triggers parsing (`textStorageWillProcessMathEditing`), so updates set `ignoreAttributedStringSet`. Triggers include font, text color, math font, content size category, appearance (light/dark, contrast) and screen scale changes. If iosMath fails to parse LaTeX (`image == nil`), the attachment is replaced back with its raw LaTeX text.

**Rendering an attachment** ([MathTextAttachment.swift](Sources/iosMathText/MathTextAttachment.swift)): `update()` → `cachedOrNewImage()` → `createMathLabelImage()` → `renderMathLabelImage()`.
- **Image cache:** `MathTextAttachment.imageCache` (`NSCache`, public knobs in `MathImageCache`). The key is LaTeX + math font + size + scale + mode, plus the resolved color and appearance for images with baked-in colors. LaTeX that fails to parse is remembered in `failedLatex`. Math fonts are cached per name and size in `mathFonts`. `MathImageCache.removeAll()` clears all three.
- **One shared `MTMathUILabel`, used only to typeset.** iosMath's typesetter (`MTTypesetter`) is internal, so the label's layout pass builds the display list (typesetting once); the size and position are computed from the display list's metrics (replicating iosMath's `sizeThatFits`/`layoutSubviews`, left aligned) and `displayList.draw(_:)` draws straight into the bitmap. iosMath only builds the display list in `layoutSubviews`/`layout`, so every property must be set on each render and the label laid out explicitly, otherwise it draws the previous equation. Only `font` is set (not `fontSize`, whose setter copies the font).
- **Baseline:** on iOS/tvOS the baseline is snapped to a whole pixel, which matches how the old `layer.render(in:)` path aligned equations with the text; macOS output is unsnapped (pixel-identical to the old `cacheDisplay` path). The image's baseline offset carries a small random nudge that the pasteboard observer uses to recognise copied equation images.
- **Colors and appearance:** iOS/tvOS equations without `\color` are template images (tinted by the system, shared between light and dark); with `\color` (`latex.contains("color")`, deliberately crude) they're `.alwaysOriginal` and their colors are resolved against the view's appearance before rendering (a detached view's traits don't reflect overrides). On macOS all images have baked-in colors. The views pass their `traitCollection`/`effectiveAppearance`, and observe changes with `registerForTraitChanges` (iOS 17+) / `traitCollectionDidChange`, and `viewDidChangeEffectiveAppearance`/`viewDidChangeBackingProperties` on macOS.
- **Prewarming:** `MathImageCache.prewarm(_:like:)` ([MathImageCache+Prewarm.swift](Sources/iosMathText/MathImageCache+Prewarm.swift)) parses the text and renders it with a reference view's settings, which fills the cache. The views' `updateMath()` and `prewarm` both take the scale and appearance from `mathPixelDensity`/`mathAppearance`, so their cache keys match; keep it that way when changing how views render.
- **Attachments are never shared between views:** `parseMath()` replaces incoming attachments with `copyForNewOwner()` copies (which share the image), because rendering mutates the attachment.

**macOS specifics** (`MathTextAttachment.swift`, `MathTextViewMac.swift`):
- `PixelPerfectAttachmentCell` snaps equation images to device pixels using the drawing context's transform (NSTextField passes a frame relative to the text line). The cell is installed when the image is set; `adjustBounds()` swaps it for the plain, scalable image when an equation doesn't fit. TextKit 1 asks the cell (`cellFrame`) instead of the attachment (`attachmentBounds`) for the size, so both run the scale-down check.
- Accessing an `NSTextView`'s `layoutManager` permanently switches it from TextKit 2 to TextKit 1: only touch it when `textLayoutManager == nil`. Selection colors are handled in the plural `setSelectedRanges(_:affinity:stillSelecting:)`, because TextKit 2 never calls the singular one.

- The context menu's "Look Up"/"Translate" are private Reveal items (identifier `_rvMenuItemAction`) built from the raw selection, so equations showed as gaps. `menu(for:)` reuses Apple's Look Up item with a LaTeX title and a `showDefinition(for:at:)` action and removes Translate, when the selection contains math and the internal `adjustsLookUpForMath` is on (default; not public API, but reachable from tests).

- `copy(_:)` and `writeSelection(to:types:)` (used for dragging and Services, only when the selection contains math) share `writeSelectionWithLatex(to:asSingleItem:)`: plain text with the equations' LaTeX, plus the image when a single equation is selected. Dragging must write exactly one pasteboard item (AppKit throws "There must be 1 draggingItem per pasteboardItem"), so text and image are two representations of one item there; copy writes them as separate items. AppKit's own version writes an attachment character per equation, which plain text editors show as nothing.

**iOS Look Up / Translate:** UIKit's edit menu actions get the selected text via `text(in:)`. `MathTextView.text(in:)` returns it with the equations' LaTeX when the range is exactly the selection and contains math (always; there's no switch on iOS). Equations are only attachments while not editing, so this never reaches the keyboard, autocorrect or dictation. Don't try to replace the edit menu items instead: iOS builds a replaced "Look Up" `UICommand`/`UIAction` into the menu but never shows it (it doesn't consult `canPerformAction` for that group).

**iOS dragging:** UIKit's text drag only has plain text with an attachment character per equation. `MathTextView` sets an internal `MathTextDragDelegate` as `textDragDelegate` (only if the app hasn't set one; an app's own delegate replaces it), which returns one item with the LaTeX text (plus the image for a single equation) when the dragged range contains math, and UIKit's suggested items otherwise. Tests ask the drag interaction's delegate for items with a fake `UIDragSession`; use a fresh text view per drag, as the drag assistant ignores later drags.

**iOS pasteboard:** one `MathPasteboardObserver` (weak list of attachments) adds the LaTeX when an equation image is copied ("Copy image"), and `MathTextView.copy(_:)` writes the plain text as a `String`. Both use `MathPasteboardObserver.shared.pasteboard` (the general pasteboard, replaceable for testing).

**Narrow no-break spaces:** `parseMath()` inserts a U+202F after an equation followed by a newline and tags it with the `.mathSpacer` attribute; converting back to LaTeX removes only tagged spaces (`mathSpacerRanges()`), never U+202F that belongs to the text.

**Font scale semantics:** `inlineScale`/`displayScale` ≤ 5 are multipliers of the text's point size; > 5 are absolute point sizes.

**Round-tripping LaTeX.** Attachments keep the original LaTeX including tags (`latexWithTags`). The `text` getter, copy/paste, `ignore$` toggling and entering edit mode in `MathTextView` all use `replaceAttachmentsWithLatex()` to turn images back into LaTeX source; editing ends by re-parsing.

**Typographic characters:** iosMath rejects any non-ASCII character in math mode. `parseMath()` stores each equation's LaTeX (and `latexWithTags`) through `normalizedForMath()` ([String+Math.swift](Sources/iosMathText/String+Math.swift)), which maps smart quotes/dashes, Unicode minus and no-break spaces to ASCII, except inside iosMath's raw text commands (`\text`, `\textrm`, `\textbf`, `\textit`, `\textsf`, `\texttt`). So rendering, the cache key, the `text` getter, copy/drag and edit mode all see the ASCII LaTeX; editing ends with a re-parse, so typed LaTeX is normalized too.

**Inline `$…$` rules** follow pandoc (opening `$` followed by non-space, closing `$` preceded by non-space and not followed by a digit, no unescaped `$` or blank line inside), so prices aren't mistaken for math. See `inlineDollarPattern` in [String+Math.swift](Sources/iosMathText/String+Math.swift).

**Preparse encoding** ([String+Math.swift](Sources/iosMathText/String+Math.swift)): `preparseMath()` replaces each LaTeX block with `✽<base64>❄︎` so external parsers (Markdown/HTML) don't mangle it; the views always call `unparseMath()` before parsing, so preparsed input is decoded automatically. The regexes live as statics on `NSMutableAttributedString` and are shared by both preparse and parse — keep them in sync.

**Alignment quirk:** views track `desiredTextAlignment` because display-math centering otherwise leaks into the view's `textAlignment`; `centerDisplayMath()` reapplies centering after alignment changes.

Most rendering code is `@MainActor` because a single shared `MTMathUILabel` (a view) is reused to typeset attachment images.

## SwiftUI example

[SwiftUIExample/](SwiftUIExample/) is a multiplatform (iOS/tvOS/macOS) demo app that references the package locally (`..`). Its [MathTextEditor.swift](SwiftUIExample/SwiftUIExample/MathTextEditor.swift) is the `UIViewRepresentable`/`NSViewRepresentable` bridge; the header comment lists the MathTextView behaviours a bridge must respect. Build with e.g.:

```sh
xcodebuild build -project SwiftUIExample/SwiftUIExample.xcodeproj -scheme SwiftUIExample -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
```

(or `generic/platform=iOS Simulator` / `generic/platform=tvOS Simulator`, as CI does).

Don't open the example project and `Package.swift` in Xcode at the same time (Xcode refuses to open the same package twice).

## Tests

XCTest, `@MainActor`, run serially (the image cache and the shared iosMath label are global, so tests call `MathImageCache.removeAll()` in `setUp`). [Helpers.swift](Tests/iosMathTextTests/Helpers.swift) creates windows and views the same way on all platforms. Tests check behavior (cache hits by image identity, luminance for light/dark, layout widths, selection), not pixel hashes, which differ between OS versions. Add a regression test with every fix, and check it fails without the fix.

Pitfalls:
- Writes to `UIPasteboard.general` don't land in a test process without a host app. Swap `MathPasteboardObserver.shared.pasteboard` for a named pasteboard instead.
- macOS pixel-sharpness checks need a 2× screen, and the blur only shows with text before the equation (fractional x). `NSTextField` draws its text twice during `cacheDisplay`, so compare against the image composited twice. Use the image's own bitmap rep, not `cgImage(forProposedRect:)`, which may resample.
- Use `-configuration Release ENABLE_TESTABILITY=YES` for timings. Simulator timings vary a lot between runs: compare before/after alternately.

## Notes

- `commit_id.txt` and the `update-commit-id.yml` workflow (currently disabled with `if: false`) are unrelated to the build.
- SwiftUI is not supported directly (no `NSTextAttachment` support); consumers wrap the views in `UIViewRepresentable`/`NSViewRepresentable`, as the example app does.
- VoiceOver support for equations (LaTeX → speech) is a known gap, deliberately deferred as a separate project.
