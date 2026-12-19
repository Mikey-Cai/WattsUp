import AppKit
import XCTest
@testable import WattsUpCore

final class StatusReadoutTests: XCTestCase {
    private let gb = Units.bytesPerGiB
    private var formatter: StatusReadoutFormatter { .init(physicalBytes: UInt64(24 * gb)) }

    func testPowerAndMemoryPrecisionIncludingRoundingBoundary() {
        for (value, expected) in [(0.0, "0.0"), (-0.0, "0.0"), (0.06, "0.1"), (9.24, "9.2"),
                                   (9.96, "10.0"), (10, "10"), (18.4, "18"), (23.9, "24")] {
            let values = StatusReadoutValues(watts: value, availableBytes: value * gb)
            XCTAssertEqual(formatter.text(for: .power, values: values), expected + " W")
            XCTAssertEqual(formatter.text(for: .memory, values: values), expected + " GB")
        }
    }

    func testPercentUsesWholeNumbersAndRealZero() {
        for (fraction, expected) in [(0.0, "0%"), (0.374, "37%"), (0.999, "100%"), (1, "100%")] {
            let values = StatusReadoutValues(cpuBusy: fraction, gpuBusy: fraction, aneActivity: fraction)
            for metric in [StatusReadoutMetric.cpu, .gpu, .ane] {
                XCTAssertEqual(formatter.text(for: metric, values: values), expected)
                XCTAssertEqual(formatter.fraction(for: metric, values: values, powerCeiling: 80), fraction)
            }
        }
    }

    func testMissingNonFiniteAndNegativeReadingsAreEmpty() {
        for value: Double? in [nil, .nan, .infinity, -.infinity, -0.1] {
            let values = StatusReadoutValues(watts: value, availableBytes: value, cpuBusy: value, gpuBusy: value, aneActivity: value)
            for metric in StatusReadoutMetric.allCases {
                XCTAssertEqual(formatter.text(for: metric, values: values), "—")
                XCTAssertNil(formatter.fraction(for: metric, values: values, powerCeiling: 80))
            }
        }
    }

    func testOutOfRangeReadingsAreNotClampedIntoPlausibleNumbers() {
        let values = StatusReadoutValues(watts: 2000.1, availableBytes: 24 * gb + 1, cpuBusy: 1.01, gpuBusy: 1.01, aneActivity: 1.01)
        for metric in StatusReadoutMetric.allCases {
            XCTAssertEqual(formatter.text(for: metric, values: values), "—")
            XCTAssertNil(formatter.fraction(for: metric, values: values, powerCeiling: 80))
        }
        let unknownPhysical = StatusReadoutFormatter(physicalBytes: 0)
        XCTAssertEqual(unknownPhysical.text(for: .memory, values: .init(availableBytes: 0)), "—")
    }

    func testMemoryNumberIsAvailableButBarIsUsed() {
        let values = StatusReadoutValues(availableBytes: 6 * gb)
        XCTAssertEqual(formatter.text(for: .memory, values: values), "6.0 GB")
        XCTAssertEqual(formatter.fraction(for: .memory, values: values, powerCeiling: 80), 0.75)
        XCTAssertEqual(formatter.fraction(for: .memory, values: .init(availableBytes: 0), powerCeiling: 80), 1)
        XCTAssertEqual(formatter.fraction(for: .memory, values: .init(availableBytes: 24 * gb), powerCeiling: 80), 0)
    }

    func testPowerScaleSaturatesWithoutChangingNumber() {
        XCTAssertEqual(formatter.fraction(for: .power, values: .init(watts: 18), powerCeiling: 80), 0.225)
        XCTAssertEqual(formatter.fraction(for: .power, values: .init(watts: 120), powerCeiling: 80), 1)
        XCTAssertEqual(formatter.text(for: .power, values: .init(watts: 120)), "120 W")
        XCTAssertEqual(formatter.fraction(for: .power, values: .init(watts: 0), powerCeiling: 80), 0)
        for ceiling in [0.0, -1, .nan, .infinity] {
            XCTAssertNil(formatter.fraction(for: .power, values: .init(watts: 18), powerCeiling: ceiling))
        }
    }

    func testDefaultGridOrderAndSelectionSwaps() {
        var settings = StatusReadoutSettings()
        XCTAssertEqual(settings.style, .twoLines)
        XCTAssertEqual(settings.slots, [.cpu, .memory, .gpu, .power])
        XCTAssertEqual(settings.powerCeiling, 80)
        settings.select(.gpu, at: 0)
        XCTAssertEqual(settings.slots, [.gpu, .memory, .cpu, .power])
        settings.select(.gpu, at: 0)
        settings.select(.power, at: -1)
        settings.select(.cpu, at: 4)
        XCTAssertEqual(settings.slots, [.gpu, .memory, .cpu, .power])
    }

