import Foundation

public enum StatusReadoutStyle: String, CaseIterable, Sendable {
    case twoLines, twoLinesSix, threeLinesSix, singleLine, iconOnly

    public var title: String {
        switch self {
        case .twoLines: return "两行四格"
        case .twoLinesSix: return "两行六格"
        case .threeLinesSix: return "三行六格"
        case .singleLine: return "单行"
        case .iconOnly: return "仅图标"
        }
    }

    /// Slots are stored in row-major order, independently for each grid.
    public struct Grid: Sendable {
        public let columns: Int
        public let defaultSlots: [StatusReadoutMetric]
        let key: String
        public var rows: Int { defaultSlots.count / columns }

        static let four = Grid(columns: 2, defaultSlots: StatusReadoutSettings.defaultSlots,
                               key: StatusReadoutSettings.slotsKey)
        static let wide = Grid(columns: 3, defaultSlots: [.cpu, .gpu, .ane, .memory, .power, .network],
                               key: "WattsUp.statusReadoutSlots.twoLinesSix.v1")
        static let compact = Grid(columns: 2, defaultSlots: [.cpu, .memory, .gpu, .power, .ane, .network],
                                  key: "WattsUp.statusReadoutSlots.threeLinesSix.v1")
    }

    public var grid: Grid? {
        switch self {
        case .twoLines: return .four
        case .twoLinesSix: return .wide
        case .threeLinesSix: return .compact
        case .singleLine, .iconOnly: return nil
        }
    }
}

public enum StatusReadoutMetric: String, CaseIterable, Sendable {
    case memory, power, cpu, gpu, ane, disk, network

    public var isRate: Bool { self == .disk || self == .network }

    public var title: String {
        switch self {
        case .memory: return "内存余量"
        case .power: return "整机功率"
        case .cpu: return "CPU 忙碌%"
        case .gpu: return "GPU 忙碌%"
        case .ane: return "ANE 活跃%"
        case .disk: return "磁盘读写"
        case .network: return "网速"
        }
    }

    public var shortTitle: String {
        switch self {
        case .memory: return "可用"
        case .power: return "功率"
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .ane: return "ANE"
        case .disk: return "磁盘"
        case .network: return "网速"
        }
    }
}

public struct StatusReadoutSettings: Equatable, Sendable {
    public var style: StatusReadoutStyle
    private static let grids = StatusReadoutStyle.allCases.compactMap(\.grid)
    private var layouts = Dictionary(uniqueKeysWithValues: grids.map { ($0.key, $0.defaultSlots) })
    private var activeGrid: StatusReadoutStyle.Grid { style.grid ?? .four }
    public private(set) var slots: [StatusReadoutMetric] {
        get { layouts[activeGrid.key] ?? activeGrid.defaultSlots }
        set { layouts[activeGrid.key] = newValue }
    }
    public private(set) var powerCeiling: Double
    public static let styleKey = "WattsUp.statusReadoutStyle.v1"
    public static let slotsKey = "WattsUp.statusReadoutSlots.v1"
    public static let powerCeilingKey = "WattsUp.statusPowerCeiling.v1"
    /// Display scale, not a hardware rating. Local PSTR calibration peaked near 59 W.
    public static let defaultPowerCeiling = 80.0
    /// 按行排:左列 CPU / GPU(英文标签),右列 可用 / 功率(中文标签),同一列的标签和数字才对得齐
    public static let defaultSlots: [StatusReadoutMetric] = [.cpu, .memory, .gpu, .power]
    public static let powerCeilingRange = 10.0...2_000.0

    public init(style: StatusReadoutStyle = .twoLines, slots: [StatusReadoutMetric] = [],
                powerCeiling: Double = defaultPowerCeiling) {
        self.style = style
        self.powerCeiling = Self.validCeiling(powerCeiling)
        self.slots = Self.repaired(slots, for: activeGrid)
    }

    private static func repaired(_ slots: [StatusReadoutMetric], for grid: StatusReadoutStyle.Grid) -> [StatusReadoutMetric] {
        var unique: [StatusReadoutMetric] = []
        for metric in slots + grid.defaultSlots where !unique.contains(metric) { unique.append(metric) }
        return Array(unique.prefix(grid.defaultSlots.count))
    }

    public init(defaults: UserDefaults) {
        self.init(style: defaults.string(forKey: Self.styleKey).flatMap(StatusReadoutStyle.init(rawValue:)) ?? .twoLines,
                  powerCeiling: defaults.object(forKey: Self.powerCeilingKey) == nil
                    ? Self.defaultPowerCeiling : defaults.double(forKey: Self.powerCeilingKey))
        for grid in Self.grids {
            let saved = defaults.stringArray(forKey: grid.key) ?? []
            layouts[grid.key] = Self.repaired(saved.compactMap(StatusReadoutMetric.init(rawValue:)), for: grid)
        }
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(style.rawValue, forKey: Self.styleKey)
        for grid in Self.grids {
            guard let layout = layouts[grid.key] else { continue }
            let saved = defaults.stringArray(forKey: grid.key)
            if saved == nil && layout == grid.defaultSlots { continue }
            let names = layout.map(\.rawValue)
            if names != saved { defaults.set(names, forKey: grid.key) }
        }
        defaults.set(powerCeiling, forKey: Self.powerCeilingKey)
    }

