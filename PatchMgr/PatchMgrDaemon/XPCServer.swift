import Foundation
import PatchMgrKit
import os

final class DaemonXPCService: NSObject, PatchMgrDaemonXPC {
    private let store: CatalogStore
    private let installer: InstallCoordinator
    private let policyProvider: () -> PatchPolicy
    private weak var client: PatchMgrClientXPC?
    private let logger = Logger(subsystem: PatchMgrConstants.logSubsystem, category: "xpc")

    init(store: CatalogStore, installer: InstallCoordinator, policyProvider: @escaping () -> PatchPolicy) {
        self.store = store
        self.installer = installer
        self.policyProvider = policyProvider
    }

    func attach(client: PatchMgrClientXPC?) {
        self.client = client
    }

    func notifyCatalogChanged() {
        client?.catalogDidChange()
    }

    func notifyJob(_ status: JobStatus) {
        if let data = try? PatchMgrJSON.encode(status) {
            client?.jobDidUpdate(data)
        }
        client?.catalogDidChange()
    }

    func fetchSnapshot(reply: @escaping (Data?, NSError?) -> Void) {
        reply(encodeSnapshot(), nil)
    }

    func deferUpdates(_ ids: [String], reply: @escaping (Data?, NSError?) -> Void) {
        guard let parsed = UUIDList.parse(ids) else {
            reply(nil, PatchMgrXPCError.make("Install and defer requests accept opaque update identifiers only."))
            return
        }
        let policy = policyProvider()
        let now = Date()
        do {
            try store.mutate { catalog in
                for id in parsed {
                    guard let index = catalog.updates.firstIndex(where: { $0.id == id }) else {
                        throw PatchMgrXPCError.make("Unknown update identifier.")
                    }
                    guard let deferred = PolicyEngine.applyDeferral(to: catalog.updates[index], policy: policy, now: now) else {
                        throw PatchMgrXPCError.make("This update can no longer be deferred.")
                    }
                    catalog.updates[index] = deferred
                }
            }
            reply(encodeSnapshot(), nil)
        } catch {
            reply(nil, error as NSError)
        }
    }

    func installUpdates(_ ids: [String], reply: @escaping (Data?, NSError?) -> Void) {
        guard let parsed = UUIDList.parse(ids), !parsed.isEmpty else {
            reply(nil, PatchMgrXPCError.make("Install requests accept opaque update identifiers only."))
            return
        }
        let known = Set(store.snapshot().updates.map(\.id))
        guard parsed.allSatisfy({ known.contains($0) }) else {
            reply(nil, PatchMgrXPCError.make("Unknown update identifier."))
            return
        }
        do {
            try installer.install(ids: parsed)
            reply(encodeSnapshot(), nil)
        } catch {
            reply(nil, error as NSError)
        }
    }

    func installAll(reply: @escaping (Data?, NSError?) -> Void) {
        let policy = policyProvider()
        guard policy.allowInstallAll else {
            reply(nil, PatchMgrXPCError.make("Install All is disabled by policy."))
            return
        }
        let ids = store.snapshot().updates.map(\.id)
        installUpdates(ids.map(\.uuidString), reply: reply)
    }

    func fetchJobStatus(reply: @escaping (Data?, NSError?) -> Void) {
        do {
            reply(try PatchMgrJSON.encode(installer.currentJob()), nil)
        } catch {
            reply(nil, error as NSError)
        }
    }

    func registerClient() {
        logger.info("Client registered for catalog updates")
    }

    private func encodeSnapshot() -> Data? {
        let policy = policyProvider()
        let catalog = store.snapshot()
        let snapshot = CatalogSnapshot(
            updates: catalog.updates.map { PendingUpdateDTO(update: $0, maxDeferrals: policy.maxDeferrals) },
            inboxHealthy: catalog.inboxHealthy,
            lastError: catalog.lastError,
            allowInstallAll: policy.allowInstallAll,
            job: installer.currentJob()
        )
        return try? PatchMgrJSON.encode(snapshot)
    }
}

final class DaemonListenerDelegate: NSObject, NSXPCListenerDelegate {
    private let service: DaemonXPCService
    private let allowIdentifierOnly: Bool
    private let logger = Logger(subsystem: PatchMgrConstants.logSubsystem, category: "listener")

    init(service: DaemonXPCService, allowIdentifierOnly: Bool) {
        self.service = service
        self.allowIdentifierOnly = allowIdentifierOnly
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let consoleUID = ConsoleUser.currentUID()
        guard ClientGate.allows(effectiveUID: connection.effectiveUserIdentifier, consoleUID: consoleUID) else {
            logger.error("Rejected XPC client uid \(connection.effectiveUserIdentifier)")
            return false
        }

        let appRequirement = CodeSigning.appRequirement(allowIdentifierOnly: allowIdentifierOnly)
        let agentRequirement = CodeSigning.agentRequirement(allowIdentifierOnly: allowIdentifierOnly)
        connection.setCodeSigningRequirement("(\(appRequirement)) or (\(agentRequirement))")

        connection.exportedInterface = NSXPCInterface(with: PatchMgrDaemonXPC.self)
        connection.exportedObject = service
        connection.remoteObjectInterface = NSXPCInterface(with: PatchMgrClientXPC.self)
        connection.invalidationHandler = { [weak self] in
            self?.service.attach(client: nil)
        }
        connection.interruptionHandler = { [weak self] in
            self?.service.attach(client: nil)
        }
        connection.resume()
        if let client = connection.remoteObjectProxy as? PatchMgrClientXPC {
            service.attach(client: client)
        }
        return true
    }
}
