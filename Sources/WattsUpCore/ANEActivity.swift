/// Share of non-idle time on each ANE system domain. This includes firmware
/// activity and says nothing about how many arithmetic units were in use.
public struct ANEActivity: Codable, Sendable, Equatable {
    public let engine0: Double
    public let engine1: Double
    public var average: Double { (engine0 + engine1) / 2 }

    /// All inputs are deltas from one PMGR subscription. On the dual-ANE M6
    /// the idle counters advance at the Mach timestamp rate while idle.
    public init?(ticks: UInt64, idle0: Int64, idle1: Int64, dpeOn0: Int64, pllOff1: Int64) {
        guard ticks > 0 else { return nil }
        func fraction(_ delta: Int64) -> Double? {
            let value = Double(delta) / Double(ticks)
            // Counter latching and timestamping are a few ticks apart.
            guard (0...1.001).contains(value) else { return nil }
            return value > 0.9999 ? 1 : value
        }
        guard let off0 = fraction(idle0), let off1 = fraction(idle1),
              let clock0 = fraction(dpeOn0), let pllOff = fraction(pllOff1) else { return nil }
        // Clock gating differs from idle by several percentage points on M6.
        // Use the clock counters only as a broad sanity check: frozen counters
        // or a mismatched tick scale must not turn into apparent full load.
        guard abs(1 - off0 - clock0) < 0.20, abs(off1 - pllOff) < 0.20 else { return nil }
        engine0 = 1 - off0
        engine1 = 1 - off1
    }
}
