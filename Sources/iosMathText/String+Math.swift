//
//  String+Math.swift
//  iosMathText
//
//  Created by Jan de Vries on 10/06/2026.
//
import Foundation

@objc extension NSString {
    /// Searches for LaTeX math strings ($$, $, \[, \() and replaces them in-place with: ✽[Base64]❄︎.
    /// This protects it from being affected by e.g. Markdown parsers.
    /// - Parameters:
    ///   - ignore$: Set to true to not search for math strings between $ ... $ and $$ ... $$.
    public func preparseMath(ignore$: Bool = false) -> NSString {
        return (self as String).preparseMath(ignore$: ignore$) as NSString
    }
    
    /// Returns string with ✽[Base64]❄︎ blocks decoded back to original LaTeX, including its tags.
    public func unparseMath() -> NSString {
        return (self as String).unparseMath() as NSString
    }
}

extension String {
    public func preparseMath(ignore$: Bool = false) -> String {
        guard let regex = ignore$ ? NSMutableAttributedString.parseLatexRegexIgnore$ : NSMutableAttributedString.parseLatexRegex else { return self }
        
        let range = NSRange(self.startIndex..<self.endIndex, in: self)
        let matches = regex.matches(in: self, options: [], range: range)
        
        // If no math blocks are found, exit early to save memory and CPU
        guard !matches.isEmpty else { return self }
        
        // Build the new string using a linear buffer to avoid O(N²) memory shifting
        var result = String()
        
        // iOS 13 safe capacity reservation using standard string count
        result.reserveCapacity(self.count + (matches.count * 30))
        
        var currentIndex = self.startIndex
        
        for match in matches {
            guard let matchRange = Range(match.range(at: 0), in: self) else { continue }
            
            // 1. Append plain text leading up to the math block
            result.append(contentsOf: self[currentIndex..<matchRange.lowerBound])
            
            // 2. Extract and encode the math block
            let fullMathString = String(self[matchRange])
            if let formulaData = fullMathString.data(using: .utf8) {
                let base64Encoded = formulaData.base64EncodedString()
                
                // 3. Append the wrapped Base64 string to our buffer
                result.append("✽")
                result.append(base64Encoded)
                result.append("❄︎")
            } else {
                // Fallback if UTF-8 conversion fails
                result.append(fullMathString)
            }
            
            currentIndex = matchRange.upperBound
        }
        
        // 4. Append remaining plain text after the last match
        result.append(contentsOf: self[currentIndex..<self.endIndex])
        
        // 5. Overwrite the original string in-place exactly once
        return result
    }

    public func unparseMath() -> String {
        guard let regex = NSMutableAttributedString.unparseLatexRegex else { return self }
        
        let range = NSRange(self.startIndex..<self.endIndex, in: self)
        let matches = regex.matches(in: self, options: [], range: range)
        
        // If no encoded blocks are found, exit early to save memory and CPU
        guard !matches.isEmpty else { return self }
        
        // Build the new string using a linear buffer to avoid O(N²) memory shifting
        var result = String()
        result.reserveCapacity(self.count)
        
        var currentIndex = self.startIndex
        
        for match in matches {
            // Group 0 is the full match including emojis: ✽[Base64]❄︎
            // Group 1 is just the Base64 string inside
            guard let fullMatchRange = Range(match.range(at: 0), in: self),
                  let base64Range = Range(match.range(at: 1), in: self) else { continue }
            
            // 1. Append plain text leading up to the encoded block
            result.append(contentsOf: self[currentIndex..<fullMatchRange.lowerBound])
            
            // 2. Extract and decode the Base64 string
            let base64String = String(self[base64Range])
            if let decodedData = Data(base64Encoded: base64String),
               let decodedMath = String(data: decodedData, encoding: .utf8) {
                // 3. Append the original LaTeX string to our buffer
                result.append(decodedMath)
            } else {
                // Fallback: if decoding fails, keep the original encoded block untouched
                result.append(contentsOf: self[fullMatchRange])
            }
            
            currentIndex = fullMatchRange.upperBound
        }
        
        // 4. Append remaining plain text after the last match
        result.append(contentsOf: self[currentIndex..<self.endIndex])
        
        return result
    }
}

