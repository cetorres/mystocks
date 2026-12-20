import Foundation

/// Calls `onChange` when the data file is edited by another app (TextEdit, VS Code, vim...).
/// Watches the folder for atomic saves and the file itself for in-place writes.
final class FileChangeMonitor {
    private let fileURL: URL
    private let onChange: () -> Void
    private var folderSource: DispatchSourceFileSystemObject?
    private var fileSource: DispatchSourceFileSystemObject?

    init(fileURL: URL, onChange: @escaping () -> Void) {
        self.fileURL = fileURL
        self.onChange = onChange
        folderSource = Self.makeSource(path: fileURL.deletingLastPathComponent().path, mask: .write) { [weak self] in
            self?.handleEvent()
        }
        armFileSource()
    }

    deinit {
        folderSource?.cancel()
        fileSource?.cancel()
    }

    private func armFileSource() {
        fileSource?.cancel()
        fileSource = Self.makeSource(path: fileURL.path, mask: [.write, .extend, .delete, .rename]) { [weak self] in
            self?.handleEvent()
        }
    }

    private func handleEvent() {
        armFileSource() // the file may have been replaced, so watch the new one
        onChange()
    }

    private static func makeSource(path: String, mask: DispatchSource.FileSystemEvent, handler: @escaping () -> Void) -> DispatchSourceFileSystemObject? {
        let descriptor = open(path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: mask, queue: .main)
        source.setEventHandler(handler: handler)
        source.setCancelHandler { close(descriptor) }
        source.resume()
        return source
    }
}
