//
//  SwiftUIExampleApp.swift
//  SwiftUIExample
//

import SwiftUI
import iosMathText

@main
struct SwiftUIExampleApp: App {

    init() {
        #if os(macOS)
        // On macOS the equation images are rendered with a fixed color, so they need to be re-rendered
        // when the app switches between light and dark mode. This observer takes care of that.
        MTAppearanceObserver.shared.start()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        #if os(macOS)
        .defaultSize(width: 640, height: 760)
        #endif
    }
}
