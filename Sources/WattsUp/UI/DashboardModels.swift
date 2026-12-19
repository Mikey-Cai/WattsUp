import Combine
import Foundation
import SwiftUI
import WattsUpCore

enum DashboardTheme: String, CaseIterable, Identifiable {
    case green, blue, purple, amber, rose
    var id: String { rawValue }
    var title: String {
        switch self {
        case .green: return "绿色"
        case .blue: return "蓝色"
        case .purple: return "紫色"
        case .amber: return "琥珀"
        case .rose: return "玫瑰"
        }
    }
    var hue: Double {
        switch self {
        case .green: return 0.36
        case .blue: return 0.57
        case .purple: return 0.75
        case .amber: return 0.11
        case .rose: return 0.94
        }
    }
    var tint: Color { Color(hue: hue, saturation: 0.48, brightness: 0.73) }
    var hueShift: Double { hue - DashboardTheme.green.hue }
}

enum FlowDirection: String, CaseIterable, Identifiable {
    case totalOnLeft, totalOnRight
    var id: String { rawValue }
    var title: String { self == .totalOnLeft ? "总量在左" : "总量在右" }
}

enum DashboardCard: String, CaseIterable, Identifiable {
    case memory, power, usage
    var id: String { rawValue }
    var title: String {
        switch self {
        case .memory: return "内存去向"
        case .power: return "电力去向"
        case .usage: return "使用率"
        }
    }
}

enum DisplayColorRole: String {
    case cpu, gpu, ane, dram, peripheral, unallocated
    case appMemory, wired, compressed, fileCache, free, swap

    var color: Color { color(theme: .green) }

    func color(theme: DashboardTheme) -> Color {
        let palette: (hue: Double, saturation: Double, brightness: Double)
        switch self {
        case .cpu: palette = (0.071, 0.61, 0.95)
        case .gpu: palette = (0.700, 0.41, 0.86)
        case .ane: palette = (0.934, 0.42, 0.91)
        case .dram: palette = (0.500, 0.40, 0.72)
        case .peripheral: palette = (0.578, 0.55, 0.86)
        case .unallocated: return Color(red: 0.63, green: 0.66, blue: 0.70)
        case .appMemory: palette = (0.570, 0.45, 0.84)
        case .wired: palette = (0.773, 0.30, 0.82)
        case .compressed: palette = (0.054, 0.44, 0.90)
        case .fileCache: palette = (0.444, 0.33, 0.73)
        case .free: palette = (0.250, 0.33, 0.78)
        case .swap: palette = (0.768, 0.27, 0.86)
        }
        let shiftedHue = (palette.hue + theme.hueShift + 1).truncatingRemainder(dividingBy: 1)
        return Color(hue: shiftedHue, saturation: palette.saturation, brightness: palette.brightness)
    }
}

enum DisplayPressure {
    case normal, warning, critical, unknown

    var title: String {
        switch self {
        case .normal: return "内存余量 · 充足"
        case .warning: return "内存余量 · 偏紧"
        case .critical: return "内存余量 · 紧张"
        case .unknown: return "内存余量 · 未知"
        }
    }

    init(_ level: MemoryPressureLevel) {
        switch level {
        case .normal: self = .normal
        case .warning: self = .warning
        case .critical: self = .critical
        case .unknown: self = .unknown
        }
    }

    /// How macOS itself rates it (Activity Monitor's memory pressure), for the badge tooltip.
    var systemDescription: String {
        switch self {
        case .normal: return "正常"
        case .warning: return "警告：程序要的内存超过了物理内存，系统正在压缩、换出，切换 App 时可能偶尔卡一下"
        case .critical: return "严重：系统已经在大量换出，可能明显变慢"
        case .unknown: return "读不到"
        }
    }

    var level: MemoryPressureLevel {
        switch self {
        case .normal: return .normal
        case .warning: return .warning
        case .critical: return .critical
        case .unknown: return .unknown
        }
    }

    /// Whole-card wash: yellow for warning, red for critical, nothing otherwise.
    var tint: PressureTint { PressureTint(level: level) }

    var color: Color {
        switch self {
        case .normal: return Color(red: 0.35, green: 0.72, blue: 0.48)
        case .warning: return Color(red: 0.91, green: 0.69, blue: 0.22)
        case .critical: return Color(red: 0.89, green: 0.36, blue: 0.38)
        case .unknown: return .secondary
        }
    }
}

