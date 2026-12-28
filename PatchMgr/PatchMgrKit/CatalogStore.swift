import Foundation

public final class CatalogStore: @unchecked Sendable {
    private let paths: PatchMgrPaths
    private let queue = DispatchQueue(label: "virtualpete.patchmgr.catalog")
    private var catalog: Catalog

    public init(paths: PatchMgrPaths) {
        self.paths = paths
        if let data = try? Data(contentsOf: paths.catalogFile),
           let decoded = try? PatchMgrJSON.decode(Catalog.self, from: data) {
            self.catalog = decoded
        } else {
            self.catalog = Catalog()
        }
    }

    public func snapshot() -> Catalog {
        queue.sync { catalog }
    }

    public func replace(_ catalog: Catalog) throws {
        try queue.sync {
            self.catalog = catalog
            try persistLocked()
        }
    }

    public func mutate(_ body: (inout Catalog) throws -> Void) throws {
        try queue.sync {
            try body(&catalog)
            try persistLocked()
        }
    }

    private func persistLocked() throws {
        try FileManager.default.createDirectory(at: paths.state, withIntermediateDirectories: true)
        let data = try PatchMgrJSON.encode(catalog)
        let temp = paths.state.appendingPathComponent("catalog.json.tmp")
        try data.write(to: temp, options: .atomic)
        if FileManager.default.fileExists(atPath: paths.catalogFile.path) {
            _ = try FileManager.default.replaceItemAt(paths.catalogFile, withItemAt: temp)
        } else {
            try FileManager.default.moveItem(at: temp, to: paths.catalogFile)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: paths.catalogFile.path)
    }
}
