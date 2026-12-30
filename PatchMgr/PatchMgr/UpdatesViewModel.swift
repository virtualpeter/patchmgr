import Foundation
import PatchMgrKit
import SwiftUI

@MainActor
@Observable
final class UpdatesViewModel {
    var snapshot: CatalogSnapshot?
    var selectedIDs: Set<UUID> = []
    var errorMessage: String?
    var isBusy = false
    var shouldCloseWindow = false

    private let client: DaemonClient?
    private let usesPreviewData: Bool
    private var awaitingInstallCompletion = false

    init() {
        usesPreviewData = false
        #if DEBUG
        client = DaemonClient(allowIdentifierOnly: true)
        #else
        client = DaemonClient(allowIdentifierOnly: false)
        #endif
        client?.onCatalogChange = { [weak self] in
            Task { await self?.refresh() }
        }
        client?.onJobUpdate = { [weak self] job in
            Task { @MainActor in
                self?.snapshot?.job = job
                await self?.refresh()
            }
        }
    }

    init(preview snapshot: CatalogSnapshot) {
        usesPreviewData = true
        client = nil
        self.snapshot = snapshot
        selectedIDs = Set(snapshot.updates.map(\.id))
    }

    func start() {
        if usesPreviewData { return }
        do {
            try client?.connect()
        } catch {
            errorMessage = "Updates cannot be applied because the privileged service is unavailable."
        }
        Task { await refresh() }
    }

    func refresh() async {
        guard let client else { return }
        do {
            let snapshot = try await client.fetchSnapshot()
            self.snapshot = snapshot
            selectedIDs = selectedIDs.intersection(Set(snapshot.updates.map(\.id)))
            if selectedIDs.isEmpty {
                selectedIDs = Set(snapshot.updates.map(\.id))
            }
            errorMessage = snapshot.inboxHealthy ? snapshot.lastError : (snapshot.lastError ?? "The waiting folder is not in a safe state.")
            considerClosingAfterInstall()
        } catch {
            snapshot = nil
            errorMessage = "Updates cannot be applied because the privileged service is unavailable."
            awaitingInstallCompletion = false
        }
    }

    func toggle(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    func installSelected() async {
        guard let client else { return }
        await startInstall {
            try await client.installUpdates(Array(selectedIDs))
        }
    }

    func installAll() async {
        guard let client else { return }
        await startInstall {
            try await client.installAll()
        }
    }

    func deferSelected() async {
        guard let client else { return }
        await run {
            try await client.deferUpdates(Array(selectedIDs))
        }
        if errorMessage == nil {
            shouldCloseWindow = true
        }
    }

    func acknowledgeWindowPresented() {
        shouldCloseWindow = false
    }

    private func startInstall(_ work: () async throws -> CatalogSnapshot) async {
        awaitingInstallCompletion = true
        await run(work)
        if errorMessage != nil {
            awaitingInstallCompletion = false
            return
        }
        considerClosingAfterInstall()
    }

    private func considerClosingAfterInstall() {
        guard awaitingInstallCompletion, let snapshot else { return }
        if snapshot.job.isRunning { return }
        awaitingInstallCompletion = false
        if snapshot.job.failedIDs.isEmpty, snapshot.updates.isEmpty, errorMessage == nil {
            shouldCloseWindow = true
        }
    }

    private func run(_ work: () async throws -> CatalogSnapshot) async {
        isBusy = true
        defer { isBusy = false }
        do {
            snapshot = try await work()
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

extension CatalogSnapshot {
    static var preview: CatalogSnapshot {
        let chrome = PendingUpdate(
            fileName: "chrome.pkg",
            title: "Google Chrome",
            version: "143.0.7499.40",
            byteSize: 248_512_000,
            sha256: "abc",
            stagedAt: Date().addingTimeInterval(-3600),
            deadline: Date().addingTimeInterval(71 * 3600),
            requiresRestart: false,
            signatureSummary: "signed"
        )
        let office = PendingUpdate(
            fileName: "office.pkg",
            title: "Microsoft Word",
            version: "16.104",
            byteSize: 1_820_000_000,
            sha256: "def",
            stagedAt: Date().addingTimeInterval(-7200),
            deadline: Date().addingTimeInterval(70 * 3600),
            requiresRestart: true,
            signatureSummary: "signed"
        )
        return CatalogSnapshot(
            updates: [
                PendingUpdateDTO(update: chrome, maxDeferrals: 3),
                PendingUpdateDTO(update: office, maxDeferrals: 3)
            ],
            inboxHealthy: true,
            lastError: nil,
            allowInstallAll: true,
            job: JobStatus()
        )
    }
}
