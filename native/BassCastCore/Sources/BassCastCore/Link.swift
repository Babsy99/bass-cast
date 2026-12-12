#if canImport(Network)
import Foundation
import Network

/// Monotonic nanoseconds on this device (each side only ever compares its own clock).
public func monoNs() -> UInt64 { DispatchTime.now().uptimeNanoseconds }

public let lakeUDPPort: UInt16 = 47474

/// Mac side: advertises _basscast._udp over Bonjour and talks to one rod at a time.
public final class LakeLinkServer {
    public var onMotion: ((MotionPacket, UInt64, String) -> Void)?   // packet, receive time, peer
    public var onStatus: ((String) -> Void)?
    public private(set) var port: UInt16 = 0
    private var listener: NWListener?
    private var conn: NWConnection?
    private let queue = DispatchQueue(label: "basscast.lake.link", qos: .userInteractive)

    public init() {}

    public func start(serviceName: String, advertise: Bool = true) {
        let params = NWParameters.udp
        params.includePeerToPeer = true
        params.serviceClass = .interactiveVideo
        let l: NWListener
        if let p = NWEndpoint.Port(rawValue: lakeUDPPort), let fixed = try? NWListener(using: params, on: p) { l = fixed }
        else if let any = try? NWListener(using: params) { l = any }
        else { onStatus?("Could not open the UDP listener"); return }
        if advertise { l.service = NWListener.Service(name: serviceName, type: bonjourServiceType) }
        l.stateUpdateHandler = { [weak self, weak l] st in
            guard let self else { return }
            switch st {
            case .ready:
                self.port = l?.port?.rawValue ?? 0
                self.onStatus?(advertise ? "Waiting for the rod (Bonjour \(bonjourServiceType), UDP \(self.port))" : "CI proof run: Bonjour off, UDP \(self.port) on loopback")
            case .failed(let e): self.onStatus?("Listener failed: \(e)")
            default: break
            }
        }
        l.newConnectionHandler = { [weak self] c in self?.accept(c) }
        l.start(queue: queue)
        listener = l
    }

    private func accept(_ c: NWConnection) {
        conn?.cancel()
        conn = c
        let peer = "\(c.endpoint)"
        c.stateUpdateHandler = { [weak self] st in
            if case .ready = st { self?.onStatus?("Rod connected: \(peer)") }
        }
        c.start(queue: queue)
        receive(on: c, peer: peer)
    }

    private func receive(on c: NWConnection, peer: String) {
        c.receiveMessage { [weak self, weak c] data, _, _, err in
            guard let self, let c else { return }
            let now = monoNs()
            if let data, let p = try? MotionPacket(decoding: [UInt8](data)) { self.onMotion?(p, now, peer) }
            if err == nil { self.receive(on: c, peer: peer) }
        }
    }

    public func send(_ bytes: [UInt8]) {
        conn?.send(content: Data(bytes), completion: .idempotent)
    }

    public func stop() { conn?.cancel(); listener?.cancel() }
}

/// Phone side: finds the lake over Bonjour (or a typed IP for the cable / hotspot fallback) and streams motion.
public final class RodLinkClient {
    public var onHaptic: ((HapticCommand, UInt64) -> Void)?
    public var onStatus: ((String) -> Void)?
    public private(set) var connected = false
    public private(set) var peerName = ""
    private var browser: NWBrowser?
    private var conn: NWConnection?
    private let queue = DispatchQueue(label: "basscast.rod.link", qos: .userInteractive)

    public init() {}

    public func browse() {
        let params = NWParameters.udp
        params.includePeerToPeer = true
        let b = NWBrowser(for: .bonjour(type: bonjourServiceType, domain: nil), using: params)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, !self.connected, let r = results.first else { return }
            if case let .service(name, _, _, _) = r.endpoint { self.peerName = name }
            self.connect(to: r.endpoint)
        }
        b.stateUpdateHandler = { [weak self] st in
            if case .failed(let e) = st { self?.onStatus?("Bonjour browse failed: \(e)") }
        }
        b.start(queue: queue)
        browser = b
        onStatus?("Looking for a Mac running Bass Cast Lake...")
    }

    public func connect(host: String, port: UInt16 = lakeUDPPort) {
        guard let p = NWEndpoint.Port(rawValue: port) else { return }
        peerName = host
        connect(to: .hostPort(host: NWEndpoint.Host(host), port: p))
    }

    private func connect(to endpoint: NWEndpoint) {
        conn?.cancel()
        let params = NWParameters.udp
        params.includePeerToPeer = true
        params.serviceClass = .interactiveVideo
        let c = NWConnection(to: endpoint, using: params)
        c.stateUpdateHandler = { [weak self] st in
            guard let self else { return }
            switch st {
            case .ready: self.connected = true; self.onStatus?("Paired with \(self.peerName)")
            case .failed(let e): self.connected = false; self.onStatus?("Link failed: \(e)")
            case .cancelled: self.connected = false
            default: break
            }
        }
        c.start(queue: queue)
        conn = c
        receive(on: c)
    }

    private func receive(on c: NWConnection) {
        c.receiveMessage { [weak self, weak c] data, _, _, err in
            guard let self, let c else { return }
            let now = monoNs()
            if let data, let h = try? HapticCommand(decoding: [UInt8](data)) { self.onHaptic?(h, now) }
            if err == nil { self.receive(on: c) }
        }
    }

    public func send(_ p: MotionPacket) {
        conn?.send(content: Data(p.encode()), completion: .idempotent)
    }

    public func stop() { browser?.cancel(); conn?.cancel(); connected = false }
}
#endif
