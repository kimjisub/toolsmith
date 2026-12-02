import Foundation

/// The settings another program of the same user could change in the settings file to its advantage
/// while the app is closed: which apps' copies are never recorded, and where captures are saved. The
/// app keeps the values it last saved somewhere that program cannot write (the keychain) and compares
/// them with the file when it starts.
public struct GuardedSettings: Codable, Equatable, Sendable {
    public var clipIgnoredApps: [String]
    /// nil is the Desktop.
    public var captureFolder: String?

    public init(_ settings: Settings) {
        clipIgnoredApps = settings.clipIgnoredApps
        captureFolder = Self.folder(settings.captureFolder)
    }

    /// What changed in `settings` that the user should hear about.
    public struct Changes: Equatable, Sendable {
        /// Apps that were excluded and no longer are. Apps added to the list are not reported.
        public var removedIgnoredApps: [String]
        public var captureFolder: FolderChange?

        public var isEmpty: Bool { removedIgnoredApps.isEmpty && captureFolder == nil }
    }

    public struct FolderChange: Equatable, Sendable {
        /// nil is the Desktop.
        public var from: String?
        public var to: String?
    }

    public func changes(in settings: Settings) -> Changes {
        let current = Set(settings.clipIgnoredApps)
        let folder = Self.folder(settings.captureFolder)
        return Changes(removedIgnoredApps: clipIgnoredApps.filter { !current.contains($0) },
                       captureFolder: folder == captureFolder ? nil : FolderChange(from: captureFolder, to: folder))
    }

    /// Puts back the excluded apps that were removed and the capture folder. Apps added to the list stay.
    public func restore(into settings: inout Settings) {
        let current = Set(settings.clipIgnoredApps)
        settings.clipIgnoredApps += clipIgnoredApps.filter { !current.contains($0) }
        settings.captureFolder = captureFolder
    }

    /// An empty path saves to the Desktop too (`CaptureCoordinator.folder`).
    private static func folder(_ path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        return path
    }
}
