import SwiftUI

/**
 * 更多电池信息页 展示温度探头 健康度 循环次数及接口其余原始字段
 */
struct MoreBatteryInfoView: View {
    let sample: BatterySample?

    @State private var showRawFields = false

    var body: some View {
        List {
            Section("电池参数") {
                infoRow("电池编号", sample?.batteryNo ?? "")
                infoRow("电量", formatNumber(sample?.soc, digits: 0, suffix: "%"))
                infoRow("总电压", formatNumber(sample?.totalVoltage, digits: 2, suffix: " V"))
                infoRow("电流", formatNumber(sample?.current, digits: 2, suffix: " A"))
                infoRow("充电状态", sample?.chargeStatusText ?? "")
                infoRow("健康度", formatNumber(sample?.soh, digits: 0, suffix: "%"))
                infoRow("循环次数", formatNumber(sample?.cycles, digits: 0, suffix: ""))
            }

            Section("温度") {
                infoRow("环境温度", formatNumber(sample?.envTemp, digits: 1, suffix: " °C"))
                infoRow("MOS 温度", formatNumber(sample?.mosTemp, digits: 1, suffix: " °C"))
                ForEach(sample?.probeTemps ?? defaultProbes) { probe in
                    infoRow("探头 \(probe.id)", formatNumber(probe.value, digits: 1, suffix: " °C"))
                }
            }

            if let sample {
                Section("其余返回字段") {
                    DisclosureGroup("查看完整字段", isExpanded: $showRawFields) {
                        ForEach(sortedEntries(in: sample.detail, prefix: "detail"), id: \.key) { item in
                            rawRow(item.label, item.value)
                        }
                        ForEach(sortedEntries(in: sample.status, prefix: "status", skipCellList: true), id: \.key) { item in
                            rawRow(item.label, item.value)
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("更多电池信息")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var defaultProbes: [ProbeTemperature] {
        (1...4).map { ProbeTemperature(id: $0, value: nil) }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.primary)
            Spacer()
            Text(value)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func rawRow(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.primary)
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }

    private func formatNumber(_ value: Double?, digits: Int, suffix: String) -> String {
        guard let value else { return "" }
        if digits == 0 && value.rounded() == value {
            return "\(Int(value))\(suffix)"
        }
        return String(format: "%.\(digits)f%@", value, suffix)
    }

    private struct RawEntry {
        let key: String
        let label: String
        let value: String
    }

    private func sortedEntries(
        in dict: [String: JSONValue],
        prefix: String,
        skipCellList: Bool = false
    ) -> [RawEntry] {
        dict.keys.sorted().compactMap { key in
            if skipCellList && key == "cellVoltageList" { return nil }
            let text = dict[key]?.displayText ?? ""
            return RawEntry(key: "\(prefix).\(key)", label: key, value: text)
        }
    }
}
