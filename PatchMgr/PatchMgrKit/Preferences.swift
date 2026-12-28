import Foundation

public enum ManagedPreferences {
    public static func load(consoleUser: String?) -> PatchPolicy {
        var policy = PatchPolicy.default
        if let consoleUser {
            policy = merge(policy, domainValues(user: consoleUser))
        }
        policy = merge(policy, computerLevelValues())
        return policy
    }

    private static func domainValues(user: String) -> [String: Any] {
        let keys = [
            PatchMgrPreferenceKey.promptIntervalMinutes,
            PatchMgrPreferenceKey.quietHoursStart,
            PatchMgrPreferenceKey.quietHoursEnd,
            PatchMgrPreferenceKey.deferralDurationsMinutes,
            PatchMgrPreferenceKey.maxDeferrals,
            PatchMgrPreferenceKey.deadlineHours,
            PatchMgrPreferenceKey.allowInstallAll
        ]
        var values: [String: Any] = [:]
        for key in keys {
            if let value = CFPreferencesCopyValue(
                key as CFString,
                PatchMgrConstants.preferencesDomain as CFString,
                user as CFString,
                kCFPreferencesAnyHost
            ) {
                values[key] = value
            }
        }
        return values
    }

    private static func computerLevelValues() -> [String: Any] {
        let url = URL(fileURLWithPath: PatchMgrConstants.managedPreferencesPath)
        guard let data = try? Data(contentsOf: url),
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = plist as? [String: Any] else {
            return [:]
        }
        return dict
    }

    public static func merge(_ policy: PatchPolicy, _ values: [String: Any]) -> PatchPolicy {
        var next = policy
        if let value = intValue(values[PatchMgrPreferenceKey.promptIntervalMinutes]) {
            next.promptIntervalMinutes = value
        }
        if let value = values[PatchMgrPreferenceKey.quietHoursStart] as? String {
            next.quietHoursStart = value
        }
        if let value = values[PatchMgrPreferenceKey.quietHoursEnd] as? String {
            next.quietHoursEnd = value
        }
        if let value = intArray(values[PatchMgrPreferenceKey.deferralDurationsMinutes]), !value.isEmpty {
            next.deferralDurationsMinutes = value
        }
        if let value = intValue(values[PatchMgrPreferenceKey.maxDeferrals]) {
            next.maxDeferrals = value
        }
        if let value = intValue(values[PatchMgrPreferenceKey.deadlineHours]) {
            next.deadlineHours = value
        }
        if let value = boolValue(values[PatchMgrPreferenceKey.allowInstallAll]) {
            next.allowInstallAll = value
        }
        return next
    }

    private static func intValue(_ raw: Any?) -> Int? {
        if let value = raw as? Int { return value }
        if let value = raw as? NSNumber { return value.intValue }
        if let value = raw as? String { return Int(value) }
        return nil
    }

    private static func boolValue(_ raw: Any?) -> Bool? {
        if let value = raw as? Bool { return value }
        if let value = raw as? NSNumber { return value.boolValue }
        return nil
    }

    private static func intArray(_ raw: Any?) -> [Int]? {
        if let values = raw as? [Int] { return values }
        if let values = raw as? [NSNumber] { return values.map(\.intValue) }
        return nil
    }
}
