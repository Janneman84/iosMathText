//
//  ParsingTests.swift
//  iosMathTextTests
//

import XCTest
@testable import iosMathText

@MainActor
final class ParsingTests: XCTestCase {

    override func setUp() { MathImageCache.removeAll() }

    /// The LaTeX (with tags) of the equations found in `text`.
    func equations(in text: String, ignore$: Bool = false) -> [String] {
        mathAttachments(NSAttributedString(string: text).parseMath(ignore$: ignore$)).map(\.latexWithTags)
    }

    // MARK: - Delimiters and the $ rules (pandoc's)

    func testDollarRules() {
        let cases: [(String, [String])] = [
            ("It costs $5 or $10.", []),
            ("Pay $5.\n\nLater: total $10.", []),
            ("Price: $5, solve $x^2$.", ["$x^2$"]),
            ("Escaped \\$5 and \\$10 stay text.", []),
            ("Inline $x$ fine.", ["$x$"]),
            ("Odd: $5 for $x$", ["$x$"]),
            ("Display $$a+b$$ fine.", ["$$a+b$$"]),
            ("Display $$\na + b\n$$ multiline", ["$$\na + b\n$$"]),
            ("echo $HOME and $PATH", []),
            ("Spaced $ x + y $ text", []),
            ("Wrapped $a +\nb$ line", ["$a +\nb$"]),
            ("Blank line $a\n\nb$ not math", []),
            ("Escaped inside $\\$5$ ok", ["$\\$5$"]),
            ("Digit after $x$5 apples", []),
            ("Two $a$ and $b$.", ["$a$", "$b$"]),
            ("Mixed \\(y\\) and \\[z\\] and $w$", ["\\(y\\)", "\\[z\\]", "$w$"]),
            ("$x$ at start", ["$x$"]),
            ("Start $x$", ["$x$"]),
            ("Single char $1$ ok", ["$1$"]),
        ]
        for (input, expected) in cases {
            XCTAssertEqual(equations(in: input), expected, "input: \(input.debugDescription)")
        }
    }

    func testIgnoreDollarOnlyFindsBrackets() {
        XCTAssertEqual(equations(in: "Price $x$ and \\(y\\) and \\[z\\]", ignore$: true), ["\\(y\\)", "\\[z\\]"])
    }

    func testDisplayMathIsCentered() {
        let parsed = NSAttributedString(string: "Before\n$$x$$\nAfter").parseMath(ignore$: false)
        let location = (parsed.string as NSString).range(of: "\u{FFFC}").location
        XCTAssertEqual((parsed.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle)?.alignment, .center)
        XCTAssertEqual(mathAttachments(parsed).first?.mode, .display)
    }

    // MARK: - Preparsing for Markdown/HTML parsers

    func testPreparseRoundTrip() {
        let text = "It costs $5 or $10, but $x^2$ and \\(y\\) are math."
        let preparsed = text.preparseMath()
        XCTAssertTrue(preparsed.hasPrefix("It costs $5 or $10, but ✽"), preparsed)
        XCTAssertFalse(preparsed.contains("x^2"), "LaTeX is encoded")
        XCTAssertEqual(preparsed.unparseMath(), text)
        XCTAssertEqual(NSAttributedString(string: text).preparseMath().unparseMath().string, text)
    }

    // MARK: - Narrow no-break spaces (U+202F)

    let nnbsp = "\u{202F}"

    func testInsertedSpacerIsTaggedAndRemovedAgain() {
        // An equation followed by a newline gets a tagged U+202F; U+202F that belongs to the text must survive
        let original = "Bonjour\(nnbsp)!\n$x^2$\nfin à 9:41\(nnbsp)PM, 10\(nnbsp)000 $y$\nend"
        let parsed = NSAttributedString(string: original).parseMath(ignore$: false)
        XCTAssertEqual(parsed.mathSpacerRanges().count, 2, "one tagged spacer per equation followed by a newline")
        XCTAssertEqual(parsed.string.components(separatedBy: nnbsp).count - 1, 5, "3 from the text + 2 inserted")
        XCTAssertEqual(parsed.replaceAttachmentsWithLatex().string, original)
    }

    func testReplacedLatexHasNoAttachmentAttribute() {
        let parsed = NSAttributedString(string: "A $x$ B").parseMath(ignore$: false)
        XCTAssertTrue(mathAttachments(parsed.replaceAttachmentsWithLatex()).isEmpty)
    }

    // MARK: - LaTeX that fails to parse

    func testAllBrokenEquationsRevertToLatex() {
        // Used to revert only the last one
        let window = makeWindow()
        let label = makeLabel(in: window)
        show("Good $x^2$, bad $\\frac{1}{$ and bad $\\sqrt{$ too", in: label)
        XCTAssertEqual(mathAttachments(content(label)).count, 1, "only the good equation is an image")
        let text = content(label).string
        XCTAssertTrue(text.contains("$\\frac{1}{$"), text)
        XCTAssertTrue(text.contains("$\\sqrt{$"), text)
        XCTAssertTrue(MathTextAttachment.failedLatex.contains("\\frac{1}{"), "failure remembered")
    }

    // MARK: - Typographic characters (smart quotes/dashes, pasted text)

    func testNormalizedForMath() {
        let cases: [(String, String)] = [
            ("f’(x) + g’’(x)", "f'(x) + g''(x)"),
            ("‘a’ “b”", "'a' \"b\""),
            ("a–b—c", "a--b--c"),
            ("−x", "-x"),
            ("a\u{00A0}+\u{00A0}b", "a + b"),
            ("x^2", "x^2"),
            // Text commands keep their argument, including nested braces and escaped braces
            ("f’ \\text{“it’s” – {x’}} g’", "f' \\text{“it’s” – {x’}} g'"),
            ("\\textbf {a’\\}b’} c’", "\\textbf {a’\\}b’} c'"),
            ("\\textit{a’} \\mathrm{b’}", "\\textit{a’} \\mathrm{b'}"),
            ("\\texta’", "\\texta'"), // not a text command
            ("\\text{unclosed ’", "\\text{unclosed ’"),
            ("trailing \\", "trailing \\")
        ]
        for (input, expected) in cases {
            XCTAssertEqual(input.normalizedForMath(), expected, input)
        }
    }

    func testSmartQuotesAndDashesRenderAsAscii() {
        let window = makeWindow()
        let label = makeLabel(in: window)
        show("Smart $f’(x)$, ASCII $f'(x)$, dash $a–b$ and text $\\text{“hi”}$, unclosed $f’", in: label)
        let attachments = mathAttachments(content(label))
        XCTAssertEqual(attachments.map(\.latex), ["f'(x)", "f'(x)", "a--b", "\\text{“hi”}"], "all render, with ASCII LaTeX outside \\text")
        XCTAssertTrue(attachments[0].image === attachments[1].image, "’ is the prime, so the same cached image")
        XCTAssertEqual(latexText(label), "Smart $f'(x)$, ASCII $f'(x)$, dash $a--b$ and text $\\text{“hi”}$, unclosed $f’", "the text has the LaTeX as rendered")
    }

    func testNamedColorsAreNotSupported() {
        // iosMath only accepts hex colors; documented in the README
        let window = makeWindow()
        let label = makeLabel(in: window)
        show("Named $\\color{red}{x}$ and hex $\\color{#FF0000}{y}$", in: label)
        XCTAssertEqual(mathAttachments(content(label)).map(\.latex), ["\\color{#FF0000}{y}"])
    }
}
