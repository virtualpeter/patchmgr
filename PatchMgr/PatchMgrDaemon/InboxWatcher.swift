import Foundation

final class InboxWatcher {
    private let url: URL
    private let queue = DispatchQueue(label: "virtualpete.patchmgr.inbox")
    private var source: DispatchSourceFileSystemObject?
    private var descriptor: CInt = -1
    var onChange: (() -> Void)?

    init(url: URL) {
        self.url = url
    }

    func start() {
        stop()
        descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .extend, .attrib, .rename, .delete, .link],
            queue: queue
        )
        source.setEventHandler { [weak self] in
            self?.onChange?()
        }
        source.setCancelHandler { [weak self] in
            if let descriptor = self?.descriptor, descriptor >= 0 {
                close(descriptor)
            }
            self?.descriptor = -1
        }
        self.source = source
        source.resume()
    }

    func stop() {
        source?.cancel()
        source = nil
    }
}
