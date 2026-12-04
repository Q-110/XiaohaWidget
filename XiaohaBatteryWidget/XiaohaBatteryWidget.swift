import AppIntents
import SwiftUI
import WidgetKit

struct BatteryWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct BatteryWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BatteryWidgetEntry {
        var sampleCells = Array<Double?>(repeating: 4.027, count: 20)
        sampleCells[2] = 4.029
        sampleCells[13] = 4.025
        let readings = CellReadings(
            list: sampleCells,
            high: 4.029,
            low: 4.025,
            deltaMV: 4,
            highIndices: [3],
            lowIndices: [14]
        )
        return BatteryWidgetEntry(
            date: Date(),
            snapshot: WidgetSnapshot(
                batteryNo: "",
                soc: 76,
                chargeStatus: "0",
                voltage: 80.54,
                current: 0.00,
                maxCellVoltage: 4.029,
                minCellVoltage: 4.025,
                cellReadings: readings,
                reportedAt: Date(),
                fetchedAt: Date(),
                lastFetchFailed: false
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (BatteryWidgetEntry) -> Void) {
        let snapshot = loadCurrentSnapshot()
        completion(BatteryWidgetEntry(date: Date(), snapshot: snapshot ?? placeholder(in: context).snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BatteryWidgetEntry>) -> Void) {
        // 普通桌面重绘仅读取共享缓存 不发起后台轮询
        let entry = BatteryWidgetEntry(date: Date(), snapshot: loadCurrentSnapshot())
        completion(Timeline(entries: [entry], policy: .never))
    }

    private func loadCurrentSnapshot() -> WidgetSnapshot? {
        let storage = BatteryStorage.shared
        guard let snapshot = storage.loadWidgetSnapshot() else { return nil }
        if snapshot.cellReadings != nil {
            return snapshot
        }
        // 兼容升级前旧快照 大号小组件首次渲染时从最新完整采样补齐 20 串读数
        guard snapshot.maxCellVoltage != nil,
              let latest = storage.loadLatestSample(),
              snapshot.batteryNo.isEmpty || latest.batteryNo == nil || latest.batteryNo == snapshot.batteryNo else {
            return snapshot
        }
        return snapshot.withCellReadings(latest.cells)
    }
}

struct BatteryWidgetView: View {
    let entry: BatteryWidgetEntry
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.widgetFamily) private var family

    private static let textPrimary = Color(hex: 0xF8FCFF)
    private static let textMuted = Color(hex: 0xE8F5FF).opacity(0.82)
    private static let unitMuted = Color(hex: 0xE2F2FF).opacity(0.72)
    private static let greenTint = Color(hex: 0x46F3AE)
    private static let amberTint = Color(hex: 0xFFE18C)
    private static let normalRingBlue = Color(hex: 0x87CEFF)
    private static let lowChargePink = Color(hex: 0xFF95A1)
    private static let voltageIconTint = Color(hex: 0x9AD4FF)
    private static let currentIconTint = Color(hex: 0x75F4BC)
    private static let deltaIconTint = Color(hex: 0xFFD485)
    private static let highCellTint = Color(hex: 0x9ED7FF)
    private static let lowCellTint = Color(hex: 0x78F3BD)
    private static let highCellAccentBlue = Color(hex: 0xFFBE66)
    private static let highCellAccentDark = Color(hex: 0xFFB340)
    private static let highCellFillBlue = Color(hex: 0xFFA83E).opacity(0.24)
    private static let highCellFillDark = Color(hex: 0xFF9F0A).opacity(0.20)
    private static let highCellStrokeBlue = Color(hex: 0xFFC26C).opacity(0.62)
    private static let highCellStrokeDark = Color(hex: 0xFFB340).opacity(0.52)
    private static let lowCellAccentBlue = Color(hex: 0x7CE4FF)
    private static let lowCellAccentDark = Color(hex: 0x64D2FF)
    private static let lowCellFillBlue = Color(hex: 0x5CCEFF).opacity(0.22)
    private static let lowCellFillDark = Color(hex: 0x64D2FF).opacity(0.18)
    private static let lowCellStrokeBlue = Color(hex: 0x84E0FF).opacity(0.60)
    private static let lowCellStrokeDark = Color(hex: 0x64D2FF).opacity(0.48)

    private var isDarkAppearance: Bool {
        colorScheme == .dark
    }

    private var isFullColor: Bool {
        renderingMode == .fullColor
    }

    private var highCellAccent: Color {
        isDarkAppearance ? Self.highCellAccentDark : Self.highCellAccentBlue
    }

    private var lowCellAccent: Color {
        isDarkAppearance ? Self.lowCellAccentDark : Self.lowCellAccentBlue
    }

    var body: some View {
        let data = entry.snapshot
        let soc = data?.soc ?? 0
        let hasData = data?.soc != nil
        let isCharging = data?.isCharging == true
        let ringColor: Color = {
            guard hasData else { return Self.textMuted }
            if isCharging {
                return soc <= 20 ? Self.lowChargePink : Self.greenTint
            }
            return Self.normalRingBlue
        }()

        Group {
            switch family {
            case .systemSmall:
                smallWidgetBody(data: data, soc: soc, hasData: hasData, isCharging: isCharging, ringColor: ringColor)
            case .systemLarge:
                largeWidgetBody(data: data, soc: soc, hasData: hasData, isCharging: isCharging, ringColor: ringColor)
            default:
                mediumWidgetBody(data: data, soc: soc, hasData: hasData, isCharging: isCharging, ringColor: ringColor)
            }
        }
        .widgetURL(URL(string: "xiaohabattery://overview")!)
        .containerBackground(for: .widget) {
            liquidGlassBackground
        }
    }

    private func smallWidgetBody(
        data: WidgetSnapshot?,
        soc: Double,
        hasData: Bool,
        isCharging: Bool,
        ringColor: Color
    ) -> some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                batteryRing(
                    soc: soc,
                    hasData: hasData,
                    isCharging: isCharging,
                    ringColor: ringColor,
                    diameter: 80,
                    lineWidth: 7.5,
                    valueFontSize: 22,
                    percentFontSize: 13.5,
                    chargingFontSize: 9
                )

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    smallMetricItem(
                        symbol: "bolt.circle.fill",
                        tint: Self.voltageIconTint,
                        value: formatValue(data?.voltage, digits: 2),
                        unit: "V"
                    )
                    Rectangle()
                        .fill(Color.white.opacity(isDarkAppearance ? 0.18 : 0.30))
                        .frame(width: 1, height: 11)
                    smallMetricItem(
                        symbol: "powerplug.fill",
                        tint: Self.currentIconTint,
                        value: formatValue(data?.current, digits: 2),
                        unit: "A"
                    )
                }

