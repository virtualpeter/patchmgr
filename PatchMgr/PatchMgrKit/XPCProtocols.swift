import Foundation

@objc public protocol PatchMgrDaemonXPC {
    func fetchSnapshot(reply: @escaping (Data?, NSError?) -> Void)
    func deferUpdates(_ ids: [String], reply: @escaping (Data?, NSError?) -> Void)
    func installUpdates(_ ids: [String], reply: @escaping (Data?, NSError?) -> Void)
    func installAll(reply: @escaping (Data?, NSError?) -> Void)
    func fetchJobStatus(reply: @escaping (Data?, NSError?) -> Void)
    func registerClient()
}

@objc public protocol PatchMgrClientXPC {
    func catalogDidChange()
    func jobDidUpdate(_ payload: Data)
}

public enum PatchMgrXPCError {
    public static let domain = "virtualpete.patchmgr.xpc"

    public static func make(_ message: String, code: Int = 1) -> NSError {
        NSError(domain: domain, code: code, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

public enum UUIDList {
    public static func parse(_ ids: [String]) -> [UUID]? {
        var parsed: [UUID] = []
        parsed.reserveCapacity(ids.count)
        for raw in ids {
            guard let id = UUID(uuidString: raw) else { return nil }
            parsed.append(id)
        }
        return parsed
    }
}