// MARK: - Extension for In-Place Mutation (NSMutableAttributedString)
extension String {
    /// Typographic characters that smart quotes/dashes, word processors and web pages put in, mapped to the ASCII LaTeX
    /// they stand for. iosMath rejects any non-ASCII character in math mode, which would make the whole equation fail.
    private static let mathNormalizations: [Unicode.Scalar: String] = [
        "\u{2018}": "'", "\u{2019}": "'",       // ‘ ’ (smart quotes turn the prime in f'(x) into ’)
        "\u{201C}": "\"", "\u{201D}": "\"",     // “ ”
        "\u{2013}": "--", "\u{2014}": "--",     // – — (smart dashes: `--` becomes – on macOS, — on iOS)
        "\u{2212}": "-",                        // − (Unicode minus)
        "\u{00A0}": " "                         // no-break space
    ]

    /// iosMath's text commands, whose argument is read raw: non-ASCII is fine there and is left alone.
    private static let mathTextCommands: Set<String> = ["text", "textrm", "textbf", "textit", "textsf", "texttt"]

    /// The LaTeX with typographic quotes, dashes, minus signs and no-break spaces replaced by their ASCII equivalents,
    /// except inside `\text{…}` and the other text commands. `parseMath()` stores each equation's LaTeX this way.
    func normalizedForMath() -> String {
        let replacements = mathNormalizationReplacements()
        guard !replacements.isEmpty else { return self }
        let result = NSMutableString(string: self)
        for replacement in replacements.reversed() { // back to front so earlier ranges stay valid
            result.replaceCharacters(in: replacement.range, with: replacement.string)
        }
        return result as String
    }

    /// Where the typographic characters are (UTF-16 ranges, in order) and what they're replaced with,
    /// skipping the arguments of text commands.
    private func mathNormalizationReplacements() -> [(range: NSRange, string: String)] {
        guard unicodeScalars.contains(where: { Self.mathNormalizations[$0] != nil }) else { return [] }
        let scalars = Array(unicodeScalars)
        var replacements: [(range: NSRange, string: String)] = []
        var i = 0, offset = 0 // scalar index, UTF-16 offset
        func advance() { offset += scalars[i].utf16.count; i += 1 }
        func isLetter(_ c: Unicode.Scalar) -> Bool { ("a"..."z").contains(c) || ("A"..."Z").contains(c) }

        while i < scalars.count {
            let c = scalars[i]
            if c == "\\" {
                // A command name is a run of letters; otherwise it's a backslash + one character (e.g. \{ or \$).
                var end = i + 1
                while end < scalars.count, isLetter(scalars[end]) { end += 1 }
                if end == i + 1 { end = min(i + 2, scalars.count) }
                let name = String(String.UnicodeScalarView(scalars[(i + 1)..<end]))
                while i < end { advance() }
                guard Self.mathTextCommands.contains(name) else { continue }
                // Skip the {…} argument, allowing nested braces and escapes.
                while i < scalars.count, scalars[i] == " " { advance() }
                guard i < scalars.count, scalars[i] == "{" else { continue }
                var depth = 0
                while i < scalars.count {
                    let t = scalars[i]
                    advance()
                    if t == "\\", i < scalars.count {
                        advance()
                    } else if t == "{" {
                        depth += 1
                    } else if t == "}" {
                        depth -= 1
                        if depth == 0 { break }
                    }
                }
            } else {
                if let replacement = Self.mathNormalizations[c] {
                    replacements.append((NSRange(location: offset, length: c.utf16.count), replacement))
                }
                advance()
            }
        }
        return replacements
    }
}

extension NSMutableAttributedString {

    /// Inline `$...$` math, following pandoc's rules so dollar amounts and the like aren't mistaken for math:
    /// - the opening `$` is not escaped (`\$`) or part of `$$`, and is followed by a non-space character;
    /// - the closing `$` is not escaped, follows a non-space character and is not followed by a digit;
    /// - the content contains no unescaped `$` and no blank line (a single line break is allowed).
    /// So `$5 or $10` and `$HOME and $PATH` are not math, and in `$5, solve $x^2$` only `$x^2$` is.
    private static let inlineDollarPattern =
        #"(?<![\\$])\$(?=[^\s$])"#              // opening $
      + #"(?:\\\$|[^$\n]|\n(?!\s*\n))*?"#       // content: escaped $, anything but $ or newline, or a newline not starting a blank line
      + #"(?<=\S)(?<!\\)\$(?!\d)"#              // closing $

