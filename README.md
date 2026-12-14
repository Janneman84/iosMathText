# iosMathText

[![Platforms](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FJanneman84%2FiosMathText%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/Janneman84/iosMathText) [![Swift versions](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FJanneman84%2FiosMathText%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/Janneman84/iosMathText) [![Latest version](https://img.shields.io/github/v/tag/Janneman84/iosMathText?label=version)](https://github.com/Janneman84/iosMathText/tags) [![CI](https://github.com/Janneman84/iosMathText/actions/workflows/ci.yml/badge.svg)](https://github.com/Janneman84/iosMathText/actions/workflows/ci.yml) [![License](https://img.shields.io/github/license/Janneman84/iosMathText)](LICENSE)

Show text with beautifully rendered math/equations in your iOS ánd macOS app!

This package leverages the power of <a href="https://github.com/kostub/iosMath">iosMath</a> to create `MathTextView` and `MathLabel`. These views process text with LaTeX math code and turns it into something like this: 

<img width="264" height="585" alt="equationsolve" src="https://github.com/user-attachments/assets/774a8ed5-b717-47db-8d20-4f065394b773" />

### Compatible with Markdown parsers

This package is designed and tested to work together with other text parsers, like HTML or Markdown parsers, to create rich text. Below is an example of Markdown code parsed with <a href="https://github.com/chrisdhaan/CDMarkdownKit">CMarkdownKit</a>. As you can see it is also dark mode compatible:

<img width="403" height="874" alt="Simulator Screenshot - iPhone 17 - 2026-06-13 at 20 45 56" src="https://github.com/user-attachments/assets/0b2a7a11-bdc8-4607-9324-331420a97f23" />
<img width="403" height="874" alt="Simulator Screenshot - iPhone 17 - 2026-06-13 at 22 12 01" src="https://github.com/user-attachments/assets/66d80dd3-c500-4de7-afd1-64b17137d25a" />

### Editing LaTeX

When you edit the text of `MathTextView` the underlying LaTeX codes will be shown, which you can edit to your liking. As soon as you finish editing the formatted equations will be shown again, so you can instantly see if your edits were successful.

<img width="302" height="656" alt="Simulator Screenshot - iPhone 17 - 2026-07-05 at 10 31 42" src="https://github.com/user-attachments/assets/7a070c6f-d9be-43f4-8d75-f55dbef42ef4" />
<img width="302" height="656" alt="Simulator Screenshot - iPhone 17 - 2026-07-05 at 10 31 35" src="https://github.com/user-attachments/assets/cf8d3636-ae17-48fd-aaa2-bde6e70cb400" />

### Copy/paste and dragging
If you select text with equations and copy/paste it in a text editor you will see the LaTeX codes in place of the equations. If you long press an equation and select 'Copy image' it will copy both the image and the LaTeX code to the pasteboard.

Dragging a selection with equations from `MathTextView` works the same way: you get the text with the LaTeX codes, and when you drag a single equation, also its image. On iOS this uses the text view's `textDragDelegate`, which `MathTextView` sets for you; if you set your own, it replaces this.

## Installation

First install this package through SPM using the Github url `https://github.com/Janneman84/iosMathText`. Make sure the library is linked to the target.

Then all you have to do is add `import iosMathText` and `import iosMath` and you should be able to access `MathTextView` and `MathLabel`.

Requires Xcode 16 or later. Supports iOS 13, tvOS 13 and macOS 10.15 and up.

## Usage example

```swift
import iosMathText
import iosMath // For accessing font name consts
```
```swift
/*
  Instance an MathTextView and/or MathLabel and add it to your UI.
  These are subclasses of UITextView/UILabel (iOS/iPadOS/tvOS) and NSTextView/NSTextField (macOS).
  They add one extra method: setMathFont() and one property: mathFont. Both do the same.
  There is also one new property: ignore$. When true it will not look for LaTeX between dollar signs.
*/

let mathText = "To solve the equation \\(5x^2 = 100\\),\n\n\\[5x^2 = 100\\]\n\n\\[\\frac{5x^2}{5} = \\frac{100}{5}\\]\n\n\\[x^2 = 20\\]\n\nNow, to solve for \\(x\\), you take the square root of both sides. Remember, when you take the square root of both sides of an equation, you must consider both the positive and negative root solutions:\n\n\\[x = \\pm\\sqrt{20}\\]\n\nSimplifying the square root of 20, knowing that \\(20 = 4 \\times 5\\) and \\(\\sqrt{4}\\) is 2, we get:\n\n\\[x = \\pm 2\\sqrt{5}\\]"

defer { mathTextView.layoutIfNeeded() } // optional
mathTextView.setMathFont(name: MTFontNameLatinModern, inlineScale: 1.1, displayScale: 1.2)
mathTextView.text = mathText

defer { mathLabel.layoutIfNeeded() } // optional
mathLabel.mathFont.name = MTFontNameNewComputerModern
mathLabel.mathFont.inlineScale = 15
mathLabel.mathFont.displayScale = 20
mathLabel.ignore$ = true
mathLabel.text = mathText
```
`layoutIfNeeded()` is not strictly necessary but if you encounter issues you could try it.

The scale params let you choose the font size of the equation relative to the font size of the text. However a value over 5 will be treated as an absolute size.

### Dollar signs
Inline math between single dollar signs follows the same rules as <a href="https://pandoc.org/MANUAL.html#math">pandoc</a>, so prices and the like aren't mistaken for math:
- The opening `$` must be followed by a non-space character. The closing `$` must come right after a non-space character and must not be followed by a digit.
- Inline math can't contain an unescaped `$` or a blank line.

So `It costs $5 or $10` stays plain text, and in `Pay $5, solve $x^2$` only `$x^2$` becomes math. To show a literal dollar sign next to math write `\$`. You can also use `\(...\)` instead, or set `ignore$ = true` to not look for math between dollar signs at all.

> **Changed:** earlier versions also treated `$ x $` (with spaces just inside the dollar signs) and `$x$5` as math. Remove those spaces, or use `\( x \)`.

### Typographic quotes and dashes
iosMath only accepts ASCII in math mode, so text typed with smart quotes and dashes, or pasted from a web page or word processor, would make an equation fail. So in equations these characters are replaced with the LaTeX they stand for: `’` `‘` → `'` (so `f’(x)` shows a prime), `“` `”` → `"`, `–` `—` → `--`, the Unicode minus `−` → `-` and a no-break space → a space. Inside `\text{…}` (and `\textbf` etc.) they're kept, as they're valid there. This happens when the text is set or editing ends, in complete math blocks only (the text around them is left as is), so `text`, copied text and the text in edit mode all have the LaTeX as rendered.

Autocorrect can still change LaTeX while typing (e.g. a standalone `i` becomes `I`). If your users type a lot of LaTeX, consider setting `autocorrectionType = .no` (`isAutomaticSpellingCorrectionEnabled = false` on macOS).

### Colors and dark mode
Equations take the color and font size of the surrounding text. They follow light and dark mode automatically, also for a view or window that overrides it (`overrideUserInterfaceStyle` on iOS/tvOS, `appearance` on macOS).

You can color parts of an equation with `\color`, using a hex color: `\color{#FF0000}{x} + y`. Named colors such as `\color{red}` aren't supported by iosMath; the equation is then shown as plain LaTeX text.

### Image cache
Each equation is rendered to an image once and then reused: the same equation with the same font, size and color isn't rendered again, e.g. in reused table cells or when the text is set again. The cache is shared by all views, limited to 32 MB by default, and emptied automatically by the system under memory pressure. You can change the limit or empty it:

```swift
MathImageCache.costLimit = 64 * 1024 * 1024 // bytes
MathImageCache.removeAll() // e.g. after registering a custom math font under an existing name
```

#### Preparing table and collection view cells
You can render equations into the cache before they're shown, so a cell scrolling into view doesn't have to render them. `MathImageCache.prewarm(_:like:)` takes all settings from the label or text view you pass (font, text color, math font, screen scale, light/dark mode), so pass one that's configured like the label in your cells:

```swift
final class EquationsViewController: UITableViewController, UITableViewDataSourcePrefetching {

    /// Configured like the label in the cells, only used as a reference for prewarming
    private let referenceLabel: MathLabel = {
        let label = MathLabel()
        label.font = .preferredFont(forTextStyle: .body)
        label.textColor = .label
        return label
    }()

    override func viewDidLoad() {
        super.viewDidLoad()
        tableView.prefetchDataSource = self
    }

    func tableView(_ tableView: UITableView, prefetchRowsAt indexPaths: [IndexPath]) {
        for indexPath in indexPaths {
            MathImageCache.prewarm(items[indexPath.row].text, like: referenceLabel)
        }
    }
}
```

A few things to keep in mind:
- Rendering happens on the main thread, so this moves the work to when the table is idle rather than off the main thread.
- If your app or a window overrides light/dark mode and you use `\color`, the reference label should be in that window (e.g. add it hidden to the table view), so it has the same appearance. Equations without `\color` don't need this.
- For long lists you may want to raise `MathImageCache.costLimit`, so prewarmed images aren't evicted before they're shown.
- Rendering is already fast (well under a millisecond per equation), so measure first whether your cells need this.

### Preparsing for e.g. Markdown parsers
Other parsers may break LaTeX codes inside your string. To prevent this you may call `preparseMath()` on the (attributed) string. This will base64 encode the LaTeX codes in the string to keep them save. The iosMathText parser will decode this automatically.

This is an example to combine iosMathText with <a href="https://github.com/chrisdhaan/CDMarkdownKit">CMarkdownKit</a>
```swift
let latexMarkdownString = ...

let mdParser = CDMarkdownParser()
let preparsedString = latexMarkdownString.preparseMath()
let parsedAttributedString = mdParser.parse(preparsedString)
iosMathTextView.attributedText = parsedAttributedString
```

So first preparse, then parse, then set to `MathTextView`/`MathLabel`.

## SwiftUI
SwiftUI doesn't support `NSTextAttachment`s (yet) so you'll need to use `UIViewRepresentable` (or `NSViewRepresentable` on macOS) to implement either `MathLabel` or `MathTextView` in your app. The [SwiftUI example app](SwiftUIExample/) shows how: see [MathTextEditor.swift](SwiftUIExample/SwiftUIExample/MathTextEditor.swift), which bridges `MathTextView` on iOS, tvOS and macOS. Its header comment lists what a bridge needs to take into account.

## MathLabel vs. MathTextView
In UIKit text is typically displayed using either UILabel or UITextView. For AppKit (macOS) this is NSTextView and NSTextField. This package subclasses these classes.

Which to use?

*MathTextView*
- auto url detection
- selectable/copyable text
- editable text
- scrollable text when it doesn't fit the container
  
*MathLabel*
- auto shrink/tighten text to make it fit, or truncate when it doesn't
- fast

All these listed features can be turned on or off. Note that tvOS can't select/edit text. Only use `MathTextView` if you have a reason to, else stick to `MathLabel` for performance. Watch out that `numberOfLines` is 1 by default, you might want to set this to 0 for unlimited lines.

### Look Up and Translate
When a selection in `MathTextView` contains equations, "Look Up" and "Translate" would otherwise get the text with gaps where the equations are. Instead:
- **iOS:** "Look Up", "Translate" and other actions that use the selected text (such as Share) get the text with the equations' LaTeX.
- **macOS:** "Look Up" in the context menu shows and looks up the text with LaTeX, and "Translate" is removed, as AppKit offers no way to give it other text.

### macOS: MathLabel width with display math
Display math (`$$...$$` and `\[...\]`) is centred. When a multi-line `NSTextField` has a centred paragraph among other paragraphs and its `preferredMaxLayoutWidth` is 0, AppKit reports a huge intrinsic width (around 20,000 pt). This is AppKit behaviour that also happens with plain text, but display math triggers it in `MathLabel`. With Auto Layout the label may then try to become extremely wide, e.g. in an `NSStackView`.

To prevent this, pin the label's width (e.g. its leading and trailing edges), or set `preferredMaxLayoutWidth`:

```swift
mathLabel.preferredMaxLayoutWidth = 300 // the width the text should wrap at
```

## Upgrading
Changes that may need your attention when upgrading from an earlier version:
- `MTAppearanceObserver` has been removed. `MathLabel` and `MathTextView` now follow their own light/dark appearance, so you no longer need to call `MTAppearanceObserver.shared.start()`. Remove that call.
- Inline math between single dollar signs follows stricter rules, see [Dollar signs](#dollar-signs).
- Xcode 16 or later is required.

## Future
I'll keep working on performance improvements, api updates, extra compatibility and new features. Let me know what you would like to see next.

## License
iosMathText is available under the MIT license. See the [LICENSE](./LICENSE)
file for more info.

