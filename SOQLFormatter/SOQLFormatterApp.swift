//
//  SOQLFormatterApp.swift
//  SOQLFormatter
//
//  Created by Andrew Mugford on 2025-11-04.
//

import SwiftUI

@main
struct SOQLFormatterApp: App {
    @State private var library = QueryLibrary()

    init() {
        // Curly quotes and long dashes are invalid in SOQL, so stop macOS from inserting them.
        UserDefaults.standard.set(false, forKey: "NSAutomaticQuoteSubstitutionEnabled")
        UserDefaults.standard.set(false, forKey: "NSAutomaticDashSubstitutionEnabled")
    }

    var body: some Scene {
        // One window only: two windows would overwrite each other's autosaved queries.
        Window("SOQL Formatter", id: "main") {
            ContentView(library: library)
        }
        .defaultSize(width: 960, height: 640)

        Settings {
            SyncSettingsView(library: library)
        }
    }
}
