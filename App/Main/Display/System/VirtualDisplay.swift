import AppKit
import CoreGraphics
import ToolsmithKit

/// A display macOS treats as plugged in while this object lives (CoreGraphics' private
/// `CGVirtualDisplay`, the class screen-sharing tools use). Releasing it unplugs it. The class has
/// no public header, so it is driven through the Objective-C runtime; nil when the system has no
/// such class or refuses the display.
@MainActor final class VirtualDisplay {
    // `alloc` and `init…` hand references over (+1), so they are typed with raw pointers and the
    // reference `init…` returns is taken as ours; typed as objects, Swift would retain them again
    // and the display would never be released (never unplugged).
    private typealias Alloc = @convention(c) (AnyClass, Selector) -> UnsafeMutableRawPointer?
    private typealias InitWithDescriptor = @convention(c) (UnsafeMutableRawPointer, Selector, AnyObject) -> UnsafeMutableRawPointer?
    private typealias InitMode = @convention(c) (UnsafeMutableRawPointer, Selector, UInt32, UInt32, Double) -> UnsafeMutableRawPointer?
    private typealias Apply = @convention(c) (AnyObject, Selector, AnyObject) -> Bool

    let displayID: CGDirectDisplayID
    private let object: NSObject

    /// `sizes` (points) are the modes it offers, the first one in use; `hiDPI` gives each twice the pixels.
    init?(name: String, serial: UInt32, sizes: [DisplaySize], hiDPI: Bool, refreshRate: Int, physicalMillimeters: CGSize? = nil) {
        guard let first = sizes.first, let descriptor = Self.make("CGVirtualDisplayDescriptor") else { return nil }
        let scale = hiDPI ? 2 : 1
        let widest = sizes.map(\.width).max() ?? first.width
        let tallest = sizes.map(\.height).max() ?? first.height
        descriptor.setValue(name, forKey: "name")
        descriptor.setValue(widest * scale, forKey: "maxPixelsWide")
        descriptor.setValue(tallest * scale, forKey: "maxPixelsHigh")
        // About 110 points per inch unless told otherwise: what macOS takes as an ordinary monitor.
        let millimeters = physicalMillimeters ?? CGSize(width: Double(first.width) * 25.4 / 110, height: Double(first.height) * 25.4 / 110)
        descriptor.setValue(NSValue(size: millimeters), forKey: "sizeInMillimeters")
        descriptor.setValue(DisplaySystem.virtualVendor, forKey: "vendorID")
        descriptor.setValue(0x0001, forKey: "productID")
        descriptor.setValue(serial, forKey: "serialNum")
        descriptor.setValue(DispatchQueue.main, forKey: "queue")

        guard let created = Self.construct("CGVirtualDisplay", "initWithDescriptor:", as: InitWithDescriptor.self, { $0($1, $2, descriptor) }),
              let id = (created.value(forKey: "displayID") as? NSNumber)?.uint32Value, id != 0 else { return nil }
        object = created
        displayID = id
        guard apply(sizes: sizes, hiDPI: hiDPI, refreshRate: refreshRate) else { return nil }
    }

    /// Offers new modes (the first is used).
    @discardableResult
    func apply(sizes: [DisplaySize], hiDPI: Bool, refreshRate: Int) -> Bool {
        guard let settings = Self.make("CGVirtualDisplaySettings") else { return false }
        settings.setValue(hiDPI ? 1 : 0, forKey: "hiDPI")
        let modes: [NSObject] = sizes.compactMap { size in
            Self.construct("CGVirtualDisplayMode", "initWithWidth:height:refreshRate:", as: InitMode.self) {
                $0($1, $2, UInt32(size.width), UInt32(size.height), Double(refreshRate))
            }
        }
        guard !modes.isEmpty else { return false }
        settings.setValue(modes, forKey: "modes")
        return Self.call(object, "applySettings:", as: Apply.self) { $0(object, $1, settings) } ?? false
    }

    // MARK: Runtime

    private static func make(_ className: String) -> NSObject? {
        (NSClassFromString(className) as? NSObject.Type)?.init()
    }

    /// `alloc`, then an `init…` given the allocated object and the selector. An `init…` that fails releases the object itself.
    private static func construct<Init>(_ className: String, _ initName: String, as type: Init.Type,
                                        _ body: (Init, UnsafeMutableRawPointer, Selector) -> UnsafeMutableRawPointer?) -> NSObject? {
        let allocSelector = NSSelectorFromString("alloc")
        let initSelector = NSSelectorFromString(initName)
        guard let classType = NSClassFromString(className), let allocMethod = class_getClassMethod(classType, allocSelector),
              let initMethod = class_getInstanceMethod(classType, initSelector),
              let raw = unsafeBitCast(method_getImplementation(allocMethod), to: Alloc.self)(classType, allocSelector),
              let made = body(unsafeBitCast(method_getImplementation(initMethod), to: type), raw, initSelector) else { return nil }
        return Unmanaged<NSObject>.fromOpaque(made).takeRetainedValue()
    }

    private static func call<Function, Result>(_ object: AnyObject, _ name: String, as type: Function.Type,
                                               _ body: (Function, Selector) -> Result) -> Result? {
        let selector = NSSelectorFromString(name)
        guard let object = object as? NSObject, object.responds(to: selector), let method = object.method(for: selector) else { return nil }
        return body(unsafeBitCast(method, to: type), selector)
    }
}
