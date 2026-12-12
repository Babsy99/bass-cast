import Foundation

/// Rolling latency window (one-way = RTT/2, milliseconds) with median and p95.
public struct LatencyStats {
    public private(set) var samples: [Double] = []
    public let capacity: Int
    public private(set) var totalCount = 0
    private var next = 0

    public init(capacity: Int = 1000) { self.capacity = capacity }

    public mutating func add(_ ms: Double) {
        guard ms.isFinite, ms >= 0 else { return }
        totalCount += 1
        if samples.count < capacity { samples.append(ms) } else { samples[next] = ms; next = (next + 1) % capacity }
    }

    /// Nearest-rank percentile on a sorted array (p in 0...100).
    public static func percentile(sorted: [Double], _ p: Double) -> Double? {
        guard !sorted.isEmpty else { return nil }
        let rank = Int((p / 100 * Double(sorted.count)).rounded(.up))
        return sorted[clamp(rank - 1, 0, sorted.count - 1)]
    }

    public static func median(sorted: [Double]) -> Double? {
        guard !sorted.isEmpty else { return nil }
        let n = sorted.count
        return n % 2 == 1 ? sorted[n / 2] : (sorted[n / 2 - 1] + sorted[n / 2]) / 2
    }

    public var summary: LatencySummary {
        let s = samples.sorted()
        return LatencySummary(count: s.count, totalCount: totalCount, medianMs: Self.median(sorted: s),
                              p95Ms: Self.percentile(sorted: s, 95), minMs: s.first, maxMs: s.last)
    }
}

public struct LatencySummary: Codable, Equatable {
    public var count: Int
    public var totalCount: Int
    public var medianMs: Double?
    public var p95Ms: Double?
    public var minMs: Double?
    public var maxMs: Double?
    public var meetsTarget: Bool { (p95Ms ?? .infinity) < 20 }
}

/// What the Mac writes when you export latency (JSON).
public struct LatencyReport: Codable {
    public var generatedAt: String
    public var method = "one-way = (RTT - remote hold time) / 2, from per-packet timestamp echoes over UDP"
    public var link: String
    public var targetMs = 20.0
    public var macSide: LatencySummary
    public var phoneSide: LatencySummary?
    public var recentSamplesMs: [Double]
    public init(generatedAt: String, link: String, macSide: LatencySummary, phoneSide: LatencySummary?, recentSamplesMs: [Double]) {
        self.generatedAt = generatedAt; self.link = link; self.macSide = macSide; self.phoneSide = phoneSide; self.recentSamplesMs = recentSamplesMs
    }
    public func json() throws -> Data {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try e.encode(self)
    }
}