    func testGridDimensionsAndSixCellDefaults() throws {
        XCTAssertEqual(StatusReadoutStyle.allCases.map(\.title), ["两行四格", "两行六格", "三行六格", "单行", "仅图标"])
        XCTAssertNil(StatusReadoutStyle.iconOnly.grid)
        XCTAssertNil(StatusReadoutStyle.singleLine.grid)
        for (style, rows, columns) in [(StatusReadoutStyle.twoLines, 2, 2), (.twoLinesSix, 2, 3), (.threeLinesSix, 3, 2)] {
            let grid = try XCTUnwrap(style.grid)
            XCTAssertEqual(grid.rows, rows)
            XCTAssertEqual(grid.columns, columns)
            XCTAssertEqual(StatusReadoutSettings(style: style).slots.count, rows * columns)
        }
        XCTAssertEqual(StatusReadoutSettings(style: .twoLinesSix).slots, [.cpu, .gpu, .ane, .memory, .power, .network])
        XCTAssertEqual(StatusReadoutSettings(style: .threeLinesSix).slots, [.cpu, .memory, .gpu, .power, .ane, .network])
    }

    func testSwitchingLayoutsPreservesLegacyAndBothSixCellOrders() throws {
        let suite = "WattsUp.StatusReadoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let legacy = ["cpu", "memory", "gpu", "ane"]
        defaults.set(legacy, forKey: "WattsUp.statusReadoutSlots.v1")
        defaults.set("twoLines", forKey: "WattsUp.statusReadoutStyle.v1")
        defaults.set(125, forKey: "WattsUp.statusPowerCeiling.v1")
        var settings = StatusReadoutSettings(defaults: defaults)
        XCTAssertEqual(settings.slots.map(\.rawValue), legacy)
        settings.style = .twoLinesSix
        settings.select(.disk, at: 5)
        settings.select(.gpu, at: 5)
        XCTAssertEqual(settings.slots, [.cpu, .disk, .ane, .memory, .power, .gpu])
        let wide = settings.slots
        settings.style = .threeLinesSix
        settings.select(.network, at: 0)
        settings.select(.disk, at: 3)
        XCTAssertEqual(settings.slots, [.network, .memory, .gpu, .disk, .ane, .cpu])
        settings.save(to: defaults)
        XCTAssertEqual(defaults.stringArray(forKey: StatusReadoutSettings.slotsKey), legacy)
        var loaded = StatusReadoutSettings(defaults: defaults)
        XCTAssertEqual(loaded, settings)
        loaded.style = .twoLinesSix
        XCTAssertEqual(loaded.slots, wide)
        loaded.style = .singleLine
        loaded.style = .twoLines
        XCTAssertEqual(loaded.slots.map(\.rawValue), legacy)
        XCTAssertEqual(loaded.powerCeiling, 125)
    }

    func testSixCellsRepairAndTemporaryANEFallback() {
        for style in [StatusReadoutStyle.twoLinesSix, .threeLinesSix] {
            var settings = StatusReadoutSettings(style: style, slots: [.ane, .gpu, .gpu])
            let original = settings.slots
            XCTAssertEqual(Set(original).count, 6)
            XCTAssertEqual(original.count, 6)
            settings.select(.network, at: 6)
            settings.select(.disk, at: -1)
            let temporary = settings.forDisplay(aneAvailable: false)
            XCTAssertEqual(temporary.slots.first, .disk)
            XCTAssertEqual(Set(temporary.slots), Set(StatusReadoutMetric.allCases).subtracting([.ane]))
            XCTAssertEqual(settings.forDisplay(aneAvailable: true).slots, original)
            settings.select(.disk, at: 5)
            XCTAssertEqual(settings.forDisplay(aneAvailable: false).slots.first, original[5])
        }
    }

