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

    private static let textWhite = Color(hex: 0xF8FCFF)
    private static let textMuted = Color(hex: 0xC2DBF3)
    private static let greenTint = Color(hex: 0x42F0AB)
    private static let amberTint = Color(hex: 0xFFE29D)
    private static let normalRingBlue = Color(hex: 0x7EC8FF)
    private static let lowChargePink = Color(hex: 0xFF939E)
    private static let voltageIconTint = Color(hex: 0x8BC9FF)
    private static let currentIconTint = Color(hex: 0x79F0B4)
    private static let highCellTint = Color(hex: 0x8AD3FF)
    private static let lowCellTint = Color(hex: 0x79F0B4)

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

        HStack(spacing: 14) {
            leftRingColumn(data: data, soc: soc, hasData: hasData, isCharging: isCharging, ringColor: ringColor)
                .frame(width: 122)

            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    transparentMetricTile(
                        symbol: "bolt.circle.fill",
                        tint: Self.voltageIconTint,
                        value: formatNumber(data?.voltage, digits: 2, unit: " V")
                    )
                    transparentMetricTile(
                        symbol: "powerplug.fill",
                        tint: Self.currentIconTint,
                        value: formatNumber(data?.current, digits: 2, unit: " A")
                    )
                }

                HStack(spacing: 6) {
                    transparentCellRangeTile(maxCell: data?.maxCellVoltage, minCell: data?.minCellVoltage)
                    transparentRefreshTile
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .widgetURL(URL(string: "xiaohabattery://overview")!)
        .containerBackground(for: .widget) {
            LinearGradient(
                stops: [
                    .init(color: Color(hex: 0x3476BF), location: 0.0),
                    .init(color: Color(hex: 0x19569A), location: 0.34),
                    .init(color: Color(hex: 0x103F80), location: 0.72),
                    .init(color: Color(hex: 0x2264A8), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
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
        return VStack(spacing: 5) {
            ZStack {
                Circle()
                    .stroke(Color(hex: 0xC5E6FF).opacity(0.21), lineWidth: 9.5)

                if hasData && fraction > 0 {
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(ringColor, style: StrokeStyle(lineWidth: 9.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }

                VStack(spacing: 1) {
                    Text(hasData ? "\(Int(soc.rounded()))%" : "—%")
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ringColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)

                    if isCharging {
                        Text("充电中")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(Self.textWhite)
                    }
                }
                .padding(.horizontal, 10)
            }
            .frame(width: 96, height: 96)

            Text(data == nil ? "—" : BatteryDateFormatter.widgetTime(data?.reportedAt))
                .font(.system(size: 15, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(data?.lastFetchFailed == true ? Self.amberTint : Self.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    private func transparentMetricTile(symbol: String, tint: Color, value: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
            Text(value)
                .font(.system(size: 17, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Self.textWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func transparentCellRangeTile(maxCell: Double?, minCell: Double?) -> some View {
        VStack(spacing: 4) {
            cellLine(symbol: "arrow.up", tint: Self.highCellTint, value: maxCell)
            cellLine(symbol: "arrow.down", tint: Self.lowCellTint, value: minCell)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func cellLine(symbol: String, tint: Color, value: Double?) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(tint)
            Text(formatNumber(value, digits: 3, unit: " V"))
                .font(.system(size: 14, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Self.textWhite)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private var transparentRefreshTile: some View {
        Button(intent: RefreshBatteryIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Self.textWhite)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func formatNumber(_ value: Double?, digits: Int, unit: String) -> String {
        guard let value else { return "—" }
        return String(format: "%.\(digits)f%@", value, unit)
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
 * 桌面小组件入口 仅注册中号透明四格样式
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
