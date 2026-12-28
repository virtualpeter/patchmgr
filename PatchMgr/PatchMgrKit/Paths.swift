import Foundation

public struct PatchMgrPaths: Sendable, Equatable {
    public var root: URL

    public init(root: URL) {
        self.root = root.standardizedFileURL
    }

    public static let production = PatchMgrPaths(
        root: URL(fileURLWithPath: PatchMgrConstants.defaultSupportRoot, isDirectory: true)
    )

    public var inbox: URL { root.appendingPathComponent("Inbox", isDirectory: true) }
    public var staging: URL { root.appendingPathComponent("Staging", isDirectory: true) }
    public var quarantine: URL { root.appendingPathComponent("Quarantine", isDirectory: true) }
    public var state: URL { root.appendingPathComponent("State", isDirectory: true) }
    public var catalogFile: URL { state.appendingPathComponent("catalog.json") }
    public var lockFile: URL { state.appendingPathComponent("install.lock") }

    public var allDirectories: [URL] {
        [root, inbox, staging, quarantine, state]
    }
}
