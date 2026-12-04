import AppIntents
import SwiftUI
import WidgetKit

struct BatteryWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct BatteryWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> BatteryWidgetEntry {
        BatteryWidgetEntry(
            date: Date(),
            snapshot: WidgetSnapshot(
                batteryNo: "",
                soc: 76,
                chargeStatus: "0",
                voltage: 80.54,
                current: 0.00,
                maxCellVoltage: 4.029,
                minCellVoltage: 4.025,
                reportedAt: Date(),
                fetchedAt: Date(),
                lastFetchFailed: false
            )
        )
    }

    func getSnapshot(in context: Context, completion: @escaping (BatteryWidgetEntry) -> Void) {
        let snapshot = BatteryStorage.shared.loadWidgetSnapshot()
        completion(BatteryWidgetEntry(date: Date(), snapshot: snapshot ?? placeholder(in: context).snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BatteryWidgetEntry>) -> Void) {
        // 普通桌面重绘仅读取共享缓存 不发起后台轮询
        let entry = BatteryWidgetEntry(date: Date(), snapshot: BatteryStorage.shared.loadWidgetSnapshot())
        completion(Timeline(entries: [entry], policy: .never))
    }
}

struct BatteryWidgetView: View {
    let entry: BatteryWidgetEntry
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.widgetRenderingMode) private var renderingMode

    private static let textPrimary = Color(hex: 0xF8FCFF)
    private static let textMuted = Color(hex: 0xE8F5FF).opacity(0.82)
    private static let unitMuted = Color(hex: 0xE2F2FF).opacity(0.72)
    private static let greenTint = Color(hex: 0x46F3AE)
    private static let amberTint = Color(hex: 0xFFE18C)
    private static let normalRingBlue = Color(hex: 0x87CEFF)
    private static let lowChargePink = Color(hex: 0xFF95A1)
    private static let voltageIconTint = Color(hex: 0x9AD4FF)
    private static let currentIconTint = Color(hex: 0x75F4BC)
    private static let highCellTint = Color(hex: 0x9ED7FF)
    private static let lowCellTint = Color(hex: 0x78F3BD)

    private var isDarkAppearance: Bool {
        colorScheme == .dark
    }

    private var isFullColor: Bool {
        renderingMode == .fullColor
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
        .widgetURL(URL(string: "xiaohabattery://overview")!)
        .containerBackground(for: .widget) {
            liquidGlassBackground
        }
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
        let fraction = max(0, min(1, soc / 100.0))
        return VStack(spacing: 7) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(isDarkAppearance ? 0.15 : 0.20), lineWidth: 8.5)

                if hasData && fraction > 0 {
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(ringColor, style: StrokeStyle(lineWidth: 8.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: isFullColor ? ringColor.opacity(0.30) : .clear, radius: 5, x: 0, y: 0)
                        .widgetAccentable()
                }

                VStack(spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(hasData ? "\(Int(soc.rounded()))" : "—")
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("%")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .opacity(0.88)
                    }
                    .foregroundStyle(ringColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .widgetAccentable()

                    if isCharging {
                        Text("充电中")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Self.textPrimary)
                    }
                }
                .padding(.horizontal, 10)
            }
            .frame(width: 98, height: 98)

            Text(data == nil ? "—" : BatteryDateFormatter.widgetTime(data?.reportedAt))
                .font(.system(size: 13, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(data?.lastFetchFailed == true ? Self.amberTint : Self.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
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
                    .shadow(color: isFullColor ? Color.black.opacity(0.14) : .clear, radius: 6, x: 0, y: 3)
                    .frame(width: 42, height: 42)

                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Self.textPrimary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
 * 桌面小组件入口 注册中号液态玻璃样式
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
        .description("查看电量、总电压、电流与单体极值，支持桌面原地刷新。")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}