    // Pre-compiled regex patterns for performance and iOS 13 compatibility
    static let parseLatexRegex: NSRegularExpression? = {
        let pattern = #"((?<!\\)\$\$.*?(?<!\\)\$\$)|("# + inlineDollarPattern + #")|(\\\[.*?\\\])|(\\\(.*?\\\))"#
        return try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
    }()
    
    static let parseLatexRegexIgnore$: NSRegularExpression? = {
        let pattern = "(\\\\\\[.*?\\\\\\])|(\\\\\\(.*?\\\\\\))"
        return try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
    }()
    
    static let unparseLatexRegex: NSRegularExpression? = {
        let pattern = "\\✽(.*?)\\❄︎"
        return try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators])
    }()
    
    /// Searches for LaTeX math strings ($$, $, \[, \() and replaces them in-place with: ✽[Base64]❄︎
    /// Preserves all other text attributes.
    func xparseMath(ignore$: Bool) {
        guard let regex = ignore$ ? NSMutableAttributedString.parseLatexRegexIgnore$ : NSMutableAttributedString.parseLatexRegex else { return }
        
        let fullRange = NSRange(location: 0, length: self.length)
        let matches = regex.matches(in: self.string, options: [], range: fullRange)
        
        // Process from back to front to prevent index shifting during replacement
        for match in matches.reversed() {
            let matchRange = match.range(at: 0)
            
            // Extract the plain math string from the attributed string
            let fullMathString = (self.string as NSString).substring(with: matchRange)
            
            if let formulaData = fullMathString.data(using: .utf8) {
                let base64Encoded = formulaData.base64EncodedString()
                let formattedResult = "✽\(base64Encoded)❄︎"
                
                // Replace the text while preserving attributes from the original first character
                self.replaceCharacters(in: matchRange, with: formattedResult)
            }
        }
    }
    
    /// Searches for ✽[Base64]❄︎ blocks and replaces them in-place with the decoded LaTeX string.
    /// Preserves all other text attributes.
    func xunparseMath() {
        guard let regex = NSMutableAttributedString.unparseLatexRegex else { return }
        
        let fullRange = NSRange(location: 0, length: self.length)
        let matches = regex.matches(in: self.string, options: [], range: fullRange)
        
        // Process from back to front to prevent index shifting during replacement
        for match in matches.reversed() {
            let fullMatchRange = match.range(at: 0)
            let base64Range = match.range(at: 1)
            
            let base64String = (self.string as NSString).substring(with: base64Range)
            
            if let decodedData = Data(base64Encoded: base64String),
               let decodedMath = String(data: decodedData, encoding: .utf8) {
                
                // Replace the encoded block with the original LaTeX string
                self.replaceCharacters(in: fullMatchRange, with: decodedMath)
            }
        }
    }
}

// MARK: - Extension for Non-Mutating Strings (NSAttributedString)
@objc extension NSAttributedString {
    
    /// Returns a new attributed string with LaTeX math strings replaced by ✽[Base64]❄︎
    /// This protects it from being affected by e.g. Markdown parsers.
    /// - Parameters:
    ///   - ignore$: Set to true to not search for math strings between $ ... $ and $$ ... $$.
    public func preparseMath(ignore$: Bool = false) -> NSAttributedString {
        let mutableCopy = NSMutableAttributedString(attributedString: self)
        mutableCopy.xparseMath(ignore$: ignore$)
        return NSAttributedString(attributedString: mutableCopy)
    }
    
    /// Returns a new attributed string with ✽[Base64]❄︎ blocks decoded back to original LaTeX, including its tags.
    public func unparseMath() -> NSAttributedString {
        let mutableCopy = NSMutableAttributedString(attributedString: self)
        mutableCopy.xunparseMath()
        return NSAttributedString(attributedString: mutableCopy)
    }
}