    /// Selecting an occupied metric swaps the two cells.
    public mutating func select(_ metric: StatusReadoutMetric, at index: Int) {
        guard slots.indices.contains(index) else { return }
        if let other = slots.firstIndex(of: metric) {
            slots.swapAt(index, other)
        } else {
            slots[index] = metric
        }
    }

    /// Temporarily restore the displaced metric while ANE is unavailable.
    /// Preserve the saved selection across startup and failed samples.
    public func forDisplay(aneAvailable: Bool) -> Self {
        guard !aneAvailable, let index = slots.firstIndex(of: .ane),
              let replacement = (activeGrid.defaultSlots + StatusReadoutMetric.allCases)
                .first(where: { !slots.contains($0) }) else { return self }
        var result = self
        result.slots[index] = replacement
        return result
    }

    public mutating func setPowerCeiling(_ value: Double) { powerCeiling = Self.validCeiling(value) }

    private static func validCeiling(_ value: Double) -> Double {
        value.isFinite && powerCeilingRange.contains(value) ? value : defaultPowerCeiling
    }

    public var requiresSampling: Bool { style != .iconOnly }
    public var requiresUsage: Bool { style.grid != nil }
}

/// Values already collected for the dashboard; no sensor reads or timers here.
public struct StatusReadoutValues: Equatable, Sendable {
    public var watts: Double?
    public var availableBytes: Double?
    public var cpuBusy: Double?
    public var gpuBusy: Double?
    public var aneActivity: Double?
    public var diskReadBytesPerSecond: Double?
    public var diskWriteBytesPerSecond: Double?
    public var networkReceivedBytesPerSecond: Double?
    public var networkSentBytesPerSecond: Double?
    /// The panel's shared fromHeadroom result, including its kernel fallback.
    public var pressure: MemoryPressureLevel

    public init(watts: Double? = nil, availableBytes: Double? = nil, cpuBusy: Double? = nil,
                gpuBusy: Double? = nil, aneActivity: Double? = nil,
                diskReadBytesPerSecond: Double? = nil, diskWriteBytesPerSecond: Double? = nil,
                networkReceivedBytesPerSecond: Double? = nil, networkSentBytesPerSecond: Double? = nil,
                pressure: MemoryPressureLevel = .unknown) {
        self.watts = watts
        self.availableBytes = availableBytes
        self.cpuBusy = cpuBusy
        self.gpuBusy = gpuBusy
        self.aneActivity = aneActivity
        self.diskReadBytesPerSecond = diskReadBytesPerSecond
        self.diskWriteBytesPerSecond = diskWriteBytesPerSecond
        self.networkReceivedBytesPerSecond = networkReceivedBytesPerSecond
        self.networkSentBytesPerSecond = networkSentBytesPerSecond
        self.pressure = pressure
    }
}

public struct StatusReadoutFormatter: Sendable {
    public let physicalBytes: UInt64
    private let locale = Locale(identifier: "en_US_POSIX")

    public init(physicalBytes: UInt64) { self.physicalBytes = physicalBytes }

    public func text(for metric: StatusReadoutMetric, values: StatusReadoutValues) -> String {
        let value = validatedValue(for: metric, values: values)
        switch metric {
        case .power: return value.map { compact($0, unit: "W") } ?? "—"
        case .memory: return value.map { compact($0 / Units.bytesPerGiB, unit: "GB") } ?? "—"
        case .cpu, .gpu, .ane: return value.map { String(format: "%.0f%%", locale: locale, $0 * 100) } ?? "—"
        case .disk, .network: return rates(for: metric, values: values, detailed: false)
        }
    }

    /// Decimal bytes/s, as in the usage card. Keep both directions in one
    /// cell, using the usual bar area for the second reading.
    private func rates(for metric: StatusReadoutMetric, values: StatusReadoutValues, detailed: Bool) -> String {
        let disk = metric == .disk
        let first = disk ? values.diskReadBytesPerSecond : values.networkReceivedBytesPerSecond
        let second = disk ? values.diskWriteBytesPerSecond : values.networkSentBytesPerSecond
        func rate(_ bytes: Double?) -> String {
            guard let bytes, bytes.isFinite, bytes >= 0 else { return "—" }
            if bytes == 0 { return detailed ? "0 B/s" : "0B" }
            if bytes < 1 { return detailed ? "<1 B/s" : "<1B" }
            if detailed {
                return bytes < 1000 ? String(format: "%.0f B/s", locale: locale, bytes) : Units.rate(bytes)
            }
            var value = bytes
            for unit in ["B", "K", "M", "G", "T", "P", "E"] {
                if value < 999.5 {
                    let format = unit != "B" && value < 9.95 ? "%.1f%@" : "%.0f%@"
                    return String(format: format, locale: locale, value, unit)
                }
                value /= 1000
            }
            return "—"
        }
        let a = rate(first), b = rate(second)
        if a == "—" && b == "—" { return "—" }
        if detailed { return disk ? "读 \(a)，写 \(b)" : "下载 \(a)，上传 \(b)" }
        return disk ? "读\(a) 写\(b)" : "↓\(a) ↑\(b)"
    }

