//
//  ContentView.swift
//  SwiftUIExample
//

import SwiftUI

struct ContentView: View {

    @State private var text = SampleText.equationSolve
    @State private var mathFont: MathFont = .latinModern
    @State private var mathScale: Double = 1.1
    @State private var isEditing = false
    #if os(tvOS)
    @State private var scroller = MathTextScroller()
    @FocusState private var isTextFocused: Bool
    #endif

    private static let scaleRange: ClosedRange<Double> = 0.5...3.0
    private static let scaleStep = 0.1

    var body: some View {
        VStack(spacing: 0) {
            topBar
            Divider()
            mathTextEditor
            #if !os(macOS)
            // Let the text scroll under the home indicator (iOS) / into the overscan area (tvOS), but keep
            // respecting the keyboard. The text view still gets the safe area as content inset, so the last
            // line can scroll clear of it.
            .ignoresSafeArea(.container, edges: .bottom)
            #endif
        }
    }

    @ViewBuilder
    private var mathTextEditor: some View {
        #if os(tvOS)
        // The text view is made focusable here, and scrolled with the remote through `scroller`.
        MathTextEditor(
            text: $text,
            isEditing: $isEditing,
            mathFontName: mathFont.fontName,
            mathScale: mathScale,
            scroller: scroller
        )
        .focusable()
        .focused($isTextFocused)
        .onMoveCommand { scroller.scroll($0) }
        .background(isTextFocused ? Color.primary.opacity(0.06) : .clear)
        .animation(.easeOut(duration: 0.2), value: isTextFocused)
        #else
        MathTextEditor(
            text: $text,
            isEditing: $isEditing,
            mathFontName: mathFont.fontName,
            mathScale: mathScale
        )
        #endif
    }

    // MARK: - Top bar

    private var topBar: some View {
        ZStack {
            if isEditing {
                HStack {
                    Spacer()
                    Button("Done") { isEditing = false }
                        .bold()
                        #if os(macOS)
                        .keyboardShortcut(.return, modifiers: .command)
                        #endif
                }
            } else {
                controls
            }
        }
        .padding(.horizontal)
        .padding(.vertical, barVerticalPadding)
        .frame(maxWidth: .infinity)
        #if os(tvOS)
        // Keep focus in the text while it isn't scrolled to the top, so pressing up scrolls instead of leaving.
        .disabled(isTextFocused && !scroller.isAtTop)
        #else
        .background(.bar) // not available on tvOS
        #endif
    }

    private var controls: some View {
        HStack(spacing: 16) {
            Picker("Math font", selection: $mathFont) {
                ForEach(MathFont.allCases) { font in
                    Text(font.displayName).tag(font)
                }
            }
            .pickerStyle(.menu)
            #if !os(macOS)
            .labelsHidden()
            #endif
            .fixedSize()

            Spacer(minLength: 0)

            sizeControl
        }
    }

    @ViewBuilder
    private var sizeControl: some View {
        let label = Text("\(mathScale, format: .number.precision(.fractionLength(1)))×")
        #if os(tvOS)
        // Slider and Stepper are not available on tvOS.
        HStack(spacing: 24) {
            Button { changeScale(by: -Self.scaleStep) } label: { Image(systemName: "minus") }
                .disabled(mathScale <= Self.scaleRange.lowerBound)
            label
                .monospacedDigit()
                .frame(minWidth: 80)
            Button { changeScale(by: Self.scaleStep) } label: { Image(systemName: "plus") }
                .disabled(mathScale >= Self.scaleRange.upperBound)
        }
        #else
        HStack(spacing: 8) {
            Image(systemName: "x.squareroot")
                .foregroundStyle(.secondary)
            Slider(value: $mathScale, in: Self.scaleRange, step: Self.scaleStep)
                .frame(minWidth: 100, maxWidth: 240)
            label
                .monospacedDigit()
                .frame(minWidth: 36, alignment: .trailing)
        }
        #endif
    }

    private func changeScale(by delta: Double) {
        let newValue = (mathScale + delta).clamped(to: Self.scaleRange)
        mathScale = (newValue * 10).rounded() / 10 // avoid floating point drift
    }

    private var barVerticalPadding: CGFloat {
        #if os(tvOS)
        24
        #elseif os(macOS)
        8
        #else
        6
        #endif
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}

#Preview {
    ContentView()
}
