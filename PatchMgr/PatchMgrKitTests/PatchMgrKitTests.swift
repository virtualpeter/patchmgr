import Foundation
import Testing
@testable import PatchMgrKit

struct PathGuardTests {
    @Test func rejectsUnsafePackageNames() {
        #expect(PathGuard.isSafePackageFileName("Chrome.pkg"))
        #expect(!PathGuard.isSafePackageFileName("../Chrome.pkg"))
        #expect(!PathGuard.isSafePackageFileName("Chrome.pkg/evil"))
        #expect(!PathGuard.isSafePackageFileName("notes.txt"))
        #expect(!PathGuard.isSafePackageFileName(""))
    }

    @Test func rejectsSymlinkInboxItems() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = PatchMgrPaths(root: root)
        try createLayout(paths)

        let target = paths.inbox.appendingPathComponent("real.pkg")
        try Data("pkg".utf8).write(to: target)
        let link = paths.inbox.appendingPathComponent("link.pkg")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        #expect(throws: PathGuardError.symbolicLink(link.path)) {
            try PathGuard.inspectInboxItem(directory: paths.inbox, name: "link.pkg")
        }
    }

    @Test func failClosedWhenInboxIsWorldWritable() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = PatchMgrPaths(root: root)
        try createLayout(paths)
        try FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: paths.inbox.path)

        #expect(throws: PathGuardError.groupOrOtherWritable(paths.inbox.path)) {
            try PathGuard.validateSupportLayout(paths: paths, expectedOwner: geteuid(), requireRootOnlyWrites: true)
        }
    }
}

struct StagerTests {
    @Test func stagesRegularPackageAndPinsHash() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = PatchMgrPaths(root: root)
        try createLayout(paths)
        let source = paths.inbox.appendingPathComponent("Vendor.pkg")
        try Data("fake-package-bytes".utf8).write(to: source)

        let store = CatalogStore(paths: paths)
        let stager = PackageStager(
            paths: paths,
            store: store,
            inspector: StubInspector(),
            expectedOwner: geteuid(),
            requireRootOnlyWrites: true
        )
        let catalog = stager.scan(policy: .default)
        #expect(catalog.inboxHealthy)
        #expect(catalog.updates.count == 1)
        #expect(!FileManager.default.fileExists(atPath: source.path))

        let update = try #require(catalog.updates.first)
        let staged = stager.stagedURL(for: update)
        try PathGuard.ensureHash(update.sha256, ofFile: staged)

        try Data("tampered".utf8).write(to: staged)
        #expect(throws: PathGuardError.hashMismatch) {
            try PathGuard.ensureHash(update.sha256, ofFile: staged)
        }
    }

    @Test func quarantinesSymlinkPackages() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = PatchMgrPaths(root: root)
        try createLayout(paths)
        let target = root.appendingPathComponent("outside.pkg")
        try Data("outside".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(
            at: paths.inbox.appendingPathComponent("Vendor.pkg"),
            withDestinationURL: target
        )

        let store = CatalogStore(paths: paths)
        let stager = PackageStager(
            paths: paths,
            store: store,
            inspector: StubInspector(),
            expectedOwner: geteuid(),
            requireRootOnlyWrites: true
        )
        let catalog = stager.scan(policy: .default)
        #expect(catalog.updates.isEmpty)
        let quarantined = try FileManager.default.contentsOfDirectory(atPath: paths.quarantine.path)
        #expect(!quarantined.isEmpty)
    }
}

