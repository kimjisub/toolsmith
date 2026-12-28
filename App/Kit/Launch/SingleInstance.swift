import Foundation

/// A lock only one running copy of the app can hold. A second copy would add its own items to the
/// menu bar, take the shortcuts and write the same files. The system lets go of the lock when the
/// process ends, however it ends.
public final class SingleInstance {
    /// -1 when the lock file could not be opened: better to run unguarded than not at all.
    private let descriptor: Int32

    /// nil while another copy holds the lock. Asks again for `patience` seconds, since the copy
    /// before may still be on its way out (the app reopening itself).
    public init?(lockFile: URL, patience: Double = 0) {
        try? FileManager.default.createDirectory(at: lockFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        // Closed in child processes, or one that outlives the app would keep the lock.
        descriptor = open(lockFile.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return }
        let deadline = Date().addingTimeInterval(patience)
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK || errno == EINTR else { return }
            guard Date() < deadline else {
                close(descriptor)
                return nil
            }
            usleep(100_000)
        }
    }

    deinit { if descriptor >= 0 { close(descriptor) } }
}
