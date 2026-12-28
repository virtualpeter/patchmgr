import Foundation
import os

public struct PackageMetadata: Sendable, Equatable {
    public var title: String
    public var version: String
    public var requiresRestart: Bool

    public init(title: String, version: String, requiresRestart: Bool) {
        self.title = title
        self.version = version
        self.requiresRestart = requiresRestart
    }
}

public protocol PackageInspecting: Sendable {
    func inspect(packageAt url: URL) -> PackageMetadata
    func signatureSummary(packageAt url: URL) -> String
}

public struct DefaultPackageInspector: PackageInspecting {
    public init() {}

    public func inspect(packageAt url: URL) -> PackageMetadata {
        let fallback = PackageMetadata(
            title: url.deletingPathExtension().lastPathComponent,
            version: "Unknown",
            requiresRestart: false
        )
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("patchmgr-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: temp) }
        do {
            try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: PatchMgrConstants.pkgutilPath)
            process.arguments = ["--expand-full", url.path, temp.appendingPathComponent("expanded").path]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return fallback }
            return parseExpandedPackage(at: temp.appendingPathComponent("expanded"), fallback: fallback)
        } catch {
            return fallback
        }
    }

    public func signatureSummary(packageAt url: URL) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: PatchMgrConstants.pkgutilPath)
        process.arguments = ["--check-signature", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if text.isEmpty {
                return process.terminationStatus == 0 ? "signed" : "unsigned-or-unreadable"
            }
            return String(text.prefix(500))
        } catch {
            return "signature-check-failed"
        }
    }

    private func parseExpandedPackage(at root: URL, fallback: PackageMetadata) -> PackageMetadata {
        let distribution = root.appendingPathComponent("Distribution")
        if let xml = try? String(contentsOf: distribution, encoding: .utf8) {
            let title = firstMatch(in: xml, pattern: #"<title>([^<]+)</title>"#) ?? fallback.title
            let version = firstMatch(in: xml, pattern: #"version=\"([^\"]+)\""#) ?? fallback.version
            let restart = xml.localizedCaseInsensitiveContains("RequireRestart") || xml.localizedCaseInsensitiveContains("RestartAction")
            return PackageMetadata(title: title, version: version, requiresRestart: restart)
        }
        if let enumerator = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) {
            for case let file as URL in enumerator where file.lastPathComponent == "PackageInfo" {
                if let xml = try? String(contentsOf: file, encoding: .utf8) {
                    let title = firstMatch(in: xml, pattern: #"identifier=\"([^\"]+)\""#) ?? fallback.title
                    let version = firstMatch(in: xml, pattern: #"version=\"([^\"]+)\""#) ?? fallback.version
                    let restart = xml.localizedCaseInsensitiveContains("RestartAction")
                    return PackageMetadata(title: title, version: version, requiresRestart: restart)
                }
            }
        }
        return fallback
    }

    private func firstMatch(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range), match.numberOfRanges > 1,
              let swiftRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }
}

public final class PackageStager: @unchecked Sendable {
    private let paths: PatchMgrPaths
    private let store: CatalogStore
    private let inspector: PackageInspecting
    private let expectedOwner: uid_t
    private let requireRootOnlyWrites: Bool
    private let logger = Logger(subsystem: PatchMgrConstants.logSubsystem, category: "stager")

    public init(
        paths: PatchMgrPaths,
        store: CatalogStore,
        inspector: PackageInspecting = DefaultPackageInspector(),
        expectedOwner: uid_t,
        requireRootOnlyWrites: Bool
    ) {
        self.paths = paths
        self.store = store
        self.inspector = inspector
        self.expectedOwner = expectedOwner
        self.requireRootOnlyWrites = requireRootOnlyWrites
    }

    public func prepareDirectories() throws {
        for directory in paths.allDirectories {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if requireRootOnlyWrites {
                try FileManager.default.setAttributes(
                    [.posixPermissions: 0o755, .ownerAccountID: NSNumber(value: expectedOwner)],
                    ofItemAtPath: directory.path
                )
            }
        }
    }

    @discardableResult
    public func scan(policy: PatchPolicy, now: Date = Date()) -> Catalog {
        do {
            try prepareDirectories()
            try PathGuard.validateSupportLayout(
                paths: paths,
                expectedOwner: expectedOwner,
                requireRootOnlyWrites: requireRootOnlyWrites
            )
        } catch {
            logger.error("Inbox layout failed closed: \(error.localizedDescription, privacy: .public)")
            try? store.mutate { catalog in
                catalog.inboxHealthy = false
                catalog.lastError = error.localizedDescription
                catalog.lastScanAt = now
            }
            return store.snapshot()
        }

        let names = (try? FileManager.default.contentsOfDirectory(atPath: paths.inbox.path)) ?? []
        for name in names where !name.hasPrefix(".") {
            ingest(name: name, policy: policy, now: now)
        }

        try? store.mutate { catalog in
            catalog.inboxHealthy = true
            catalog.lastError = nil
            catalog.lastScanAt = now
        }
        return store.snapshot()
    }

    private func ingest(name: String, policy: PatchPolicy, now: Date) {
        do {
            let source = try PathGuard.inspectInboxItem(directory: paths.inbox, name: name)
            let stagedName = "\(UUID().uuidString).pkg"
            let staged = paths.staging.appendingPathComponent(stagedName)
            try PathGuard.copyRegularFileNoFollow(from: source, to: staged)
            let hash = try PathGuard.sha256Hex(ofFile: staged)
            let attributes = try FileManager.default.attributesOfItem(atPath: staged.path)
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            let metadata = inspector.inspect(packageAt: staged)
            let signature = inspector.signatureSummary(packageAt: staged)
            logger.info("Staged \(name, privacy: .public) signature=\(signature, privacy: .public)")

            let update = PendingUpdate(
                fileName: stagedName,
                title: metadata.title,
                version: metadata.version,
                byteSize: size,
                sha256: hash,
                stagedAt: now,
                deadline: policy.deadline(from: now),
                requiresRestart: metadata.requiresRestart,
                signatureSummary: signature
            )
            try store.mutate { catalog in
                catalog.updates.append(update)
            }
            try FileManager.default.removeItem(at: source)
        } catch {
            logger.error("Rejected \(name, privacy: .public): \(error.localizedDescription, privacy: .public)")
            quarantine(name: name)
        }
    }

    private func quarantine(name: String) {
        let source = paths.inbox.appendingPathComponent(name)
        let destination = paths.quarantine.appendingPathComponent("\(UUID().uuidString)-\(name)")
        do {
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: source, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: source)
        }
    }

    public func stagedURL(for update: PendingUpdate) -> URL {
        paths.staging.appendingPathComponent(update.fileName)
    }
}
