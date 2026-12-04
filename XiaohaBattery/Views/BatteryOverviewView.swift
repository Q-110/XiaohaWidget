import SwiftUI

/**
 * 电池总览导航路径枚举
 */
enum OverviewRoute: Hashable {
    case history
    case moreInfo
}

/**
 * 首页与历史快照共用的核心内容区 包含 2x2 总览 20 串单体网格 时间与更多信息入口
 */
struct BatterySnapshotContent: View {
    let sample: BatterySample?
    let isHistorical: Bool
    var onTapMoreInfo: (() -> Void)?

    private let overviewColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        let readings = sample?.cells ?? CellReadings(list: [], high: nil, low: nil, deltaMV: nil, highIndices: [], lowIndices: [])

        VStack(spacing: 16) {
            LazyVGrid(columns: overviewColumns, spacing: 12) {
                metricCard(
                    title: "电量",
                    value: sample?.soc.map { String(Int($0.rounded())) } ?? "",
                    unit: sample?.soc == nil ? "" : "%",
                    charging: sample?.isCharging == true
                )
                metricCard(
                    title: "总电压",
                    value: sample?.totalVoltage.map { String(format: "%.2f", $0) } ?? "",
                    unit: sample?.totalVoltage == nil ? "" : "V"
                )
                metricCard(
                    title: "电流",
                    value: sample?.current.map { String(format: "%.2f", $0) } ?? "",
                    unit: sample?.current == nil ? "" : "A"
                )
                metricCard(
                    title: "压差",
                    value: readings.deltaMV.map(String.init) ?? "",
                    unit: readings.deltaMV == nil ? "" : "mV"
                )
            }

            CellVoltageGridView(cells: readings)

            VStack(spacing: 0) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("电池上报时间")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(BatteryDateFormatter.detailTime(sample?.reportedDate))
                            .font(.footnote.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .frame(minHeight: 16, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .trailing, spacing: 3) {
                        Text("本机读取时间")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(BatteryDateFormatter.detailTime(sample?.fetchedDate))
                            .font(.footnote.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .frame(minHeight: 16, alignment: .trailing)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(14)

                Divider()
                    .padding(.leading, 14)

                if isHistorical {
                    NavigationLink {
                        MoreBatteryInfoView(sample: sample)
                    } label: {
                        moreInfoRowLabel
                    }
                    .buttonStyle(.plain)
                } else if let onTapMoreInfo {
                    Button(action: onTapMoreInfo) {
                        moreInfoRowLabel
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var moreInfoRowLabel: some View {
        HStack {
            Text("更多电池信息")
                .font(.body)
                .foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    private func metricCard(
        title: String,
        value: String,
        unit: String,
        charging: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if charging {
                    Label("充电中", systemImage: "bolt.fill")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                        .labelStyle(.titleAndIcon)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 30, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/**
 * 电池总览主页面 底部固定左手单手刷新与骑行采集按钮
 */
struct BatteryOverviewView: View {
    @ObservedObject var viewModel: BatteryViewModel
    @Binding var navigationPath: NavigationPath

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ScrollView {
                VStack(spacing: 16) {
                    if !viewModel.hasConfiguredSession {
                        Button {
                            viewModel.isPresentingSetup = true
                        } label: {
                            HStack {
                                Image(systemName: "key.fill")
                                    .foregroundStyle(Color.accentColor)
                                Text("导入小哈凭证")
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(14)
                            .background(Color(.secondarySystemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    BatterySnapshotContent(
                        sample: viewModel.latestSample,
                        isHistorical: false,
                        onTapMoreInfo: {
                            navigationPath.append(OverviewRoute.moreInfo)
                        }
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("电池总览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        viewModel.isPresentingSetup = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("账号与配置")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("采集记录") {
                        navigationPath.append(OverviewRoute.history)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomActionBar
            }
            .navigationDestination(for: OverviewRoute.self) { route in
                switch route {
                case .history:
                    RideHistoryView()
                case .moreInfo:
                    MoreBatteryInfoView(sample: viewModel.latestSample)
                }
            }
            .sheet(isPresented: $viewModel.isPresentingSetup) {
                AccountSetupSheet(viewModel: viewModel)
            }
            .onAppear {
                viewModel.onInitialAppear()
            }
        }
    }

    private var bottomActionBar: some View {
        VStack(spacing: 8) {
            if viewModel.isRecording || viewModel.errorMessage != nil {
                HStack(spacing: 8) {
                    if viewModel.isRecording {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color.red)
                                .frame(width: 8, height: 8)
                            Text("采集中 · 已存 \(viewModel.recordedSampleCount) 条")
                                .font(.caption.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 4)
                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.red)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .padding(.horizontal, 4)
            }

            HStack(spacing: 12) {
                Button {
                    viewModel.manualRefresh()
                } label: {
                    HStack(spacing: 6) {
                        if viewModel.isRefreshing {
                            ProgressView()
                                .tint(.white)
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.body.weight(.semibold))
                        }
                        Text("手动刷新")
                            .font(.body.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color.accentColor)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.toggleRecording()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: viewModel.isRecording ? "stop.fill" : "record.circle")
                            .font(.body.weight(.semibold))
                        Text(viewModel.isRecording ? "结束采集" : "开始采集")
                            .font(.body.weight(.semibold))
                    }
                    .foregroundStyle(viewModel.isRecording ? Color.white : Color.primary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(viewModel.isRecording ? Color.red : Color(.secondarySystemFill))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Divider()
        }
    }
}
