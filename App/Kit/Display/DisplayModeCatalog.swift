import Foundation

/// A size a display can be set to, with the refresh rates it offers at that size.
public struct DisplayResolution: Hashable, Sendable, Identifiable {
    public var size: DisplaySize
    public var isHiDPI: Bool
    /// Whole hertz, highest first.
    public var refreshRates: [Int]
    /// In the system's own list.
    public var isListed: Bool

    public var id: String { "\(size.text)\(isHiDPI ? "@2x" : "")" }
    public var text: String { "\(size.width) x \(size.height)" + (isHiDPI ? " HiDPI" : "") }
}

/// Picking among a display's modes: the sizes to offer, and the mode for a size and refresh rate.
public enum DisplayModeCatalog {
    /// One entry per size and density, largest first; HiDPI before the low-resolution mode of the
    /// same size. `all` adds the modes the system's settings do not list.
    public static func resolutions(_ modes: [DisplayMode], all: Bool = false) -> [DisplayResolution] {
        var bySize: [String: DisplayResolution] = [:]
        for mode in modes where all || mode.isListed {
            let key = "\(mode.size.text)\(mode.isHiDPI)"
            var entry = bySize[key] ?? DisplayResolution(size: mode.size, isHiDPI: mode.isHiDPI, refreshRates: [], isListed: false)
            if !entry.refreshRates.contains(mode.hertz) { entry.refreshRates.append(mode.hertz) }
            entry.isListed = entry.isListed || mode.isListed
            bySize[key] = entry
        }
        return bySize.values.map { entry in
            var entry = entry
            entry.refreshRates.sort(by: >)
            return entry
        }
        .sorted { a, b in
            if a.size != b.size { return a.size > b.size }
            return a.isHiDPI && !b.isHiDPI
        }
    }

    /// The mode for a size. `hiDPI` nil takes HiDPI when the size has it; `hertz` nil keeps the
    /// current rate when the size has it, else takes the highest. Among equal choices the one with
    /// the most pixels (the sharpest) wins.
    public static func mode(in modes: [DisplayMode], size: DisplaySize, hiDPI: Bool? = nil, hertz: Int? = nil,
                            current: DisplayMode? = nil) -> DisplayMode? {
        var candidates = modes.filter { $0.size == size }
        guard !candidates.isEmpty else { return nil }
        let density = hiDPI ?? candidates.contains(where: \.isHiDPI)
        candidates = candidates.filter { $0.isHiDPI == density }
        guard !candidates.isEmpty else { return nil }
        if let hertz {
            candidates = candidates.filter { $0.hertz == hertz }
        } else if let current, candidates.contains(where: { $0.hertz == current.hertz }) {
            candidates = candidates.filter { $0.hertz == current.hertz }
        } else if let top = candidates.map(\.hertz).max() {
            candidates = candidates.filter { $0.hertz == top }
        }
        return candidates.max { a, b in
            if a.isListed != b.isListed { return !a.isListed }
            return a.pixelWidth * a.pixelHeight < b.pixelWidth * b.pixelHeight
        }
    }

    /// The same size and density at another refresh rate.
    public static func mode(in modes: [DisplayMode], like current: DisplayMode, hertz: Int) -> DisplayMode? {
        mode(in: modes, size: current.size, hiDPI: current.isHiDPI, hertz: hertz)
    }

    /// Refresh rates at the current size and density, highest first.
    public static func refreshRates(in modes: [DisplayMode], like current: DisplayMode) -> [Int] {
        Array(Set(modes.filter { $0.size == current.size && $0.isHiDPI == current.isHiDPI }.map(\.hertz))).sorted(by: >)
    }

    /// Marks the modes the short list shows: every HiDPI size and the panel's own size. The other
    /// low-resolution sizes go to "more sizes". A display without HiDPI modes shows them all.
    public static func listing(_ modes: [DisplayMode]) -> [DisplayMode] {
        guard modes.contains(where: \.isHiDPI) else { return modes.map { var mode = $0; mode.isListed = true; return mode } }
        let native = modes.filter { !$0.isHiDPI }.map(\.size).max()
        return modes.map { mode in
            var mode = mode
            mode.isListed = mode.isHiDPI || mode.size == native
            return mode
        }
    }

    /// Whether moving from one mode to another can leave the screen dark: the timing changes with
    /// the refresh rate, and a monitor may not show a rate it reports. Those changes are put back
    /// unless kept.
    public static func needsConfirmation(from old: DisplayMode?, to new: DisplayMode) -> Bool {
        guard let old else { return false }
        return old.hertz != new.hertz
    }
}
