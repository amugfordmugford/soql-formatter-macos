//
//  SalesforceSchema.swift
//  SOQLFormatter
//

import Foundation

nonisolated struct SchemaField: Codable, Equatable, Identifiable {
    let name: String
    let label: String
    let type: String
    let filterable: Bool
    /// Set on lookup fields, for example Account for AccountId.
    var relationshipName: String?
    var referenceTo: [String]?

    var id: String { name }

    var valueStyle: ValueStyle {
        switch type {
        case "id", "reference": .id
        case "email": .email
        case "phone": .phone
        case "int", "long", "double", "currency", "percent": .number
        case "date": .date
        case "datetime": .dateTime
        case "boolean": .boolean
        default: .text
        }
    }
}

nonisolated struct SchemaObject: Codable, Equatable, Identifiable {
    let name: String
    let label: String
    let fields: [SchemaField]
    /// When this object was imported. The newest import wins when Macs sync.
    var imported: Date?

    var id: String { name }

    func field(_ name: String) -> SchemaField? {
        fields.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }
}

nonisolated struct SchemaOrg: Codable, Equatable, Identifiable {
    let name: String
    var objects: [SchemaObject]
    var imported: Date

    var id: String { name }

    func object(_ name: String) -> SchemaObject? {
        objects.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Finds a field by name, following lookups such as Account.Name when that object is imported.
    func field(_ path: String, on objectName: String) -> SchemaField? {
        var parts = path.split(separator: ".").map(String.init)
        guard let last = parts.popLast(), var current = object(objectName) else { return nil }
        for part in parts {
            let lookup = current.fields.first { $0.relationshipName?.caseInsensitiveCompare(part) == .orderedSame }
            guard let target = lookup?.referenceTo?.first, let next = object(target) else { return nil }
            current = next
        }
        return current.field(last)
    }
}

extension SchemaOrg {
    /// The org to use for a query. Returns nil when the query's own org isn't imported on this Mac,
    /// because checking it against another org would give misleading warnings.
    nonisolated static func resolve(for query: SavedQuery, in orgs: [SchemaOrg], preferred: String?) -> SchemaOrg? {
        if let name = query.org {
            return orgs.first { $0.name == name }
        }
        // No org chosen yet, so prefer one that has the query's object.
        let standard = orgs.first { $0.name == preferred } ?? orgs.first
        guard let objectName = SOQLTemplate(query.query).objectName, standard?.object(objectName) == nil else {
            return standard
        }
        return orgs.first { $0.object(objectName) != nil } ?? standard
    }
}

nonisolated enum SchemaImportError: LocalizedError, Equatable {
    case commandFailed(String)
    case notAnExport
    case nothingToImport

    var errorDescription: String? {
        switch self {
        case .commandFailed(let message): "The Salesforce export failed: \(message)"
        case .notAnExport: "This isn't an object export from the Salesforce CLI."
        case .nothingToImport: "There are no exported objects in that folder."
        }
    }
}

/// Reads the output of `sf sobject describe --json`.
nonisolated enum SchemaImport {
    struct FolderResult {
        var objects: [SchemaObject] = []
        var failedFiles: [String] = []
    }

    static func object(from data: Data) throws -> SchemaObject {
        guard let export = try? JSONDecoder().decode(Export.self, from: data) else {
            throw SchemaImportError.notAnExport
        }
        if let object = export.result {
            return SchemaObject(
                name: object.name,
                label: object.label,
                fields: object.fields.sorted { $0.label.localizedStandardCompare($1.label) == .orderedAscending }
            )
        }
        if let status = export.status, status != 0 {
            throw SchemaImportError.commandFailed(export.message ?? "unknown error")
        }
        throw SchemaImportError.notAnExport
    }

    static func objects(in folder: URL) throws -> FolderResult {
        let files = try FileManager.default
            .contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter { $0.pathExtension.lowercased() == "json" }
        var result = FolderResult()
        for file in files {
            do {
                result.objects.append(try object(from: Data(contentsOf: file)))
            } catch {
                result.failedFiles.append(file.lastPathComponent)
            }
        }
        if result.objects.isEmpty {
            throw SchemaImportError.nothingToImport
        }
        return result
    }

    private struct Export: Decodable {
        let status: Int?
        let message: String?
        let result: SchemaObject?
    }
}
