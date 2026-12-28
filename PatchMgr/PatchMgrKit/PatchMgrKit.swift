import Foundation

public enum PatchMgrKit {
    public static var version: String {
        Bundle(for: BundleToken.self).infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
    }
}

private final class BundleToken {}
