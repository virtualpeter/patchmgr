import Foundation

public enum UpdatePhase: String, Codable, Sendable {
    case pending
    case installing
    case failed
}

public struct PendingUpdate: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var fileName: String
    public var title: String
    public var version: String
    public var byteSize: Int64
    public var sha256: String
    public var stagedAt: Date
    public var deferralCount: Int
    public var deferredUntil: Date?
    public var deadline: Date
    public var requiresRestart: Bool
    public var signatureSummary: String
    public var phase: UpdatePhase
    public var lastError: String?

    public init(
        id: UUID = UUID(),
        fileName: String,
        title: String,
        version: String,
        byteSize: Int64,
        sha256: String,
        stagedAt: Date,
        deferralCount: Int = 0,
        deferredUntil: Date? = nil,
        deadline: Date,
        requiresRestart: Bool = false,
        signatureSummary: String,
        phase: UpdatePhase = .pending,
        lastError: String? = nil
    ) {
        self.id = id
        self.fileName = fileName
        self.title = title
        self.version = version
        self.byteSize = byteSize
        self.sha256 = sha256
        self.stagedAt = stagedAt
        self.deferralCount = deferralCount
        self.deferredUntil = deferredUntil
        self.deadline = deadline
        self.requiresRestart = requiresRestart
        self.signatureSummary = signatureSummary
        self.phase = phase
        self.lastError = lastError
    }

    public var deferralsRemaining: Int {
        max(0, PatchPolicy.default.maxDeferrals - deferralCount)
    }
}

public struct Catalog: Codable, Sendable, Equatable {
    public var updates: [PendingUpdate]
    public var lastScanAt: Date?
    public var inboxHealthy: Bool
    public var lastError: String?

    public init(
        updates: [PendingUpdate] = [],
        lastScanAt: Date? = nil,
        inboxHealthy: Bool = true,
        lastError: String? = nil
    ) {
        self.updates = updates
        self.lastScanAt = lastScanAt
        self.inboxHealthy = inboxHealthy
        self.lastError = lastError
    }

    public func update(id: UUID) -> PendingUpdate? {
        updates.first { $0.id == id }
    }
}

public struct JobStatus: Codable, Sendable, Equatable {
    public var isRunning: Bool
    public var currentUpdateID: UUID?
    public var completedIDs: [UUID]
    public var failedIDs: [UUID]
    public var message: String
    public var logExcerpt: String

    public init(
        isRunning: Bool = false,
        currentUpdateID: UUID? = nil,
        completedIDs: [UUID] = [],
        failedIDs: [UUID] = [],
        message: String = "Idle",
        logExcerpt: String = ""
    ) {
        self.isRunning = isRunning
        self.currentUpdateID = currentUpdateID
        self.completedIDs = completedIDs
        self.failedIDs = failedIDs
        self.message = message
        self.logExcerpt = logExcerpt
    }
}

public struct PendingUpdateDTO: Codable, Sendable, Identifiable, Equatable {
    public var id: UUID
    public var title: String
    public var version: String
    public var byteSize: Int64
    public var stagedAt: Date
    public var deferralsRemaining: Int
    public var deadline: Date
    public var requiresRestart: Bool
    public var phase: UpdatePhase
    public var lastError: String?

    public init(update: PendingUpdate, maxDeferrals: Int) {
        self.id = update.id
        self.title = update.title
        self.version = update.version
        self.byteSize = update.byteSize
        self.stagedAt = update.stagedAt
        self.deferralsRemaining = max(0, maxDeferrals - update.deferralCount)
        self.deadline = update.deadline
        self.requiresRestart = update.requiresRestart
        self.phase = update.phase
        self.lastError = update.lastError
    }
}

public struct CatalogSnapshot: Codable, Sendable, Equatable {
    public var updates: [PendingUpdateDTO]
    public var inboxHealthy: Bool
    public var lastError: String?
    public var allowInstallAll: Bool
    public var job: JobStatus

    public init(
        updates: [PendingUpdateDTO],
        inboxHealthy: Bool,
        lastError: String?,
        allowInstallAll: Bool,
        job: JobStatus
    ) {
        self.updates = updates
        self.inboxHealthy = inboxHealthy
        self.lastError = lastError
        self.allowInstallAll = allowInstallAll
        self.job = job
    }
}

public enum PatchMgrJSON {
    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        try encoder.encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try decoder.decode(type, from: data)
    }
}