struct FlowDisplayItem: Identifiable {
    var id: String
    var title: String
    /// Watts for the power graph, bytes for the memory graph. nil means not plotted.
    var value: Double?
    var role: DisplayColorRole
    var symbol: String
    var isEstimated: Bool
    /// Small second line under the title, e.g. what "其他" contains.
    var caption: String?
    /// Shown instead of a number when value is nil ("本机不可用", "读取中…").
    var statusText: String?
    /// The residual: drawn quieter so it does not read as a measured part.
    var isResidual: Bool
    /// Hover tooltip explaining where the number comes from.
    var helpText: String?

    init(id: String, title: String, value: Double?, role: DisplayColorRole, symbol: String,
         isEstimated: Bool = false, caption: String? = nil, statusText: String? = nil, isResidual: Bool = false,
         helpText: String? = nil) {
        self.id = id
        self.title = title
        self.value = value
        self.role = role
        self.symbol = symbol
        self.isEstimated = isEstimated
        self.caption = caption
        self.statusText = statusText
        self.isResidual = isResidual
        self.helpText = helpText
    }

    var displayTitle: String {
        isEstimated && !title.contains("估计") ? title + "（估计）" : title
    }

    var accessibilityTitle: String {
        caption.map { "\(displayTitle)（\($0)）" } ?? displayTitle
    }
}

/// The memory blocks that list their heaviest processes on hover.
enum MemoryHoverTarget: String {
    case physical, app, compressed

    init?(itemID: String) {
        switch itemID {
        case FlowDiagram.sourceHoverID: self = .physical
        case "app": self = .app
        case "compressed": self = .compressed
        default: return nil
        }
    }

    var sort: ProcessMemorySort { self == .compressed ? .compressed : .memory }

    var title: String {
        switch self {
        case .physical: return "占用内存最多的进程"
        case .app: return "App 内存 · 占用最多的进程"
        case .compressed: return "被压缩内存最多的进程"
        }
    }

    var symbol: String {
        switch self {
        case .physical: return "desktopcomputer"
        case .app: return "app.dashed"
        case .compressed: return "arrow.down.right.and.arrow.up.left"
        }
    }
}

struct PowerDisplay {
    /// SMC PSTR.
    var totalWatts: Double?
    /// SMC PP0b, an estimate.
    var cpuEstimateWatts: Double?
    /// IOReport GPU Energy.
    var gpuWatts: Double?
    var gpuPending: Bool = false
    var cpuState: SensorState = .ok
    var gpuState: SensorState = .ok
    /// All-core busy fraction (0…1), shown under the CPU estimate.
    var cpuBusy: Double? = nil
    var note: String?
}

struct MemoryDisplay {
    var totalBytes: Double
    var branches: [FlowDisplayItem]
    /// Swap has no fixed ceiling on macOS, so only the used amount is shown.
    var swapUsedBytes: Double?
    /// 与活动监视器同口径的"已使用内存"= App + 联动 + 压缩
    var usedBytes: Double? = nil
    /// 还能用 = 文件缓存 + 完全空闲(系统随时能把缓存腾出来)
    var availableBytes: Double? = nil
    /// DRAM read+write speed; nil hides the row.
    var bandwidth: MemoryBandwidthReading? = nil
    var pressure: DisplayPressure
    /// The kernel's own level, shown only in the tooltip.
    var systemPressure: DisplayPressure = .unknown
    var note: String?
}

