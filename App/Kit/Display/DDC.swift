import Foundation

/// DDC/CI, the way a Mac talks to a monitor's own settings over the display cable: a "get VCP
/// feature" request and its reply, and "set VCP feature". The bytes go to the monitor's I2C address
/// 0x37 at offset 0x51 (the host); each message ends with an XOR checksum that starts from the
/// destination address.
public enum DDC {
    /// The monitor settings the module uses (VESA MCCS codes).
    public enum Feature: UInt8, CaseIterable, Sendable {
        case brightness = 0x10
        case contrast = 0x12
        case volume = 0x62
    }

    public static let address: UInt32 = 0x37
    public static let hostOffset: UInt32 = 0x51
    /// The monitor's address on the bus, written into the checksum of what the Mac sends.
    static let monitorWrite: UInt8 = 0x6E
    /// Bytes a reply to "get VCP feature" takes.
    public static let replyLength = 12

    /// Asks for a feature's current and maximum value.
    public static func getRequest(_ feature: Feature) -> [UInt8] {
        sealed([0x82, 0x01, feature.rawValue])
    }

    /// Sets a feature to a value (0 up to the maximum the monitor reported).
    public static func setRequest(_ feature: Feature, value: Int) -> [UInt8] {
        let clamped = UInt16(max(0, min(value, Int(UInt16.max))))
        return sealed([0x84, 0x03, feature.rawValue, UInt8(clamped >> 8), UInt8(clamped & 0xFF)])
    }

    /// The value in a reply, or nil when the reply is for another feature, reports an error or is cut short.
    public static func parseReply(_ bytes: [UInt8], for feature: Feature) -> (current: Int, maximum: Int)? {
        guard bytes.count >= 10, bytes[2] == 0x02, bytes[3] == 0x00, bytes[4] == feature.rawValue else { return nil }
        let maximum = Int(bytes[6]) << 8 | Int(bytes[7])
        let current = Int(bytes[8]) << 8 | Int(bytes[9])
        guard maximum > 0 else { return nil }
        return (min(current, maximum), maximum)
    }

    private static func sealed(_ body: [UInt8]) -> [UInt8] {
        body + [body.reduce(monitorWrite ^ UInt8(hostOffset)) { $0 ^ $1 }]
    }
}