    /// nil is an empty track; a real zero remains a valid, empty reading.
    public func fraction(for metric: StatusReadoutMetric, values: StatusReadoutValues, powerCeiling: Double) -> Double? {
        guard let value = validatedValue(for: metric, values: values) else { return nil }
        switch metric {
        case .memory: return 1 - value / Double(physicalBytes)
        case .power:
            guard powerCeiling.isFinite, powerCeiling > 0 else { return nil }
            return min(1, value / powerCeiling)
        case .cpu, .gpu, .ane: return value
        case .disk, .network: return nil
        }
    }

    private func validatedValue(for metric: StatusReadoutMetric, values: StatusReadoutValues) -> Double? {
        switch metric {
        case .power: return SMCPowerAccounting.sensorWatts(type: "flt ", value: values.watts)
        case .memory:
            guard let value = values.availableBytes, value.isFinite, value >= 0,
                  physicalBytes > 0, value <= Double(physicalBytes) else { return nil }
            return value
        case .cpu: return validFraction(values.cpuBusy)
        case .gpu: return validFraction(values.gpuBusy)
        case .ane: return validFraction(values.aneActivity)
        case .disk, .network: return nil
        }
    }

    private func validFraction(_ value: Double?) -> Double? {
        guard let value, value.isFinite, (0...1).contains(value) else { return nil }
        return value
    }

    private func compact(_ value: Double, unit: String) -> String {
        String(format: value < 10 ? "%.1f %@" : "%.0f %@", locale: locale, value == 0 ? 0 : value, unit)
    }

    /// Measure once in the actual monospaced-digit font, never from a sample.
    /// All integer places use the same width; keep a separate decimal candidate.
    public func widthCandidates(for metric: StatusReadoutMetric) -> [String] {
        switch metric {
        case .power: return ["—", "10.0 W", "8888 W"] // validated sensor ceiling: 2000 W
        case .memory:
            let maximum = compact(Double(physicalBytes) / Units.bytesPerGiB, unit: "GB")
            return ["—", "10.0 GB", String(maximum.map { $0.isNumber ? "8" : $0 })]
        case .cpu, .gpu, .ane: return ["—", "100%"]
        case .disk: return ["读888M 写888M", "读<1B 写<1B"]
        case .network: return ["↓888M ↑888M", "↓<1B ↑<1B"]
        }
    }

    public func summary(values: StatusReadoutValues, settings: StatusReadoutSettings) -> String {
        if settings.style == .iconOnly {
            return "WattsUp：功耗与内存 · 左键打开面板；右键打开菜单"
        }
        var metrics: [StatusReadoutMetric] = settings.style.grid != nil ? settings.slots : [.power, .memory]
        if settings.style.grid != nil, values.aneActivity != nil, !metrics.contains(.ane) { metrics.append(.ane) }
        let readings = metrics.map { metric in
            let reading = metric.isRate ? rates(for: metric, values: values, detailed: true) : text(for: metric, values: values)
            return "\(metric.title)：\(reading)"
        }
        let level: String
        switch values.pressure {
        case .normal: level = "充足"
        case .warning: level = "偏紧"
        case .critical: level = "紧张"
        case .unknown: level = "未知"
        }
        return (["WattsUp"] + readings + ["内存\(level)",
            "内存条：已用 / 物理内存；数值：还能用（缓存 + 空闲）",
            "功率条：\(compact(settings.powerCeiling, unit: "W")) 满格；PSTR 系统读数",
            "左键打开面板；右键打开菜单"]).joined(separator: " · ")
    }
}

/// One shared sampling clock. Numeric readouts keep the user-selected cadence
/// with the panel closed; icon-only retains the existing widget/idle policy.
public enum SamplingCadence {
    public static func interval(panelVisible: Bool, statusReadout: Bool, widgetInstalled: Bool,
                                refreshInterval: Double) -> Double? {
        if panelVisible || statusReadout { return refreshInterval }
        return widgetInstalled ? 60 : nil
    }

    public static func needsUsage(panelVisible: Bool, usageCardVisible: Bool, statusUsage: Bool) -> Bool {
        (panelVisible && usageCardVisible) || statusUsage
    }
}
