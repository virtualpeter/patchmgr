import Foundation

public final class DaemonClient: NSObject, PatchMgrClientXPC, @unchecked Sendable {
    private let allowIdentifierOnly: Bool
    private var connection: NSXPCConnection?
    public var onCatalogChange: (() -> Void)?
    public var onJobUpdate: ((JobStatus) -> Void)?

    public init(allowIdentifierOnly: Bool) {
        self.allowIdentifierOnly = allowIdentifierOnly
    }

    public func connect() throws {
        disconnect()
        let connection = NSXPCConnection(machServiceName: PatchMgrConstants.machServiceName, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: PatchMgrDaemonXPC.self)
        connection.exportedInterface = NSXPCInterface(with: PatchMgrClientXPC.self)
        connection.exportedObject = self
        connection.setCodeSigningRequirement(CodeSigning.daemonRequirement(allowIdentifierOnly: allowIdentifierOnly))
        connection.resume()
        self.connection = connection
        proxy()?.registerClient()
    }

    public func disconnect() {
        connection?.invalidate()
        connection = nil
    }

    public func fetchSnapshot() async throws -> CatalogSnapshot {
        try await withCheckedThrowingContinuation { continuation in
            guard let proxy = proxy(errorHandler: { continuation.resume(throwing: $0) }) else {
                continuation.resume(throwing: PatchMgrXPCError.make("The update service is unavailable."))
                return
            }
            proxy.fetchSnapshot { data, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let data else {
                    continuation.resume(throwing: PatchMgrXPCError.make("The update service returned no catalog."))
                    return
                }
                do {
                    continuation.resume(returning: try PatchMgrJSON.decode(CatalogSnapshot.self, from: data))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    public func deferUpdates(_ ids: [UUID]) async throws -> CatalogSnapshot {
        try await invoke { proxy, reply in
            proxy.deferUpdates(ids.map(\.uuidString), reply: reply)
        }
    }

    public func installUpdates(_ ids: [UUID]) async throws -> CatalogSnapshot {
        try await invoke { proxy, reply in
            proxy.installUpdates(ids.map(\.uuidString), reply: reply)
        }
    }

    public func installAll() async throws -> CatalogSnapshot {
        try await invoke { proxy, reply in
            proxy.installAll(reply: reply)
        }
    }

    public func catalogDidChange() {
        onCatalogChange?()
    }

    public func jobDidUpdate(_ payload: Data) {
        if let status = try? PatchMgrJSON.decode(JobStatus.self, from: payload) {
            onJobUpdate?(status)
        }
    }

    private func invoke(
        _ body: @escaping (PatchMgrDaemonXPC, @escaping (Data?, NSError?) -> Void) -> Void
    ) async throws -> CatalogSnapshot {
        try await withCheckedThrowingContinuation { continuation in
            guard let proxy = proxy(errorHandler: { continuation.resume(throwing: $0) }) else {
                continuation.resume(throwing: PatchMgrXPCError.make("The update service is unavailable."))
                return
            }
            body(proxy) { data, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let data else {
                    continuation.resume(throwing: PatchMgrXPCError.make("The update service returned no catalog."))
                    return
                }
                do {
                    continuation.resume(returning: try PatchMgrJSON.decode(CatalogSnapshot.self, from: data))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func proxy(errorHandler: ((Error) -> Void)? = nil) -> PatchMgrDaemonXPC? {
        connection?.remoteObjectProxyWithErrorHandler { error in
            errorHandler?(error)
        } as? PatchMgrDaemonXPC
    }
}