    func testRateCellsShowBothDirectionsAndFullUnitsInSummary() {
        let values = StatusReadoutValues(aneActivity: 0.51, diskReadBytesPerSecond: 326_000_000,
                                         diskWriteBytesPerSecond: 1_200_000_000,
                                         networkReceivedBytesPerSecond: 8_400_000, networkSentBytesPerSecond: 356_000)
        XCTAssertEqual(formatter.text(for: .disk, values: values), "读326M 写1.2G")
        XCTAssertEqual(formatter.text(for: .network, values: values), "↓8.4M ↑356K")
        for metric in [StatusReadoutMetric.disk, .network] {
            XCTAssertNil(formatter.fraction(for: metric, values: values, powerCeiling: 80))
        }
        for style in [StatusReadoutStyle.twoLines, .twoLinesSix, .threeLinesSix] {
            var settings = StatusReadoutSettings(style: style)
            settings.select(.disk, at: 0)
            settings.select(.network, at: 1)
            let summary = formatter.summary(values: values, settings: settings)
            XCTAssertTrue(summary.contains("磁盘读写：读 326 MB/s，写 1.20 GB/s"))
            XCTAssertTrue(summary.contains("网速：下载 8.4 MB/s，上传 356 KB/s"))
            XCTAssertEqual(summary.components(separatedBy: "ANE 活跃%：51%").count, 2)
        }
    }

    func testRateMissingZeroAndRoundingBoundaries() {
        for invalid: Double? in [nil, .nan, .infinity, -.infinity, -1] {
            let values = StatusReadoutValues(diskReadBytesPerSecond: invalid, diskWriteBytesPerSecond: 0,
                                             networkReceivedBytesPerSecond: invalid, networkSentBytesPerSecond: invalid)
            XCTAssertEqual(formatter.text(for: .disk, values: values), "读— 写0B")
            XCTAssertEqual(formatter.text(for: .network, values: values), "—")
        }
        for (bytes, expected) in [(0.0, "0B"), (0.2, "<1B"), (123, "123B"), (999.5, "1.0K"),
                                  (999_499, "999K"), (999_500, "1.0M"), (9_960_000, "10M"), (999_500_000, "1.0G")] {
            let values = StatusReadoutValues(networkReceivedBytesPerSecond: bytes, networkSentBytesPerSecond: 0)
            XCTAssertEqual(formatter.text(for: .network, values: values), "↓\(expected) ↑0B")
        }
    }

    func testPartialOrDuplicateSlotsAreRepairedDeterministically() {
        XCTAssertEqual(StatusReadoutSettings(slots: [.gpu, .ane, .gpu, .power, .memory, .cpu]).slots, [.gpu, .ane, .power, .memory])
        XCTAssertEqual(StatusReadoutSettings(slots: [.gpu, .gpu, .memory]).slots, [.gpu, .memory, .cpu, .power])
        XCTAssertEqual(StatusReadoutSettings(slots: []).slots, StatusReadoutSettings.defaultSlots)
    }

    func testOptionalANEReplacesSwapsAndTemporarilyFallsBack() throws {
        let suite = "WattsUp.StatusReadoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var settings = StatusReadoutSettings()
        settings.select(.ane, at: 2)
        XCTAssertEqual(settings.slots, [.cpu, .memory, .ane, .power])
        settings.select(.ane, at: 0)
        XCTAssertEqual(settings.slots, [.ane, .memory, .cpu, .power])
        settings.save(to: defaults)
        let restored = StatusReadoutSettings(defaults: defaults)
        XCTAssertEqual(restored.forDisplay(aneAvailable: false).slots, [.gpu, .memory, .cpu, .power])
        XCTAssertEqual(restored.forDisplay(aneAvailable: true), settings)
        settings.select(.gpu, at: 0)
        XCTAssertEqual(settings.slots, [.gpu, .memory, .cpu, .power])
        XCTAssertFalse(formatter.summary(values: .init(), settings: settings).contains("ANE"))
        XCTAssertTrue(formatter.summary(values: .init(aneActivity: 0.63), settings: settings).contains("ANE 活跃%：63%"))
    }

    func testUserDefaultsRoundTripAndCorruptSettings() throws {
        let suite = "WattsUp.StatusReadoutTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertEqual(StatusReadoutSettings(defaults: defaults), StatusReadoutSettings())
        for style in StatusReadoutStyle.allCases {
            let settings = StatusReadoutSettings(style: style, slots: [.gpu, .cpu, .power, .memory], powerCeiling: 125)
            settings.save(to: defaults)
            XCTAssertEqual(StatusReadoutSettings(defaults: try XCTUnwrap(UserDefaults(suiteName: suite))), settings)
        }
        defaults.set("future-style", forKey: StatusReadoutSettings.styleKey)
        defaults.set(["gpu", "unavailable", "gpu"], forKey: StatusReadoutSettings.slotsKey)
        defaults.set(-3, forKey: StatusReadoutSettings.powerCeilingKey)
        let restored = StatusReadoutSettings(defaults: defaults)
        XCTAssertEqual(restored.style, .twoLines)
        XCTAssertEqual(restored.slots, [.gpu, .cpu, .memory, .power])
        XCTAssertEqual(restored.powerCeiling, 80)
    }

