import Foundation

public struct PatchPolicy: Codable, Sendable, Equatable {
    public var promptIntervalMinutes: Int
    public var quietHoursStart: String?
    public var quietHoursEnd: String?
    public var deferralDurationsMinutes: [Int]
    public var maxDeferrals: Int
    public var deadlineHours: Int
    public var allowInstallAll: Bool

    public init(
        promptIntervalMinutes: Int = 240,
        quietHoursStart: String? = nil,
        quietHoursEnd: String? = nil,
        deferralDurationsMinutes: [Int] = [60, 240, 1440],
        maxDeferrals: Int = 3,
        deadlineHours: Int = 72,
        allowInstallAll: Bool = true
    ) {
        self.promptIntervalMinutes = promptIntervalMinutes
        self.quietHoursStart = quietHoursStart
        self.quietHoursEnd = quietHoursEnd
        self.deferralDurationsMinutes = deferralDurationsMinutes
        self.maxDeferrals = maxDeferrals
        self.deadlineHours = deadlineHours
        self.allowInstallAll = allowInstallAll
    }

    public static let `default` = PatchPolicy()

    public func deadline(from stagedAt: Date) -> Date {
        stagedAt.addingTimeInterval(TimeInterval(deadlineHours * 3600))
    }

    public func nextDeferralDuration(afterDeferralCount count: Int) -> TimeInterval? {
        guard count < maxDeferrals else { return nil }
        let index = min(count, max(0, deferralDurationsMinutes.count - 1))
        guard deferralDurationsMinutes.indices.contains(index) else { return nil }
        return TimeInterval(deferralDurationsMinutes[index] * 60)
    }

    public func isPastDeadline(_ update: PendingUpdate, now: Date) -> Bool {
        now >= update.deadline || update.deferralCount >= maxDeferrals
    }

    public func isDeferred(_ update: PendingUpdate, now: Date) -> Bool {
        if let deferredUntil = update.deferredUntil, deferredUntil > now {
            return true
        }
        return false
    }

    public func isInQuietHours(now: Date, calendar: Calendar = .current) -> Bool {
        guard let start = minutes(from: quietHoursStart), let end = minutes(from: quietHoursEnd) else {
            return false
        }
        let current = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        if start == end { return false }
        if start < end {
            return current >= start && current < end
        }
        return current >= start || current < end
    }

    public func shouldPrompt(
        updates: [PendingUpdate],
        now: Date,
        lastPromptAt: Date?,
        calendar: Calendar = .current
    ) -> Bool {
        let actionable = updates.filter { $0.phase != .installing }
        guard !actionable.isEmpty else { return false }
        if actionable.contains(where: { isPastDeadline($0, now: now) }) {
            return false
        }
        let visible = actionable.filter { !isDeferred($0, now: now) }
        guard !visible.isEmpty else { return false }
        if isInQuietHours(now: now, calendar: calendar) {
            let deadlineSoon = visible.contains { $0.deadline.timeIntervalSince(now) <= TimeInterval(promptIntervalMinutes * 60) }
            if !deadlineSoon { return false }
        }
        if let lastPromptAt {
            return now.timeIntervalSince(lastPromptAt) >= TimeInterval(promptIntervalMinutes * 60)
        }
        return true
    }

    private func minutes(from value: String?) -> Int? {
        guard let value else { return nil }
        let parts = value.split(separator: ":")
        guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return hour * 60 + minute
    }
}

public enum PolicyEngine {
    public static func applyDeferral(
        to update: PendingUpdate,
        policy: PatchPolicy,
        now: Date
    ) -> PendingUpdate? {
        guard update.phase != .installing else { return nil }
        guard let duration = policy.nextDeferralDuration(afterDeferralCount: update.deferralCount) else {
            return nil
        }
        var next = update
        next.deferralCount += 1
        next.deferredUntil = now.addingTimeInterval(duration)
        return next
    }

    public static func updatesDueForForcedInstall(
        _ updates: [PendingUpdate],
        policy: PatchPolicy,
        now: Date
    ) -> [PendingUpdate] {
        updates.filter { $0.phase != .installing && policy.isPastDeadline($0, now: now) }
    }
}
