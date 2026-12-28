import CryptoKit
import Darwin
import Foundation

public enum PathGuardError: Error, Equatable, LocalizedError {
    case rootMissing
    case notDirectory(String)
    case unexpectedOwner(path: String, expected: uid_t, actual: uid_t)
    case groupOrOtherWritable(String)
    case invalidName(String)
    case notRegularFile(String)
    case symbolicLink(String)
    case hardLinked(String)
    case openFailed(String)
    case copyFailed(String)
    case hashMismatch

    public var errorDescription: String? {
        switch self {
        case .rootMissing:
            return "Support directory is missing."
        case .notDirectory(let path):
            return "\(path) is not a directory."
        case .unexpectedOwner(let path, let expected, let actual):
            return "\(path) owner \(actual) does not match expected \(expected)."
        case .groupOrOtherWritable(let path):
            return "\(path) is writable by group or other."
        case .invalidName(let name):
            return "Rejected file name \(name)."
        case .notRegularFile(let path):
            return "\(path) is not a regular file."
        case .symbolicLink(let path):
            return "\(path) is a symbolic link."
        case .hardLinked(let path):
            return "\(path) has extra hard links."
        case .openFailed(let path):
            return "Could not open \(path)."
        case .copyFailed(let path):
            return "Could not copy \(path)."
        case .hashMismatch:
            return "Staged package hash does not match the catalog."
        }
    }
}

public enum PathGuard {
    public static func isSafePackageFileName(_ name: String) -> Bool {
        guard !name.isEmpty, name != ".", name != ".." else { return false }
        guard !name.contains("/"), !name.contains("\0") else { return false }
        guard name.lowercased().hasSuffix(".pkg") else { return false }
        guard name == URL(fileURLWithPath: name).lastPathComponent else { return false }
        return true
    }

    public static func validateSupportLayout(
        paths: PatchMgrPaths,
        expectedOwner: uid_t,
        requireRootOnlyWrites: Bool
    ) throws {
        for directory in paths.allDirectories {
            try validateDirectory(directory, expectedOwner: expectedOwner, requireRootOnlyWrites: requireRootOnlyWrites)
        }
    }

    public static func validateDirectory(
        _ url: URL,
        expectedOwner: uid_t,
        requireRootOnlyWrites: Bool
    ) throws {
        var info = stat()
        let path = url.path
        guard lstat(path, &info) == 0 else { throw PathGuardError.rootMissing }
        if (info.st_mode & S_IFMT) == S_IFLNK { throw PathGuardError.symbolicLink(path) }
        guard (info.st_mode & S_IFMT) == S_IFDIR else { throw PathGuardError.notDirectory(path) }
        if requireRootOnlyWrites {
            if info.st_uid != expectedOwner {
                throw PathGuardError.unexpectedOwner(path: path, expected: expectedOwner, actual: info.st_uid)
            }
            if (info.st_mode & (S_IWGRP | S_IWOTH)) != 0 {
                throw PathGuardError.groupOrOtherWritable(path)
            }
        }
    }

    public static func inspectInboxItem(
        directory: URL,
        name: String
    ) throws -> URL {
        guard isSafePackageFileName(name) else { throw PathGuardError.invalidName(name) }
        let url = directory.appendingPathComponent(name, isDirectory: false)
        var info = stat()
        guard lstat(url.path, &info) == 0 else { throw PathGuardError.openFailed(url.path) }
        if (info.st_mode & S_IFMT) == S_IFLNK { throw PathGuardError.symbolicLink(url.path) }
        guard (info.st_mode & S_IFMT) == S_IFREG else { throw PathGuardError.notRegularFile(url.path) }
        if info.st_nlink != 1 { throw PathGuardError.hardLinked(url.path) }
        return url
    }

    public static func copyRegularFileNoFollow(from source: URL, to destination: URL) throws {
        let sourceFD = open(source.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard sourceFD >= 0 else { throw PathGuardError.openFailed(source.path) }
        defer { close(sourceFD) }

        var info = stat()
        guard fstat(sourceFD, &info) == 0 else { throw PathGuardError.openFailed(source.path) }
        guard (info.st_mode & S_IFMT) == S_IFREG else { throw PathGuardError.notRegularFile(source.path) }

        let destFD = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, S_IRUSR | S_IWUSR | S_IRGRP | S_IROTH)
        guard destFD >= 0 else { throw PathGuardError.copyFailed(destination.path) }
        defer { close(destFD) }

        let bufferSize = 1024 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }

        while true {
            let readCount = read(sourceFD, buffer, bufferSize)
            if readCount == 0 { break }
            if readCount < 0 { throw PathGuardError.copyFailed(source.path) }
            var written = 0
            while written < readCount {
                let writeCount = write(destFD, buffer.advanced(by: written), readCount - written)
                if writeCount <= 0 { throw PathGuardError.copyFailed(destination.path) }
                written += writeCount
            }
        }
        if fsync(destFD) != 0 { throw PathGuardError.copyFailed(destination.path) }
    }

    public static func sha256Hex(ofFile url: URL) throws -> String {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw PathGuardError.openFailed(url.path) }
        defer { close(fd) }

        var hasher = SHA256()
        let bufferSize = 1024 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        defer { buffer.deallocate() }

        while true {
            let readCount = read(fd, buffer, bufferSize)
            if readCount == 0 { break }
            if readCount < 0 { throw PathGuardError.openFailed(url.path) }
            hasher.update(bufferPointer: UnsafeRawBufferPointer(start: buffer, count: readCount))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func ensureHash(_ expected: String, ofFile url: URL) throws {
        let actual = try sha256Hex(ofFile: url)
        if actual != expected { throw PathGuardError.hashMismatch }
    }
}