    func testPowerCeilingValidation() {
        for invalid in [0.0, 9, -10, 2001, .nan, .infinity] {
            var settings = StatusReadoutSettings(powerCeiling: invalid)
            XCTAssertEqual(settings.powerCeiling, 80)
            settings.setPowerCeiling(160)
            XCTAssertEqual(settings.powerCeiling, 160)
            settings.setPowerCeiling(invalid)
            XCTAssertEqual(settings.powerCeiling, 80)
        }
        for valid in [10.0, 80, 2000] { XCTAssertEqual(StatusReadoutSettings(powerCeiling: valid).powerCeiling, valid) }
    }

    func testSummarySharesPanelHeadroomThresholdsAndFallback() {
        for (available, expected) in [(20.0, "充足"), (19.0, "偏紧"), (8.0, "偏紧"), (7.0, "紧张")] {
            let level = MemoryPressureLevel.fromHeadroom(availableBytes: UInt64(available), physicalBytes: 100, fallback: .unknown)
            let summary = formatter.summary(values: .init(pressure: level), settings: .init())
            XCTAssertTrue(summary.contains("内存\(expected)"))
            XCTAssertTrue(summary.contains("CPU 忙碌%：—"))
            XCTAssertTrue(summary.contains("GPU 忙碌%：—"))
        }
        XCTAssertEqual(MemoryPressureLevel.fromHeadroom(availableBytes: nil, physicalBytes: 100, fallback: .warning), .warning)
        let summary = formatter.summary(values: .init(watts: 18, availableBytes: 9.2 * gb), settings: .init(powerCeiling: 160))
        XCTAssertTrue(summary.contains("9.2 GB"))
        XCTAssertTrue(summary.contains("160 W 满格"))
    }

    @MainActor
    func testWidthReservationsContainEveryFormattedBoundaryAtAllFontSizes() {
        for physicalGB in [8.0, 24, 128, 1536] {
            let formatter = StatusReadoutFormatter(physicalBytes: UInt64(physicalGB * gb))
            for size in [8.0, 9.5, 11.0] {
                let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)]
                for metric in StatusReadoutMetric.allCases {
                    let reserved = formatter.widthCandidates(for: metric).map { ($0 as NSString).size(withAttributes: attributes).width }.max()!
                    let readings: [StatusReadoutValues] = [
                        .init(diskReadBytesPerSecond: 999_000_000, diskWriteBytesPerSecond: 999_000_000,
                              networkReceivedBytesPerSecond: 999_000_000, networkSentBytesPerSecond: 999_000_000),
                        .init(diskReadBytesPerSecond: 0.3, diskWriteBytesPerSecond: 9_949_999,
                              networkReceivedBytesPerSecond: 999_499, networkSentBytesPerSecond: 9_949_999_999),
                        .init(), .init(watts: 0, availableBytes: 0, cpuBusy: 0, gpuBusy: 0, aneActivity: 0),
                        .init(watts: 9.99, availableBytes: min(9.99, physicalGB) * gb, cpuBusy: 0.999, gpuBusy: 0.999, aneActivity: 0.999),
                        .init(watts: 10, availableBytes: min(10, physicalGB) * gb, cpuBusy: 1, gpuBusy: 1, aneActivity: 1),
                        .init(watts: 2000, availableBytes: physicalGB * gb, cpuBusy: 1, gpuBusy: 1, aneActivity: 1)]
                    for values in readings {
                        let text = formatter.text(for: metric, values: values)
                        XCTAssertLessThanOrEqual((text as NSString).size(withAttributes: attributes).width, reserved, text)
                    }
                }
            }
        }
    }

    func testOneCadenceAcrossPanelStatusAndWidgetCombinations() {
        for style in StatusReadoutStyle.allCases {
            let settings = StatusReadoutSettings(style: style)
            for panel in [false, true] {
                for widget in [false, true] {
                    for refresh in [1.0, 2.0, 5.0] {
                        let expected: Double? = panel || style != .iconOnly ? refresh : (widget ? 60 : nil)
                        XCTAssertEqual(SamplingCadence.interval(panelVisible: panel, statusReadout: settings.requiresSampling,
                                                                widgetInstalled: widget, refreshInterval: refresh), expected)
                    }
                    for card in [false, true] {
                        XCTAssertEqual(SamplingCadence.needsUsage(panelVisible: panel, usageCardVisible: card,
                                                                  statusUsage: settings.requiresUsage),
                                       [.twoLines, .twoLinesSix, .threeLinesSix].contains(style) || (panel && card))
                    }
                }
            }
        }
    }
}