struct DashboardSnapshot {
    var timestamp: Date = Date()
    var power: PowerDisplay
    var memory: MemoryDisplay
    /// nil while the usage card is hidden (nothing is sampled for it then).
    var usage: UsageReading? = nil
}

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published var snapshot: DashboardSnapshot?
    @Published var statusReadoutValues = StatusReadoutValues()
    @Published private(set) var statusReadout: StatusReadoutSettings
    @Published var refreshInterval: Double = 2
    /// Panel glass: 0 = clear, 1 = frosted and tinted. Never the window's alpha.
    @Published var glassFrost: Double = DashboardViewModel.defaultGlassFrost
    @Published var isPinned = false
    @Published var isVisible = false
    @Published var errorMessage: String?
    @Published private(set) var theme: DashboardTheme = .green
    @Published private(set) var flowDirection: FlowDirection = .totalOnLeft
    /// Every card, shown or hidden, in the user's order.
    @Published private(set) var cardOrder: [DashboardCard] = DashboardCard.allCases
    @Published private(set) var hiddenCards: Set<DashboardCard> = []
    @Published private(set) var enabledPowerComponents: Set<String> = ["cpu", "gpu"]

    private let defaults: UserDefaults
    private let themeKey = "WattsUp.theme.v2"
    private let directionKey = "WattsUp.flowDirection.v2"
    private let cardOrderKey = "WattsUp.cardOrder.v2"
    private let powerComponentsKey = "WattsUp.enabledPowerComponents.v2"
    /// Stores the hidden cards, so a card added in a later version shows up by default.
    private let hiddenCardsKey = "WattsUp.hiddenCards.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        statusReadout = StatusReadoutSettings(defaults: defaults)
        if let raw = defaults.string(forKey: themeKey), let theme = DashboardTheme(rawValue: raw) {
            self.theme = theme
        }
        if let raw = defaults.string(forKey: directionKey), let direction = FlowDirection(rawValue: raw) {
            flowDirection = direction
        }
        // A v0.5 save lists only memory and power; the usage card is appended.
        cardOrder = CardOrdering.restore(saved: defaults.stringArray(forKey: cardOrderKey),
                                         all: DashboardCard.allCases.map(\.rawValue)).compactMap(DashboardCard.init(rawValue:))
        let hidden = Set((defaults.stringArray(forKey: hiddenCardsKey) ?? []).compactMap(DashboardCard.init(rawValue:)))
        if hidden.count < DashboardCard.allCases.count { hiddenCards = hidden }
        if let restored = defaults.stringArray(forKey: powerComponentsKey) {
            // v0.2 stored "pcie" too; that branch no longer exists.
            enabledPowerComponents = Set(restored).intersection(Self.powerComponentIDs)
        }
    }

    var onRefreshIntervalChange: ((Double) -> Void)?
    var onGlassFrostChange: ((Double) -> Void)?
    var onVisibilityChange: ((Bool) -> Void)?
    var onRefresh: (() -> Void)?
    var onTogglePin: (() -> Void)?
    var onClose: (() -> Void)?
    var onQuit: (() -> Void)?
    /// The header was grabbed to move the window (detaches = pins it).
    var onWindowDragBegan: (() -> Void)?
    /// A card started being dragged to reorder it.
    var onCardDragBegan: (() -> Void)?
    /// Pointer entered (true) or left (false) a memory block.
    var onMemoryHover: ((MemoryHoverTarget, Bool) -> Void)?
    /// The usage card was shown (true) or hidden (false); its sampling follows.
    var onUsageCardVisibilityChange: ((Bool) -> Void)?
    var onStatusReadoutChange: ((StatusReadoutSettings) -> Void)?

    var visibleCards: [DashboardCard] { cardOrder.filter { !hiddenCards.contains($0) } }

    static let powerComponentIDs: Set<String> = ["cpu", "gpu"]

    func setStatusStyle(_ style: StatusReadoutStyle) {
        var settings = statusReadout
        settings.style = style
        setStatusReadout(settings)
    }

    var displayedReadout: StatusReadoutSettings {
        statusReadout.forDisplay(aneAvailable: statusReadoutValues.aneActivity != nil)
    }

    func setStatusMetric(_ metric: StatusReadoutMetric, at index: Int) {
        // Editing another cell during a missing ANE sample must not save
        // its temporary replacement. Swap by the displayed position.
        var settings = statusReadout
        let other = displayedReadout.slots.firstIndex(of: metric)
        settings.select(other.map { settings.slots[$0] } ?? metric, at: index)
        setStatusReadout(settings)
    }

    func setStatusPowerCeiling(_ watts: Double) {
        var settings = statusReadout
        settings.setPowerCeiling(watts)
        setStatusReadout(settings)
    }

    private func setStatusReadout(_ settings: StatusReadoutSettings) {
        guard statusReadout != settings else { return }
        statusReadout = settings
        settings.save(to: defaults)
        onStatusReadoutChange?(settings)
    }

    func setRefreshInterval(_ interval: Double) {
        guard [1.0, 2.0, 5.0].contains(interval) else { return }
        refreshInterval = interval
        onRefreshIntervalChange?(interval)
    }

    static let defaultGlassFrost = 0.6

    func setGlassFrost(_ value: Double) {
        guard value.isFinite else { return }
        glassFrost = min(1, max(0, value))
        onGlassFrostChange?(glassFrost)
    }

    func setTheme(_ value: DashboardTheme) {
        theme = value
        defaults.set(value.rawValue, forKey: themeKey)
    }

    func setFlowDirection(_ value: FlowDirection) {
        flowDirection = value
        defaults.set(value.rawValue, forKey: directionKey)
    }

    /// - Parameter index: the new position among the visible cards.
    func moveCard(_ card: DashboardCard, to index: Int) {
        let moved = CardOrdering.move(card.rawValue, toVisibleIndex: index, order: cardOrder.map(\.rawValue),
                                      visible: Set(visibleCards.map(\.rawValue)))
            .compactMap(DashboardCard.init(rawValue:))
        guard moved != cardOrder else { return }
        cardOrder = moved
        defaults.set(cardOrder.map(\.rawValue), forKey: cardOrderKey)
    }

    func canHideCard(_ card: DashboardCard) -> Bool {
        CardOrdering.canHide(card.rawValue, hidden: Set(hiddenCards.map(\.rawValue)), all: cardOrder.map(\.rawValue))
    }

    func setCard(_ card: DashboardCard, visible: Bool) {
        if visible {
            hiddenCards.remove(card)
        } else {
            guard canHideCard(card) else { return }
            hiddenCards.insert(card)
        }
        defaults.set(hiddenCards.map(\.rawValue).sorted(), forKey: hiddenCardsKey)
        if card == .usage { onUsageCardVisibilityChange?(visible) }
    }

    func setPowerComponent(_ id: String, enabled: Bool) {
        guard Self.powerComponentIDs.contains(id) else { return }
        if enabled { enabledPowerComponents.insert(id) } else { enabledPowerComponents.remove(id) }
        defaults.set(enabledPowerComponents.sorted(), forKey: powerComponentsKey)
    }

    /// Honest split: total from PSTR, GPU from IOReport, CPU as a labelled
    /// estimate, and the rest as "其他". Parts this Mac cannot read at all
    /// (ANE, DRAM, a missing sensor) are left out instead of shown as broken.
    func displayedPowerBranches(_ power: PowerDisplay) -> [FlowDisplayItem] {
        let result = PowerBreakdown.make(
            totalWatts: power.totalWatts, cpuEstimateWatts: power.cpuEstimateWatts, gpuWatts: power.gpuWatts,
            gpuPending: power.gpuPending, cpuState: power.cpuState, gpuState: power.gpuState,
            showCPU: enabledPowerComponents.contains("cpu"), showGPU: enabledPowerComponents.contains("gpu")
        )
        return (result.plotted + result.unplotted).filter { !$0.isHidden }.map { Self.displayItem($0, cpuBusy: power.cpuBusy) }
    }

    static func displayItem(_ branch: PowerBranch, cpuBusy: Double? = nil) -> FlowDisplayItem {
        let text = branch.watts == nil ? branch.statusText : nil
        switch branch.kind {
        case .cpu:
            let busy = cpuBusy.flatMap { $0.isFinite ? "忙碌 \(Int((min(1, max(0, $0)) * 100).rounded()))%" : nil }
            return FlowDisplayItem(id: "cpu", title: "CPU（估计）", value: branch.watts, role: .cpu, symbol: "cpu",
                                   isEstimated: true, caption: busy, statusText: text,
                                   helpText: "来自 SMC 的 PP0b 电源轨：跟着 CPU 负载变化（空闲约 2.5 W，满载多约 10 W），GPU 跑满时它不涨，所以和 GPU 不会重复计算。苹果没有公开它具体管哪些电路，可能还含一点缓存和互联的功耗，所以标「估计」。忙碌度是所有核心的平均占用率。")
        case .gpu:
            return FlowDisplayItem(id: "gpu", title: "GPU", value: branch.watts, role: .gpu,
                                   symbol: "square.stack.3d.up", statusText: text,
                                   helpText: "来自系统能耗计数（IOReport · GPU Energy），和 powermetrics 交叉核对过，量级一致。")
        case .other:
            return FlowDisplayItem(id: "other", title: "其他", value: branch.watts, role: .unallocated,
                                   symbol: "ellipsis.circle", caption: "内存、存储、接口、损耗等",
                                   statusText: text, isResidual: true,
                                   helpText: "整机读数减去上面列出的分项。包括内存、硬盘、接口芯片、电源转换损耗，以及测量误差。这台 Mac 读不到它们各自的功耗，所以合在一起显示。")
        }
    }
}