                Spacer(minLength: 4)

                timeLabel(data: data, fontSize: 11)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 10)
            .padding(.top, 12)
            .padding(.bottom, 10)

            compactGlassRefreshButton(size: 28, iconSize: 12.5)
                .padding(.top, 10)
                .padding(.trailing, 10)
        }
    }

    private func mediumWidgetBody(
        data: WidgetSnapshot?,
        soc: Double,
        hasData: Bool,
        isCharging: Bool,
        ringColor: Color
    ) -> some View {
        HStack(spacing: 12) {
            leftRingColumn(data: data, soc: soc, hasData: hasData, isCharging: isCharging, ringColor: ringColor)
                .frame(width: 118)

            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    glassMetricTile(
                        symbol: "bolt.circle.fill",
                        tint: Self.voltageIconTint,
                        value: formatValue(data?.voltage, digits: 2),
                        unit: "V"
                    )
                    glassMetricTile(
                        symbol: "powerplug.fill",
                        tint: Self.currentIconTint,
                        value: formatValue(data?.current, digits: 2),
                        unit: "A"
                    )
                }

                HStack(spacing: 8) {
                    glassCellRangeTile(maxCell: data?.maxCellVoltage, minCell: data?.minCellVoltage)
                    glassRefreshTile
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func largeWidgetBody(
        data: WidgetSnapshot?,
        soc: Double,
        hasData: Bool,
        isCharging: Bool,
        ringColor: Color
    ) -> some View {
        let readings = data?.resolvedCellReadings ?? CellReadings(
            list: [],
            high: nil,
            low: nil,
            deltaMV: nil,
            highIndices: [],
            lowIndices: []
        )

        return VStack(spacing: 8) {
            HStack(spacing: 11) {
                batteryRing(
                    soc: soc,
                    hasData: hasData,
                    isCharging: isCharging,
                    ringColor: ringColor,
                    diameter: 68,
                    lineWidth: 6.5,
                    valueFontSize: 18.5,
                    percentFontSize: 11.5,
                    chargingFontSize: 8.5
                )

                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        timeLabel(data: data, fontSize: 11.5)
                        Spacer(minLength: 8)
                        compactGlassRefreshButton(size: 26, iconSize: 12)
                    }

                    Spacer(minLength: 4)

                    HStack(alignment: .bottom, spacing: 6) {
                        largeHeaderMetric(
                            symbol: "bolt.circle.fill",
                            tint: Self.voltageIconTint,
                            label: "总电压",
                            value: formatValue(data?.voltage, digits: 2),
                            unit: "V"
                        )
                        largeHeaderMetric(
                            symbol: "powerplug.fill",
                            tint: Self.currentIconTint,
                            label: "电流",
                            value: formatValue(data?.current, digits: 2),
                            unit: "A"
                        )
                        largeHeaderMetric(
                            symbol: "arrow.up.arrow.down",
                            tint: Self.deltaIconTint,
                            label: "压差",
                            value: readings.deltaMV.map(String.init),
                            unit: "mV"
                        )
                    }
                }
                .frame(height: 68)
            }

            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(isDarkAppearance ? 0.02 : 0.04), location: 0.0),
                    .init(color: Color.white.opacity(isDarkAppearance ? 0.18 : 0.30), location: 0.5),
                    .init(color: Color.white.opacity(isDarkAppearance ? 0.02 : 0.04), location: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 1)

            HStack(spacing: 7) {
                largeExtremePill(
                    label: "最高",
                    slots: formatSlotIndices(readings.highIndices),
                    value: formatValue(readings.high, digits: 3),
                    accent: highCellAccent,
                    isAllEqual: readings.isAllEqual
                )
                largeExtremePill(
                    label: "最低",
                    slots: formatSlotIndices(readings.lowIndices),
                    value: formatValue(readings.low, digits: 3),
                    accent: lowCellAccent,
                    isAllEqual: readings.isAllEqual
                )
            }
            .frame(height: 27)

            VStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { row in
                    HStack(spacing: 6) {
                        ForEach(0..<4, id: \.self) { col in
                            largeCellTile(index: row * 4 + col + 1, readings: readings)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
    }

    private var liquidGlassBackground: some View {
        ZStack {
            if isDarkAppearance {
                LinearGradient(
                    stops: [
                        .init(color: Color(hex: 0x21314C), location: 0.0),
                        .init(color: Color(hex: 0x152238), location: 0.48),
                        .init(color: Color(hex: 0x0E1626), location: 1.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            } else {
                LinearGradient(
                    stops: [
                        .init(color: Color(hex: 0x5797D8), location: 0.0),
                        .init(color: Color(hex: 0x3375BC), location: 0.38),
                        .init(color: Color(hex: 0x1F569C), location: 0.78),
                        .init(color: Color(hex: 0x2F70B5), location: 1.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }

            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(isDarkAppearance ? 0.12 : 0.22), location: 0.0),
                    .init(color: Color(hex: 0xA0D4FF).opacity(isDarkAppearance ? 0.05 : 0.10), location: 0.45),
                    .init(color: Color(hex: 0x0B244D).opacity(isDarkAppearance ? 0.28 : 0.20), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [
                    Color.white.opacity(isDarkAppearance ? 0.14 : 0.26),
                    Color.clear
                ],
                center: UnitPoint(x: 0.18, y: 0.0),
                startRadius: 4,
                endRadius: 190
            )

            ContainerRelativeShape()
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(color: Color.white.opacity(isDarkAppearance ? 0.32 : 0.54), location: 0.0),
                            .init(color: Color.white.opacity(isDarkAppearance ? 0.12 : 0.22), location: 0.48),
                            .init(color: Color.white.opacity(isDarkAppearance ? 0.18 : 0.30), location: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        }
    }

    private func leftRingColumn(
        data: WidgetSnapshot?,
        soc: Double,
        hasData: Bool,
        isCharging: Bool,
        ringColor: Color
    ) -> some View {
        VStack(spacing: 7) {
            batteryRing(
                soc: soc,
                hasData: hasData,
                isCharging: isCharging,
                ringColor: ringColor,
                diameter: 98,
                lineWidth: 8.5,
                valueFontSize: 27,
                percentFontSize: 16.5,
                chargingFontSize: 10.5
            )

            timeLabel(data: data, fontSize: 13)
        }
    }

    private func batteryRing(
        soc: Double,
        hasData: Bool,
        isCharging: Bool,
        ringColor: Color,
        diameter: CGFloat,
        lineWidth: CGFloat,
        valueFontSize: CGFloat,
        percentFontSize: CGFloat,
        chargingFontSize: CGFloat
    ) -> some View {
        let fraction = max(0, min(1, soc / 100.0))
        return ZStack {
            Circle()
                .stroke(Color.white.opacity(isDarkAppearance ? 0.15 : 0.20), lineWidth: lineWidth)

            if hasData && fraction > 0 {
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: isFullColor ? ringColor.opacity(0.30) : .clear, radius: 5, x: 0, y: 0)
                    .widgetAccentable()
            }

            VStack(spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text(hasData ? "\(Int(soc.rounded()))" : "—")
                        .font(.system(size: valueFontSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    Text("%")
                        .font(.system(size: percentFontSize, weight: .bold, design: .rounded))
                        .opacity(0.88)
                }
                .foregroundStyle(ringColor)
                .lineLimit(1)
                .minimumScaleFactor(0.70)
                .widgetAccentable()

                if isCharging {
                    Text("充电中")
                        .font(.system(size: chargingFontSize, weight: .semibold))
                        .foregroundStyle(Self.textPrimary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, lineWidth + 2)
        }
        .frame(width: diameter, height: diameter)
    }

    private func timeLabel(data: WidgetSnapshot?, fontSize: CGFloat) -> some View {
        Text(data == nil ? "—" : BatteryDateFormatter.widgetTime(data?.reportedAt))
            .font(.system(size: fontSize, weight: data?.lastFetchFailed == true ? .semibold : .medium))
            .monospacedDigit()
            .foregroundStyle(data?.lastFetchFailed == true ? Self.amberTint : Self.textMuted)
            .lineLimit(1)
            .minimumScaleFactor(0.82)
    }

    private func smallMetricItem(symbol: String, tint: Color, value: String?, unit: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .widgetAccentable()

            HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                Text(value ?? "—")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Self.textPrimary)
                if value != nil {
                    Text(unit)
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Self.unitMuted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.72)
        }
    }

    private func largeHeaderMetric(
        symbol: String,
        tint: Color,
        label: String,
        value: String?,
        unit: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(tint)
                    .widgetAccentable()
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Self.textMuted)
            }
            .lineLimit(1)

            HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                Text(value ?? "—")
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Self.textPrimary)
                if value != nil {
                    Text(unit)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Self.unitMuted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func largeExtremePill(
        label: String,
        slots: String,
        value: String?,
        accent: Color,
        isAllEqual: Bool
    ) -> some View {
        HStack(spacing: 4) {
            HStack(spacing: 4) {
                Circle()
                    .fill(isAllEqual ? Color(hex: 0xE2F2FF).opacity(0.42) : accent)
                    .frame(width: 6, height: 6)
                    .widgetAccentable()
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Self.textMuted)
                if !slots.isEmpty {
                    Text(slots)
                        .font(.system(size: 10.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(accent)
                        .widgetAccentable()
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.74)

            Spacer(minLength: 4)

            HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                Text(value ?? "—")
                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Self.textPrimary)
                if value != nil {
                    Text("V")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(Self.unitMuted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.80)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.white.opacity(isDarkAppearance ? 0.07 : 0.11))
        .overlay {
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.white.opacity(isDarkAppearance ? 0.13 : 0.18), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private func largeCellTile(index: Int, readings: CellReadings) -> some View {
        let voltage = readings.voltage(at: index)
        let highlight = readings.highlight(at: index)
        let fillColor: Color
        let strokeColor: Color
        let accentColor: Color
        let badgeText: String?

        switch highlight {
        case .highest:
            fillColor = isDarkAppearance ? Self.highCellFillDark : Self.highCellFillBlue
            strokeColor = isDarkAppearance ? Self.highCellStrokeDark : Self.highCellStrokeBlue
            accentColor = highCellAccent
            badgeText = "最高"
        case .lowest:
            fillColor = isDarkAppearance ? Self.lowCellFillDark : Self.lowCellFillBlue
            strokeColor = isDarkAppearance ? Self.lowCellStrokeDark : Self.lowCellStrokeBlue
            accentColor = lowCellAccent
            badgeText = "最低"
        case .normal:
            fillColor = Color.white.opacity(isDarkAppearance ? 0.065 : 0.10)
            strokeColor = Color.white.opacity(isDarkAppearance ? 0.10 : 0.15)
            accentColor = Color(hex: 0xE2F2FF).opacity(isDarkAppearance ? 0.56 : 0.68)
            badgeText = nil
        }

        return VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 2) {
                Text(String(format: "%02d", index))
                    .font(.system(size: 9.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(accentColor)
                Spacer(minLength: 2)
                if let badgeText {
                    Text(badgeText)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(accentColor)
                        .widgetAccentable()
                }
            }
            .lineLimit(1)

            Spacer(minLength: 0)

            if let voltage {
                HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                    Text(String(format: "%.3f", voltage))
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Self.textPrimary)
                    Text("V")
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Self.unitMuted)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(fillColor)
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(strokeColor, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func compactGlassRefreshButton(size: CGFloat, iconSize: CGFloat) -> some View {
        Button(intent: RefreshBatteryIntent()) {
            glassRefreshCircle(size: size, iconSize: iconSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func glassRefreshCircle(size: CGFloat, iconSize: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isDarkAppearance ? 0.16 : 0.24),
                            Color.white.opacity(isDarkAppearance ? 0.08 : 0.12)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay {
                    Circle()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(isDarkAppearance ? 0.34 : 0.52),
                                    Color.white.opacity(isDarkAppearance ? 0.14 : 0.20)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1
                        )
                }
                .shadow(color: isFullColor ? Color.black.opacity(0.14) : .clear, radius: 5, x: 0, y: 2)
                .frame(width: size, height: size)

            Image(systemName: "arrow.clockwise")
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(Self.textPrimary)
        }
    }

    private func glassMetricTile(symbol: String, tint: Color, value: String?, unit: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .widgetAccentable()

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value ?? "—")
                    .font(.system(size: 17.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Self.textPrimary)
                if value != nil {
                    Text(unit)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Self.unitMuted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func glassCellRangeTile(maxCell: Double?, minCell: Double?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            cellLine(symbol: "arrow.up", tint: Self.highCellTint, value: maxCell)
            cellLine(symbol: "arrow.down", tint: Self.lowCellTint, value: minCell)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cellLine(symbol: String, tint: Color, value: Double?) -> some View {
        let formatted = formatValue(value, digits: 3)
        return HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(tint)
                .widgetAccentable()

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(formatted ?? "—")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Self.textPrimary)
                if formatted != nil {
                    Text("V")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(Self.unitMuted)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.78)
        }
    }

    private var glassRefreshTile: some View {
        Button(intent: RefreshBatteryIntent()) {
            glassRefreshCircle(size: 42, iconSize: 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func formatSlotIndices(_ indices: [Int]) -> String {
        guard !indices.isEmpty else { return "" }
        return "\(indices.map(String.init).joined(separator: "、"))串"
    }

    private func formatValue(_ value: Double?, digits: Int) -> String? {
        guard let value else { return nil }
        return String(format: "%.\(digits)f", value)
    }
}

private extension Color {
    init(hex: UInt32) {
        let red = Double((hex >> 16) & 0xFF) / 255.0
        let green = Double((hex >> 8) & 0xFF) / 255.0
        let blue = Double(hex & 0xFF) / 255.0
        self.init(red: red, green: green, blue: blue)
    }
}

/**
 * 桌面小组件入口 支持小号 中号与大号液态玻璃样式
 */
@main
struct XiaohaBatteryWidgetBundle: WidgetBundle {
    var body: some Widget {
        XiaohaBatteryWidget()
    }
}

struct XiaohaBatteryWidget: Widget {
    let kind = "XiaohaBatteryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BatteryWidgetProvider()) { entry in
            BatteryWidgetView(entry: entry)
        }
        .configurationDisplayName("小哈智电")
        .description("提供小、中、大三种液态玻璃样式，查看电量、电压、电流与 20 串单体并支持原地刷新。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
