import SwiftUI

/**
 * 20 串单体电压 4 列网格视图 突出最高暖橙与最低蓝色单体 并保持缺值原位
 */
struct CellVoltageGridView: View {
    let cells: CellReadings
    var reportedTimeText: String = ""

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("单体电压")
                    .font(.headline)
                    .foregroundStyle(.primary)
                Spacer(minLength: 8)
                if !reportedTimeText.isEmpty {
                    Text(reportedTimeText)
                        .font(.footnote.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 4)

            VStack(spacing: 12) {
                HStack(spacing: 12) {
                    extremeSummary(
                        label: "最高",
                        voltage: cells.high,
                        indices: cells.highIndices,
                        tint: .orange
                    )
                    Divider()
                        .frame(height: 28)
                    extremeSummary(
                        label: "最低",
                        voltage: cells.low,
                        indices: cells.lowIndices,
                        tint: .blue
                    )
                }

                Divider()

                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(1...cells.slotCount, id: \.self) { index in
                        cellTile(index: index)
                    }
                }
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private func extremeSummary(
        label: String,
        voltage: Double?,
        indices: [Int],
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Circle()
                    .fill(cells.isAllEqual ? Color(.tertiaryLabel) : tint)
                    .frame(width: 7, height: 7)
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                if !indices.isEmpty {
                    Text("第 \(indices.map(String.init).joined(separator: "、")) 串")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }

            Text(voltage.map { String(format: "%.3f V", $0) } ?? "")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .frame(minHeight: 18, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cellTile(index: Int) -> some View {
        let voltage = cells.voltage(at: index)
        let highlight = cells.highlight(at: index)

        let fillColor: Color
        let strokeColor: Color
        let badgeText: String?
        let accentColor: Color

        switch highlight {
        case .highest:
            fillColor = Color.orange.opacity(0.14)
            strokeColor = Color.orange.opacity(0.40)
            badgeText = "最高"
            accentColor = .orange
        case .lowest:
            fillColor = Color.blue.opacity(0.14)
            strokeColor = Color.blue.opacity(0.40)
            badgeText = "最低"
            accentColor = .blue
        case .normal:
            fillColor = Color(.tertiarySystemFill)
            strokeColor = .clear
            badgeText = nil
            accentColor = .secondary
        }

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 2) {
                Text(String(format: "%02d", index))
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(highlight == .normal ? Color.secondary : accentColor)
                Spacer(minLength: 2)
                if let badgeText {
                    Text(badgeText)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(accentColor)
                }
            }

            Text(voltage.map { String(format: "%.3f V", $0) } ?? "")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 8)
        .background(fillColor)
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(strokeColor, lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