struct PolicyTests {
    @Test func deferralHonorsMaxDeferralsAndDeadline() {
        let policy = PatchPolicy(deferralDurationsMinutes: [60, 120], maxDeferrals: 2, deadlineHours: 24)
        let staged = Date(timeIntervalSince1970: 1_000_000)
        var update = PendingUpdate(
            fileName: "a.pkg",
            title: "App",
            version: "1",
            byteSize: 10,
            sha256: "abc",
            stagedAt: staged,
            deadline: policy.deadline(from: staged),
            signatureSummary: "unsigned"
        )

        let first = PolicyEngine.applyDeferral(to: update, policy: policy, now: staged)
        #expect(first?.deferralCount == 1)
        update = first!
        let second = PolicyEngine.applyDeferral(to: update, policy: policy, now: staged)
        #expect(second?.deferralCount == 2)
        #expect(PolicyEngine.applyDeferral(to: second!, policy: policy, now: staged) == nil)
        #expect(policy.isPastDeadline(second!, now: staged.addingTimeInterval(25 * 3600)))
    }

    @Test func quietHoursWrapMidnight() {
        let policy = PatchPolicy(quietHoursStart: "22:00", quietHoursEnd: "07:00")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let late = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 23, minute: 0))!
        let morning = calendar.date(from: DateComponents(year: 2026, month: 1, day: 2, hour: 8, minute: 0))!
        #expect(policy.isInQuietHours(now: late, calendar: calendar))
        #expect(!policy.isInQuietHours(now: morning, calendar: calendar))
    }
}

struct XPCEncodingTests {
    @Test func catalogSnapshotRoundTrip() throws {
        let update = PendingUpdate(
            fileName: "a.pkg",
            title: "App",
            version: "2.0",
            byteSize: 42,
            sha256: "deadbeef",
            stagedAt: Date(timeIntervalSince1970: 10),
            deadline: Date(timeIntervalSince1970: 20),
            signatureSummary: "signed"
        )
        let snapshot = CatalogSnapshot(
            updates: [PendingUpdateDTO(update: update, maxDeferrals: 3)],
            inboxHealthy: true,
            lastError: nil,
            allowInstallAll: true,
            job: JobStatus()
        )
        let data = try PatchMgrJSON.encode(snapshot)
        let decoded = try PatchMgrJSON.decode(CatalogSnapshot.self, from: data)
        #expect(decoded == snapshot)
    }

    @Test func uuidParserRejectsPaths() {
        #expect(UUIDList.parse(["/tmp/evil.pkg"]) == nil)
        #expect(UUIDList.parse([UUID().uuidString]) != nil)
    }

    @Test func clientGateRequiresConsoleUser() {
        #expect(ClientGate.allows(effectiveUID: 501, consoleUID: 501))
        #expect(!ClientGate.allows(effectiveUID: 502, consoleUID: 501))
        #expect(!ClientGate.allows(effectiveUID: 0, consoleUID: 501))
        #expect(!ClientGate.allows(effectiveUID: 501, consoleUID: nil))
    }

    @Test func unknownUUIDIsRejectedByParserOnlyWhenMalformed() {
        #expect(UUIDList.parse(["not-a-uuid"]) == nil)
        #expect(UUIDList.parse(["/Library/Application Support/PatchMgr/Inbox/evil.pkg"]) == nil)
    }

    @Test func signingRequirementPinsTeamWhenPresent() {
        let pinned = CodeSigning.requirement(identifier: "virtualpete.patchmgr", teamID: "ABCDE12345", allowIdentifierOnly: false)
        #expect(pinned.contains("anchor apple generic"))
        #expect(pinned.contains("ABCDE12345"))
        let local = CodeSigning.requirement(identifier: "virtualpete.patchmgr", teamID: nil, allowIdentifierOnly: true)
        #expect(local == "identifier \"virtualpete.patchmgr\"")
    }
}

private struct StubInspector: PackageInspecting {
    func inspect(packageAt url: URL) -> PackageMetadata {
        PackageMetadata(title: "Vendor", version: "1.0", requiresRestart: false)
    }

    func signatureSummary(packageAt url: URL) -> String {
        "stub-signature"
    }
}

private func makeTempRoot() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("patchmgr-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func createLayout(_ paths: PatchMgrPaths) throws {
    for directory in paths.allDirectories {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
    }
}
