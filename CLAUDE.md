# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

iosMathText is a Swift Package (library only, no app target, no tests) that renders LaTeX math inline in text views. It wraps [iosMath](https://github.com/kostub/iosMath) (`MTMathUILabel`) and exposes `MathLabel` and `MathTextView` for UIKit (iOS/tvOS) and AppKit (macOS). Supported platforms: iOS 13, tvOS 13, macOS 10.15 — keep APIs compatible with these minimums (use `#available` guards for newer APIs).

## Build

There is no test target. CI ([.github/workflows/ci.yml](.github/workflows/ci.yml)) only verifies that the package and the SwiftUI example build on all three platforms. Generic simulator destinations are used so no specific simulator needs to be installed:

```sh
xcodebuild build-for-testing -scheme iosMathText -destination 'generic/platform=iOS Simulator'
xcodebuild build-for-testing -scheme iosMathText -destination 'generic/platform=tvOS Simulator'
xcodebuild build-for-testing -scheme iosMathText -destination 'platform=macOS'
```

`swift build` only builds for macOS, so it will not catch UIKit/tvOS errors. Changes touching shared code should be checked against all three destinations — tvOS in particular lacks selection/editing/context-menu APIs (code is gated with `#if os(iOS)`).

## Architecture

**Per-platform files, same public class names.** `MathLabel.swift` / `MathTextView.swift` are wrapped in `#if canImport(UIKit)`; `MathLabelMac.swift` / `MathTextViewMac.swift` in `#if canImport(AppKit)`. Each defines a class with the same name (`MathLabel`, `MathTextView`) subclassing `UILabel`/`UITextView` or `NSTextField`/`NSTextView`. Behavioral changes usually need to be mirrored in both the UIKit and AppKit file. `MTColor`/`MTFont`/`MTImage` typealiases in [MathTextAttachment.swift](Sources/iosMathText/MathTextAttachment.swift) abstract the platform types. `iosMathLabel`/`iosMathTextView` are deprecated aliases.

**Rendering pipeline** (two phases):
1. **Parse** — overriding the `attributedText`/`text` setter calls `unparseMath()` then `parseMath(ignore$:)` ([NSAttributedString+Math.swift](Sources/iosMathText/NSAttributedString+Math.swift)). A regex finds `$$…$$`, `$…$`, `\[…\]`, `\(…\)` (only the latter two when `ignore$` is true) and replaces each with a `MathTextAttachment` that stores the LaTeX but no image yet. `\[` / `$$` become `.display` mode with centered paragraph style; others are `.text` mode.
2. **Update** — `scheduleUpdateMath()` sets a flag and calls `setNeedsLayout()`; `layoutSubviews()`/`layoutIfNeeded()` then call `updateMath()`, which runs `NSAttributedString.updateMath(pixelDensity:…)` to render each attachment's image at the surrounding text's font size × scale and its foreground color. Triggers include font, text color, math font, content size category, and appearance (dark mode) changes. If iosMath fails to parse LaTeX (`image == nil`), the attachment is replaced back with its raw LaTeX text.

**Font scale semantics:** `inlineScale`/`displayScale` ≤ 5 are multipliers of the text's point size; > 5 are absolute point sizes.

**Round-tripping LaTeX.** Attachments keep the original LaTeX including tags (`latexWithTags`). The `text` getter, copy/paste, `ignore$` toggling and entering edit mode in `MathTextView` all use `replaceAttachmentsWithLatex()` to turn images back into LaTeX source; editing ends by re-parsing.

**Preparse encoding** ([String+Math.swift](Sources/iosMathText/String+Math.swift)): `preparseMath()` replaces each LaTeX block with `✽<base64>❄︎` so external parsers (Markdown/HTML) don't mangle it; the views always call `unparseMath()` before parsing, so preparsed input is decoded automatically. The regexes live as statics on `NSMutableAttributedString` and are shared by both preparse and parse — keep them in sync.

**Alignment quirk:** views track `desiredTextAlignment` because display-math centering otherwise leaks into the view's `textAlignment`; `centerDisplayMath()` reapplies centering after alignment changes.

Most rendering code is `@MainActor` because a single shared `MTMathUILabel` is reused to draw attachment images.

## SwiftUI example

[SwiftUIExample/](SwiftUIExample/) is a multiplatform (iOS/tvOS/macOS) demo app that references the package locally (`..`). Its [MathTextEditor.swift](SwiftUIExample/SwiftUIExample/MathTextEditor.swift) is the `UIViewRepresentable`/`NSViewRepresentable` bridge; the header comment lists the MathTextView behaviours a bridge must respect. Build with e.g.:

```sh
xcodebuild build -project SwiftUIExample/SwiftUIExample.xcodeproj -scheme SwiftUIExample -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO
```

(or `generic/platform=iOS Simulator` / `generic/platform=tvOS Simulator`, as CI does).

Don't open the example project and `Package.swift` in Xcode at the same time (Xcode refuses to open the same package twice).

## Notes

- `commit_id.txt` and the `update-commit-id.yml` workflow (currently disabled with `if: false`) are unrelated to the build.
- SwiftUI is not supported directly (no `NSTextAttachment` support); consumers wrap the views in `UIViewRepresentable`.
