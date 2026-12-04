import SwiftUI
import UniformTypeIdentifiers

/**
 * 骑行采集记录列表 支持按次查看样本与导入 Scriptable 旧记录目录
 */
struct RideHistoryView: View {
    private let storage = BatteryStorage.shared

    @State private var rides: [RideSessionSummary] = []
    @State private var isImporting = false
    @State private var importFeedback: String?

    var body: some View {
        List {
            ForEach(rides) { ride in
                NavigationLink {
                    RideSamplesView(ride: ride)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(BatteryDateFormatter.fullTime(ride.startedAt).isEmpty ? ride.id : BatteryDateFormatter.fullTime(ride.startedAt))
                                .font(.body.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                        }
                        Spacer()
                        Text("\(ride.sampleCount) 条")
                            .font(.subheadline)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                }
            }
            .onDelete(perform: deleteRides)
        }
        .listStyle(.insetGrouped)
        .navigationTitle("采集记录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("导入") {
                    isImporting = true
                }
            }
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.folder, .json],
            allowsMultipleSelection: true
        ) { result in
            handleImport(result)
        }
        .alert("导入结果", isPresented: Binding(
            get: { importFeedback != nil },
            set: { if !$0 { importFeedback = nil } }
        )) {
            Button("好", role: .cancel) { importFeedback = nil }
        } message: {
            Text(importFeedback ?? "")
        }
        .onAppear {
            reloadRides()
        }
    }

    private func reloadRides() {
        rides = storage.listRides()
    }

    private func deleteRides(at offsets: IndexSet) {
        for index in offsets {
            storage.deleteRide(id: rides[index].id)
        }
        reloadRides()
    }

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            do {
                let count = try storage.importScriptableItems(from: urls)
                reloadRides()
                importFeedback = count > 0 ? "已导入 \(count) 条样本" : "未在所选位置找到有效样本"
            } catch {
                importFeedback = "导入失败 · \(error.localizedDescription)"
            }
        case .failure(let error):
            importFeedback = "无法打开所选文件 · \(error.localizedDescription)"
        }
    }
}

/**
 * 单次骑行内的样本时间线 列表右侧直接标出每次采样的压差
 */
struct RideSamplesView: View {
    let ride: RideSessionSummary
    private let storage = BatteryStorage.shared

    @State private var sampleIDs: [String] = []
    @State private var loadedLimit = 60

    var body: some View {
        List {
            ForEach(Array(sampleIDs.prefix(loadedLimit)), id: \.self) { sampleID in
                if let sample = storage.loadSample(rideID: ride.id, sampleID: sampleID) {
                    NavigationLink {
                        HistoricalSampleView(sample: sample)
                    } label: {
                        sampleRow(sample)
                    }
                }
            }
            if sampleIDs.count > loadedLimit {
                Button("加载更多") {
                    loadedLimit += 60
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(BatteryDateFormatter.detailTime(ride.startedAt).isEmpty ? ride.id : BatteryDateFormatter.detailTime(ride.startedAt))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            sampleIDs = storage.listSampleIDs(inRide: ride.id)
        }
    }

    private func sampleRow(_ sample: BatterySample) -> some View {
        let readings = sample.cells
        return HStack {
            Text(BatteryDateFormatter.detailTime(sample.fetchedDate))
                .font(.body)
                .monospacedDigit()
                .foregroundStyle(.primary)
            Spacer()
            if let current = sample.current {
                Text(String(format: "%.2f A", current))
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            if let delta = readings.deltaMV {
                Text("\(delta) mV")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .frame(minWidth: 56, alignment: .trailing)
            }
        }
    }
}

/**
 * 历史样本详情页 复用首页四项总览与单体高亮样式
 */
struct HistoricalSampleView: View {
    let sample: BatterySample

    var body: some View {
        ScrollView {
            BatterySnapshotContent(sample: sample, isHistorical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(BatteryDateFormatter.detailTime(sample.fetchedDate))
        .navigationBarTitleDisplayMode(.inline)
    }
}
