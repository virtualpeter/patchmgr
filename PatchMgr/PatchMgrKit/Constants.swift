import Foundation

public enum PatchMgrConstants {
    public static let appBundleIdentifier = "virtualpete.patchmgr"
    public static let kitBundleIdentifier = "virtualpete.patchmgr.kit"
    public static let daemonIdentifier = "virtualpete.patchmgr.daemon"
    public static let agentIdentifier = "virtualpete.patchmgr.agent"
    public static let machServiceName = "virtualpete.patchmgr.daemon.xpc"
    public static let preferencesDomain = "virtualpete.patchmgr"
    public static let supportDirectoryName = "PatchMgr"
    public static let defaultSupportRoot = "/Library/Application Support/PatchMgr"
    public static let managedPreferencesPath = "/Library/Managed Preferences/virtualpete.patchmgr.plist"
    public static let installerPath = "/usr/sbin/installer"
    public static let pkgutilPath = "/usr/sbin/pkgutil"
    public static let settlePeriodSeconds: TimeInterval = 30
    public static let logSubsystem = "virtualpete.patchmgr"
}

public enum PatchMgrPreferenceKey {
    public static let promptIntervalMinutes = "PromptIntervalMinutes"
    public static let quietHoursStart = "QuietHoursStart"
    public static let quietHoursEnd = "QuietHoursEnd"
    public static let deferralDurationsMinutes = "DeferralDurationsMinutes"
    public static let maxDeferrals = "MaxDeferrals"
    public static let deadlineHours = "DeadlineHours"
    public static let allowInstallAll = "AllowInstallAll"
}
