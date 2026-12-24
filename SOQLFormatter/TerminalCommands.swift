//
//  TerminalCommands.swift
//  SOQLFormatter
//

import Foundation

/// The commands shown in the Terminal Commands window.
/// Each is a single line, because Terminal can mangle pasted commands that span several.
nonisolated enum TerminalCommands {
    static let defaultFolder = "~/soql-formatter-macos"
    static let listOrgs = "sf org list"

    static func logIn(org: String) -> String {
        "sf org login web --alias \(quoted(org))"
    }

    static func listObjects(org: String) -> String {
        "sf sobject list --target-org \(quoted(org))"
    }

    static func export(_ objects: [String], org: String, folder: String) -> String {
        ([goTo(folder), "&&", "./scripts/export-fields.sh", quoted(org)] + objects.map(quoted)).joined(separator: " ")
    }

    static func getLatestCode(folder: String) -> String {
        "\(goTo(folder)) && git pull --rebase"
    }

    static func saveChanges(folder: String) -> String {
        "\(goTo(folder)) && git add -A && git commit -m \"Describe what you changed\" && git push"
    }

    /// Builds for Intel and Apple silicon. The old zip is replaced only if the build succeeds.
    /// It builds outside the project, because iCloud adds file attributes in Documents that code signing rejects.
    static func createZip(folder: String) -> String {
        let build = "~/Library/Developer/SOQLFormatterBuild"
        let app = "\(build)/Build/Products/Release/SOQLFormatter.app"
        let steps: [String] = [
            goTo(folder),
            "xcodebuild -project SOQLFormatter.xcodeproj -scheme SOQLFormatter -configuration Release -destination 'generic/platform=macOS' -derivedDataPath \(build) ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO build",
            "lipo -archs \(app)/Contents/MacOS/SOQLFormatter",
            "ditto -c -k --keepParent \(app) ~/Library/Mobile\\ Documents/com~apple~CloudDocs/SOQLFormatter.zip",
            "echo 'Zip is ready in iCloud Drive'",
        ]
        return steps.joined(separator: " && ")
    }

    /// Keeps a leading ~/ outside the quotes, because the shell doesn't expand it inside them.
    private static func goTo(_ folder: String) -> String {
        folder.hasPrefix("~/") ? "cd ~/" + quoted(String(folder.dropFirst(2))) : "cd " + quoted(folder)
    }

    /// Leaves plain names as they are and puts anything else in single quotes for the shell.
    static func quoted(_ text: String) -> String {
        let plain = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-.@/"
        if !text.isEmpty, text.allSatisfy({ plain.contains($0) }) {
            return text
        }
        return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
