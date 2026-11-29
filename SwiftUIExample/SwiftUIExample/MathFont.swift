//
//  MathFont.swift
//  SwiftUIExample
//

import iosMath

/// The math fonts bundled with iosMath.
enum MathFont: String, CaseIterable, Identifiable {
    case latinModern
    case newComputerModern
    case xits
    case termes
    case pagella
    case stixTwo
    case firaMath
    case notoSansMath

    var id: Self { self }

    /// The font name to pass to `MathTextView.setMathFont(name:inlineScale:displayScale:)`.
    var fontName: String {
        switch self {
        case .latinModern:       MTFontNameLatinModern
        case .newComputerModern: MTFontNameNewComputerModern
        case .xits:              MTFontNameXITS
        case .termes:            MTFontNameTermes
        case .pagella:           MTFontNamePagella
        case .stixTwo:           MTFontNameSTIXTwo
        case .firaMath:          MTFontNameFiraMath
        case .notoSansMath:      MTFontNameNotoSansMath
        }
    }

    var displayName: String {
        switch self {
        case .latinModern:       "Latin Modern"
        case .newComputerModern: "New Computer Modern"
        case .xits:              "XITS"
        case .termes:            "TeX Gyre Termes"
        case .pagella:           "TeX Gyre Pagella"
        case .stixTwo:           "STIX Two"
        case .firaMath:          "Fira Math"
        case .notoSansMath:      "Noto Sans Math"
        }
    }
}
