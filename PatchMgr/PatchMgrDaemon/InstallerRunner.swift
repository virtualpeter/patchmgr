import Darwin
import Foundation
import PatchMgrKit
import os

protocol PackageInstalling: Sendable {
    func install(packageAt url: URL) throws -> (status: Int32, log: String)
}

struct SystemInstaller: PackageInstalling {
    func install(packageAt url: URL) throws -> (status: Int32, log: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: PatchMgrConstants.installerPath)
        process.arguments = ["-pkg", url.path, "-target", "/", "-verboseR"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let log = String(data: data, encoding: .utf8) ?? ""
        return (process.terminationStatus, String(log.suffix(4000)))
    }
}

final class InstallCoordinator: @unchecked Sendable {
    private let paths: PatchMgrPaths
    private let store: CatalogStore
    private let stager: PackageStager
    private let installer: PackageInstalling
    private let logger = Logger(subsystem: PatchMgrConstants.logSubsystem, category: "installer")
    private let queue = DispatchQueue(label: "virtualpete.patchmgr.install")
    private var job = JobStatus()
    var onJobUpdate: ((JobStatus) -> Void)?

    init(paths: PatchMgrPaths, store: CatalogStore, stager: PackageStager, installer: PackageInstalling = SystemInstaller()) {
        self.paths = paths
        self.store = store
        self.stager = stager
        self.installer = installer
    }

    func currentJob() -> JobStatus {
        queue.sync { job }
    }

    func install(ids: [UUID]) throws {
        let lockFD = try acquireLock()
        do {
            try queue.sync {
                if job.isRunning {
                    throw PatchMgrXPCError.make("An install is already running.", code: 10)
                }
                job = JobStatus(isRunning: true, message: "Starting installs")
            }
        } catch {
            releaseLock(lockFD)
            throw error
        }
        onJobUpdate?(currentJob())

        queue.async { [weak self] in
            self?.run(ids: ids)
            self?.releaseLock(lockFD)
        }
    }

    private func acquireLock() throws -> Int32 {
        try FileManager.default.createDirectory(at: paths.state, withIntermediateDirectories: true)
        let fd = open(paths.lockFile.path, O_CREAT | O_RDWR | O_CLOEXEC, S_IRUSR | S_IWUSR | S_IRGRP | S_IROTH)
        guard fd >= 0 else {
            throw PatchMgrXPCError.make("Could not open the install lock.")
        }
        if flock(fd, LOCK_EX | LOCK_NB) != 0 {
            close(fd)
            throw PatchMgrXPCError.make("An install is already running.", code: 10)
        }
        return fd
    }

    private func releaseLock(_ fd: Int32) {
        flock(fd, LOCK_UN)
        close(fd)
    }

    private func run(ids: [UUID]) {
        var completed: [UUID] = []
        var failed: [UUID] = []
        var excerpt = ""

        for id in ids {
            guard var update = store.snapshot().update(id: id) else {
                failed.append(id)
                continue
            }
            update.phase = .installing
            try? store.mutate { catalog in
                if let index = catalog.updates.firstIndex(where: { $0.id == id }) {
                    catalog.updates[index] = update
                }
            }
            queue.sync {
                job.currentUpdateID = id
                job.message = "Installing \(update.title)"
            }
            onJobUpdate?(currentJob())

            let staged = stager.stagedURL(for: update)
            do {
                try PathGuard.ensureHash(update.sha256, ofFile: staged)
                let result = try installer.install(packageAt: staged)
                excerpt = result.log
                if result.status == 0 {
                    completed.append(id)
                    try store.mutate { catalog in
                        catalog.updates.removeAll { $0.id == id }
                    }
                    try? FileManager.default.removeItem(at: staged)
                    logger.info("Installed \(update.title, privacy: .public)")
                } else {
                    failed.append(id)
                    try store.mutate { catalog in
                        if let index = catalog.updates.firstIndex(where: { $0.id == id }) {
                            catalog.updates[index].phase = .failed
                            catalog.updates[index].lastError = "installer exited \(result.status)"
                        }
                    }
                    logger.error("Install failed for \(update.title, privacy: .public) status=\(result.status)")
                }
            } catch {
                failed.append(id)
                excerpt = error.localizedDescription
                try? store.mutate { catalog in
                    if let index = catalog.updates.firstIndex(where: { $0.id == id }) {
                        catalog.updates[index].phase = .failed
                        catalog.updates[index].lastError = error.localizedDescription
                    }
                }
                logger.error("Install aborted for \(update.title, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }

        queue.sync {
            job = JobStatus(
                isRunning: false,
                currentUpdateID: nil,
                completedIDs: completed,
                failedIDs: failed,
                message: failed.isEmpty ? "Installs finished" : "Some installs failed",
                logExcerpt: excerpt
            )
        }
        onJobUpdate?(currentJob())
    }
}
