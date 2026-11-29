//
//  SwiftUIExampleApp.swift
//  SwiftUIExample
//

import SwiftUI
import iosMathText

@main
struct SwiftUIExampleApp: App {

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        #if os(macOS)
        .defaultSize(width: 640, height: 760)
        #endif
    }
}
