import Foundation
import PatchMgrKit
import SystemConfiguration
import os

final class DaemonRuntime: @unchecked Sendable {
    private let logger = Logger(subsystem: PatchMgrConstants.logSubsystem, category: "daemon")
    private let paths: PatchMgrPaths
    private let store: CatalogStore
    private let stager: PackageStager
    private let installer: InstallCoordinator
    private let service: DaemonXPCService
    private let listener: NSXPCListener
    private let watcher: InboxWatcher
    private var timer: DispatchSourceTimer?
    private var lastPromptAt: Date?
    private let allowIdentifierOnly: Bool

    init() {
        #if DEBUG
        allowIdentifierOnly = true
        #else
        allowIdentifierOnly = false
        #endif

        let production = geteuid() == 0
        paths = production ? .production : PatchMgrPaths(
            root: FileManager.default.temporaryDirectory.appendingPathComponent("PatchMgr-dev", isDirectory: true)
        )
        store = CatalogStore(paths: paths)
        stager = PackageStager(
            paths: paths,
            store: store,
            expectedOwner: production ? 0 : geteuid(),
            requireRootOnlyWrites: production
        )
        installer = InstallCoordinator(paths: paths, store: store, stager: stager)
        service = DaemonXPCService(store: store, installer: installer, policyProvider: {
            ManagedPreferences.load(consoleUser: Self.consoleUserName())
        })
        listener = NSXPCListener(machServiceName: PatchMgrConstants.machServiceName)
        watcher = InboxWatcher(url: paths.inbox)
        installer.onJobUpdate = { [weak self] status in
            self?.service.notifyJob(status)
        }
    }

    func start() {
        do {
            try stager.prepareDirectories()
        } catch {
            logger.error("Could not prepare support directories: \(error.localizedDescription, privacy: .public)")
        }

        let delegate = DaemonListenerDelegate(service: service, allowIdentifierOnly: allowIdentifierOnly)
        listener.delegate = delegate
        // Keep the delegate alive for the process lifetime.
        objc_setAssociatedObject(listener, "delegate", delegate, .OBJC_ASSOCIATION_RETAIN)
        listener.resume()

        watcher.onChange = { [weak self] in
            self?.scan(reason: "inbox-change")
        }
        watcher.start()
        scan(reason: "startup")
        startTimer()
        logger.info("PatchMgr daemon started")
        RunLoop.main.run()
    }

    private func startTimer() {
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 15, repeating: 60)
        timer.setEventHandler { [weak self] in
            self?.scan(reason: "timer")
            self?.enforceDeadlines()
            self?.maybePrompt()
        }
        timer.resume()
        self.timer = timer
    }

    private func scan(reason: String) {
        let policy = ManagedPreferences.load(consoleUser: Self.consoleUserName())
        _ = stager.scan(policy: policy)
        logger.info("Scan complete (\(reason, privacy: .public))")
        service.notifyCatalogChanged()
    }

    private func enforceDeadlines() {
        let policy = ManagedPreferences.load(consoleUser: Self.consoleUserName())
        let due = PolicyEngine.updatesDueForForcedInstall(store.snapshot().updates, policy: policy, now: Date())
        guard !due.isEmpty else { return }
        logger.info("Deadline reached for \(due.count) updates")
        try? installer.install(ids: due.map(\.id))
    }

    private func maybePrompt() {
        let policy = ManagedPreferences.load(consoleUser: Self.consoleUserName())
        let catalog = store.snapshot()
        let now = Date()
        guard catalog.updates.contains(where: { now.timeIntervalSince($0.stagedAt) >= PatchMgrConstants.settlePeriodSeconds }) else {
            return
        }
        if policy.shouldPrompt(updates: catalog.updates, now: now, lastPromptAt: lastPromptAt) {
            lastPromptAt = now
            service.notifyCatalogChanged()
        }
    }

    private static func consoleUserName() -> String? {
        var uid: uid_t = 0
        guard let name = SCDynamicStoreCopyConsoleUser(nil, &uid, nil) as String?, uid != 0 else {
            return nil
        }
        return name
    }
}

let runtime = DaemonRuntime()
runtime.start()
