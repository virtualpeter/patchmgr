import Foundation
import Security
import SystemConfiguration

public enum CodeSigning {
    public static func requirement(
        identifier: String,
        teamID: String?,
        allowIdentifierOnly: Bool
    ) -> String {
        if let teamID, !teamID.isEmpty, teamID != "TEAMID" {
            return "identifier \"\(identifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\""
        }
        if allowIdentifierOnly {
            return "identifier \"\(identifier)\""
        }
        return "identifier \"\(identifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"MISSINGTEAM\""
    }

    public static func currentTeamID() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else {
            return nil
        }
        return dict[kSecCodeInfoTeamIdentifier as String] as? String
    }

    public static func daemonRequirement(allowIdentifierOnly: Bool) -> String {
        requirement(
            identifier: PatchMgrConstants.daemonIdentifier,
            teamID: currentTeamID(),
            allowIdentifierOnly: allowIdentifierOnly
        )
    }

    public static func appRequirement(allowIdentifierOnly: Bool) -> String {
        requirement(
            identifier: PatchMgrConstants.appBundleIdentifier,
            teamID: currentTeamID(),
            allowIdentifierOnly: allowIdentifierOnly
        )
    }

    public static func agentRequirement(allowIdentifierOnly: Bool) -> String {
        requirement(
            identifier: PatchMgrConstants.agentIdentifier,
            teamID: currentTeamID(),
            allowIdentifierOnly: allowIdentifierOnly
        )
    }
}

public enum ConsoleUser {
    public static func currentUID() -> uid_t? {
        var uid: uid_t = 0
        guard let name = SCDynamicStoreCopyConsoleUser(nil, &uid, nil) as String? else {
            return nil
        }
        if name.isEmpty || name == "loginwindow" { return nil }
        if uid == 0 { return nil }
        return uid
    }
}

public enum ClientGate {
    public static func allows(effectiveUID: uid_t, consoleUID: uid_t?) -> Bool {
        guard let consoleUID else { return false }
        return effectiveUID == consoleUID
    }
}
