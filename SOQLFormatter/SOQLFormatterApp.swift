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
    @State private var schema = SchemaLibrary()

    init() {
        // Curly quotes and long dashes are invalid in SOQL, so stop macOS from inserting them.
        UserDefaults.standard.set(false, forKey: "NSAutomaticQuoteSubstitutionEnabled")
        UserDefaults.standard.set(false, forKey: "NSAutomaticDashSubstitutionEnabled")
    }

    var body: some Scene {
        // One window only: two windows would overwrite each other's autosaved queries.
        Window("SOQL Formatter", id: "main") {
            ContentView(library: library, schema: schema)
        }
        .defaultSize(width: 1120, height: 640)
        .commands {
            CommandGroup(replacing: .help) {
                TerminalCommandsButton()
                    .keyboardShortcut("?")
            }
        }

        Window("Terminal Commands", id: TerminalCommandsView.windowID) {
            TerminalCommandsView(schema: schema)
        }
        .defaultSize(width: 600, height: 700)

        Settings {
            SyncSettingsView(library: library, schema: schema)
        }
    }
}
