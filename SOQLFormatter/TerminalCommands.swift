//
//  TerminalCommands.swift
//  SOQLFormatter
//

import Foundation

/// The commands shown in the Terminal Commands window.
/// Each is a single line, because Terminal can mangle pasted commands that span several.
nonisolated enum TerminalCommands {
    static let project = "cd ~/soql-formatter-macos"
    static let listOrgs = "sf org list"

    static func logIn(org: String) -> String {
        "sf org login web --alias \(quoted(org))"
    }

    static func listObjects(org: String) -> String {
        "sf sobject list --target-org \(quoted(org))"
    }

    static func export(_ objects: [String], org: String) -> String {
        ([project, "&&", "./scripts/export-fields.sh", quoted(org)] + objects.map(quoted)).joined(separator: " ")
    }

    /// Builds for Intel and Apple silicon. The old zip is replaced only if the build succeeds.
    static let createZip: String = {
        let app = "build/Build/Products/Release/SOQLFormatter.app"
        let steps: [String] = [
            project,
            "xcodebuild -project SOQLFormatter.xcodeproj -scheme SOQLFormatter -configuration Release -destination 'generic/platform=macOS' -derivedDataPath build ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO build",
            "lipo -archs \(app)/Contents/MacOS/SOQLFormatter",
            "ditto -c -k --keepParent \(app) ~/Library/Mobile\\ Documents/com~apple~CloudDocs/SOQLFormatter.zip",
            "echo 'Zip is ready in iCloud Drive'",
        ]
        return steps.joined(separator: " && ")
    }()

    /// Leaves plain names as they are and puts anything else in single quotes for the shell.
    static func quoted(_ text: String) -> String {
        let plain = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-.@"
        if !text.isEmpty, text.allSatisfy({ plain.contains($0) }) {
            return text
        }
        return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
