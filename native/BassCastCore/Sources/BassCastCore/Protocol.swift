import Foundation

/// Wire protocol between the iPhone rod and the Mac lake. Fixed-size little-endian binary, one packet per UDP datagram.
/// Header: magic 0xBC, version, kind. Clocks are each device's own monotonic nanoseconds; latency is RTT/2 from echoes,
/// so the two clocks never need to agree.
public enum WireKind: UInt8 { case motion = 1, haptic = 2 }

public enum WireError: Error, Equatable { case tooShort, badMagic, badVersion, badKind(UInt8) }

public let wireMagic: UInt8 = 0xBC
public let wireVersion: UInt8 = 1
public let bonjourServiceType = "_basscast._udp"

public struct RodButtons: OptionSet, Equatable {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let bail = RodButtons(rawValue: 1 << 0)        // finger on the bail button (hold to cast)
    public static let simulated = RodButtons(rawValue: 1 << 7)   // packet comes from a simulated rod, not a phone
}

/// Phone -> Mac, sent at 100 Hz.
public struct MotionPacket: Equatable {
    public var seq: UInt32 = 0
    public var sentNs: UInt64 = 0      // phone clock at send
    public var echoMacNs: UInt64 = 0   // sentNs of the last haptic packet the phone received (0 = none yet)
    public var holdNs: UInt32 = 0      // phone time between receiving that haptic packet and sending this one
    public var pitch: Float = 0        // rod pitch, radians (+ = tip up)
    public var roll: Float = 0
    public var yaw: Float = 0          // radians, arbitrary zero
    public var pitchRate: Float = 0    // rad/s about the phone's x axis (+ = tip moving up)
    public var yawRate: Float = 0
    public var rollRate: Float = 0
    public var crank: Float = 0        // reel handle revolutions per second, from the swipe pad
    public var drag: Float = 0.5       // drag knob 0...1
    public var buttons: RodButtons = []
    public init() {}

    public static let byteCount = 3 + 4 + 8 + 8 + 4 + 4 * 8 + 1
}

/// What the Mac tells the phone's Taptic Engine to do.
public enum HapticEvent: UInt8, Equatable { case none = 0, bite = 1, hookset = 2, breakoff = 3, landed = 4, splash = 5, shakeoff = 6 }

/// Mac -> phone, sent for every motion packet received (so ~100 Hz) plus immediately on events.
public struct HapticCommand: Equatable {
    public var seq: UInt32 = 0
    public var sentNs: UInt64 = 0       // mac clock at send
    public var echoPhoneNs: UInt64 = 0  // sentNs of the motion packet this answers
    public var holdNs: UInt32 = 0       // mac time between receiving that motion packet and sending this
    public var intensity: Float = 0     // continuous intensity 0...1
    public var sharpness: Float = 0     // continuous sharpness 0...1
    public var pulseHz: Float = 0       // tension pulse rate, 0 = steady
    public var tension: Float = 0       // line tension / line strength, for the phone UI
    public var event: HapticEvent = .none
    public var phase: UInt8 = 0         // GamePhase raw value, for the phone UI
    public init() {}

    public static let byteCount = 3 + 4 + 8 + 8 + 4 + 4 * 4 + 1 + 1
}

struct ByteWriter {
    var bytes: [UInt8] = []
    init(kind: WireKind, capacity: Int) { bytes.reserveCapacity(capacity); bytes += [wireMagic, wireVersion, kind.rawValue] }
    mutating func u8(_ v: UInt8) { bytes.append(v) }
    mutating func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { bytes += $0 } }
    mutating func u64(_ v: UInt64) { withUnsafeBytes(of: v.littleEndian) { bytes += $0 } }
    mutating func f32(_ v: Float) { u32(v.bitPattern) }
}

struct ByteReader {
    let bytes: [UInt8]; var i = 3
    init(_ data: [UInt8], kind: WireKind, count: Int) throws {
        guard data.count >= count else { throw WireError.tooShort }
        guard data[0] == wireMagic else { throw WireError.badMagic }
        guard data[1] == wireVersion else { throw WireError.badVersion }
        guard data[2] == kind.rawValue else { throw WireError.badKind(data[2]) }
        bytes = data
    }
    mutating func u8() -> UInt8 { defer { i += 1 }; return bytes[i] }
    mutating func u32() -> UInt32 {
        var v: UInt32 = 0
        for k in 0..<4 { v |= UInt32(bytes[i + k]) << (8 * UInt32(k)) }
        i += 4; return v
    }
    mutating func u64() -> UInt64 {
        var v: UInt64 = 0
        for k in 0..<8 { v |= UInt64(bytes[i + k]) << (8 * UInt64(k)) }
        i += 8; return v
    }
    mutating func f32() -> Float { Float(bitPattern: u32()) }
}

public extension MotionPacket {
    func encode() -> [UInt8] {
        var w = ByteWriter(kind: .motion, capacity: Self.byteCount)
        w.u32(seq); w.u64(sentNs); w.u64(echoMacNs); w.u32(holdNs)
        for f in [pitch, roll, yaw, pitchRate, yawRate, rollRate, crank, drag] { w.f32(f) }
        w.u8(buttons.rawValue)
        return w.bytes
    }
    init(decoding data: [UInt8]) throws {
        var r = try ByteReader(data, kind: .motion, count: Self.byteCount)
        self.init()
        seq = r.u32(); sentNs = r.u64(); echoMacNs = r.u64(); holdNs = r.u32()
        pitch = r.f32(); roll = r.f32(); yaw = r.f32(); pitchRate = r.f32(); yawRate = r.f32(); rollRate = r.f32()
        crank = r.f32(); drag = r.f32(); buttons = RodButtons(rawValue: r.u8())
    }
}

public extension HapticCommand {
    func encode() -> [UInt8] {
        var w = ByteWriter(kind: .haptic, capacity: Self.byteCount)
        w.u32(seq); w.u64(sentNs); w.u64(echoPhoneNs); w.u32(holdNs)
        for f in [intensity, sharpness, pulseHz, tension] { w.f32(f) }
        w.u8(event.rawValue); w.u8(phase)
        return w.bytes
    }
    init(decoding data: [UInt8]) throws {
        var r = try ByteReader(data, kind: .haptic, count: Self.byteCount)
        self.init()
        seq = r.u32(); sentNs = r.u64(); echoPhoneNs = r.u64(); holdNs = r.u32()
        intensity = r.f32(); sharpness = r.f32(); pulseHz = r.f32(); tension = r.f32()
        event = HapticEvent(rawValue: r.u8()) ?? .none; phase = r.u8()
    }
}

/// Peek the kind of a datagram without decoding it.
public func wireKind(of data: [UInt8]) -> WireKind? {
    guard data.count >= 3, data[0] == wireMagic, data[1] == wireVersion else { return nil }
    return WireKind(rawValue: data[2])
}

/// One-way latency estimate from an echo: (now - echoedSendTime - remoteHold) / 2, in milliseconds.
public func oneWayLatencyMs(nowNs: UInt64, echoedSentNs: UInt64, remoteHoldNs: UInt32) -> Double? {
    guard echoedSentNs > 0, nowNs >= echoedSentNs else { return nil }
    let rtt = Double(nowNs - echoedSentNs) - Double(remoteHoldNs)
    guard rtt >= 0 else { return nil }
    return rtt / 2 / 1_000_000
}
