import CoreGraphics
import Foundation
import IOKit
import ToolsmithKit

/// Monitor settings over DDC/CI on Apple silicon. Each external port has a `DCPAVServiceProxy`; its
/// parent is named after the port ("dispext0:dcpav-service-epic:0"), as is the framebuffer's parent
/// ("dispext0@…"), whose attributes carry the monitor's vendor, model and serial number. That pairs
/// a proxy with a CoreGraphics display. I2C is slow (tens of milliseconds a message), so every
/// exchange runs on one serial queue, off the main thread.
final class DDCService: @unchecked Sendable {
    private typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias Transfer = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    private struct Calls {
        let create: Create
        let read: Transfer
        let write: Transfer
    }

    private static let calls: Calls? = {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let create = dlsym(handle, "IOAVServiceCreateWithService"), let read = dlsym(handle, "IOAVServiceReadI2C"),
              let write = dlsym(handle, "IOAVServiceWriteI2C") else { return nil }
        return Calls(create: unsafeBitCast(create, to: Create.self), read: unsafeBitCast(read, to: Transfer.self), write: unsafeBitCast(write, to: Transfer.self))
    }()

    private let queue = DispatchQueue(label: "toolsmith.display.ddc", qos: .userInitiated)
    /// Display key -> its service. Touched on `queue` only.
    private var services: [String: CFTypeRef] = [:]

    /// Finds the services again (after a monitor is plugged in or out).
    func reload() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.services = Self.findServices()
                continuation.resume()
            }
        }
    }

    func read(_ feature: DDC.Feature, key: String) async -> (current: Int, maximum: Int)? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.exchange(feature, key: key)) }
        }
    }

    @discardableResult
    func write(_ feature: DDC.Feature, value: Int, key: String) async -> Bool {
        await withCheckedContinuation { continuation in
            queue.async {
                guard let calls = Self.calls, let service = self.services[key] else { return continuation.resume(returning: false) }
                var bytes = DDC.setRequest(feature, value: value)
                let result = bytes.withUnsafeMutableBytes { calls.write(service, DDC.address, DDC.hostOffset, $0.baseAddress!, UInt32($0.count)) }
                // A monitor ignores what comes too soon after a write.
                usleep(50_000)
                continuation.resume(returning: result == kIOReturnSuccess)
            }
        }
    }

    // MARK: On the queue

    private func exchange(_ feature: DDC.Feature, key: String) -> (current: Int, maximum: Int)? {
        guard let calls = Self.calls, let service = services[key] else { return nil }
        for _ in 0..<3 {
            var request = DDC.getRequest(feature)
            let sent = request.withUnsafeMutableBytes { calls.write(service, DDC.address, DDC.hostOffset, $0.baseAddress!, UInt32($0.count)) }
            usleep(40_000)
            var reply = [UInt8](repeating: 0, count: DDC.replyLength)
            let received = reply.withUnsafeMutableBytes { calls.read(service, DDC.address, DDC.hostOffset, $0.baseAddress!, UInt32($0.count)) }
            if sent == kIOReturnSuccess, received == kIOReturnSuccess, let value = DDC.parseReply(reply, for: feature) { return value }
            usleep(30_000)
        }
        return nil
    }

    private static func findServices() -> [String: CFTypeRef] {
        guard let calls else { return [:] }
        var proxiesByPort: [String: io_service_t] = [:]
        forEach("DCPAVServiceProxy") { proxy in
            guard string(proxy, "Location") == "External", let port = parentName(proxy)?.split(separator: ":").first else { return false }
            proxiesByPort[String(port)] = proxy
            return true
        }
        var found: [String: CFTypeRef] = [:]
        forEach("IOMobileFramebufferShim") { framebuffer in
            guard let attributes = property(framebuffer, "DisplayAttributes") as? [String: Any],
                  let product = attributes["ProductAttributes"] as? [String: Any],
                  let vendor = (product["LegacyManufacturerID"] as? NSNumber)?.uint32Value,
                  let model = (product["ProductID"] as? NSNumber)?.uint32Value,
                  let port = parentName(framebuffer)?.split(separator: "@").first, let proxy = proxiesByPort[String(port)],
                  let service = calls.create(kCFAllocatorDefault, proxy)?.takeRetainedValue() else { return false }
            let serial = (product["SerialNumber"] as? NSNumber)?.uint32Value ?? 0
            found[DisplayInfo.key(vendor: vendor, model: model, serial: serial)] = service
            return false
        }
        proxiesByPort.values.forEach { IOObjectRelease($0) }
        return found
    }

    /// Calls `body` for every service of a class; `body` returns true to keep the object (it then releases it).
    private static func forEach(_ className: String, _ body: (io_service_t) -> Bool) {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(className), &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            if !body(entry) { IOObjectRelease(entry) }
        }
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    private static func string(_ entry: io_registry_entry_t, _ key: String) -> String? { property(entry, key) as? String }

    private static func parentName(_ entry: io_registry_entry_t) -> String? {
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(parent) }
        var name = [CChar](repeating: 0, count: 128)
        guard IORegistryEntryGetName(parent, &name) == KERN_SUCCESS else { return nil }
        return String(cString: name)
    }
}

/// The built-in display's brightness (DisplayServices, what the brightness keys use) and the
/// darkening of a picture by its gamma for monitors that do not answer DDC.
@MainActor enum PanelBrightness {
    private typealias Get = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias Set = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    private static let get: Get? = handle.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: Get.self) }
    private static let set: Set? = handle.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: Set.self) }

    static func builtIn(_ id: CGDirectDisplayID) -> Double? {
        var value: Float = 0
        guard let get, get(id, &value) == 0 else { return nil }
        return Double(value)
    }

    @discardableResult
    static func setBuiltIn(_ id: CGDirectDisplayID, _ value: Double) -> Bool {
        guard let set else { return false }
        return set(id, Float(min(max(value, 0), 1))) == 0
    }

    /// The darkest the picture is made: below this a monitor shows almost nothing.
    static let softwareFloor = 0.1

    /// Darkens the picture to `level` (1: as it is). The system puts gamma back when the app quits.
    @discardableResult
    static func setSoftware(_ id: CGDirectDisplayID, _ level: Double) -> Bool {
        let value = Float(min(max(level, softwareFloor), 1))
        return CGSetDisplayTransferByFormula(id, 0, value, 1, 0, value, 1, 0, value, 1) == .success
    }

    /// Every display's picture as ColorSync has it, undoing the darkening.
    static func restoreSoftware() { CGDisplayRestoreColorSyncSettings() }
}
