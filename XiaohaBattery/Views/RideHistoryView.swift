import SwiftUI
import UniformTypeIdentifiers

/**
 * 骑行采集记录列表 支持左滑删除 多选批量删除 清空全部与导入 Scriptable 旧记录目录
 */
struct RideHistoryView: View {
    @ObservedObject var viewModel: BatteryViewModel
    private let storage = BatteryStorage.shared

    private enum PendingDeleteAction {
        case clearAll
        case batch(Set<String>)
    }

    @State private var rides: [RideSessionSummary] = []
    @State private var editMode: EditMode = .inactive
    @State private var selectedRideIDs: Set<String> = []
    @State private var pendingDeleteAction: PendingDeleteAction?
    @State private var isImporting = false
    @State private var importFeedback: String?

    private var isEditing: Bool {
        editMode.isEditing
    }

    private var allRidesSelected: Bool {
        !rides.isEmpty && selectedRideIDs.count == rides.count
    }

    var body: some View {
        List(selection: $selectedRideIDs) {
            ForEach(rides) { ride in
                NavigationLink {
                    RideSamplesView(ride: ride, viewModel: viewModel) {
                        reloadRides()
                    }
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
        .environment(\.editMode, $editMode)
        .navigationTitle("采集记录")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isEditing)
        .toolbar {
            if isEditing {
                ToolbarItem(placement: .topBarLeading) {
                    Button(allRidesSelected ? "取消全选" : "全选") {
                        if allRidesSelected {
                            selectedRideIDs.removeAll()
                        } else {
                            selectedRideIDs = Set(rides.map(\.id))
                        }
                    }
                }
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if isEditing {
                    Button("完成") {
                        withAnimation {
                            selectedRideIDs.removeAll()
                            editMode = .inactive
                        }
                    }
                    .fontWeight(.semibold)
                } else {
                    if !rides.isEmpty {
                        Button("编辑") {
                            withAnimation {
                                selectedRideIDs.removeAll()
                                editMode = .active
                            }
                        }
                    }
                    Button("导入") {
                        isImporting = true
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !rides.isEmpty {
                bottomActionBar
            }
        }
        .confirmationDialog(
            deleteDialogTitle,
            isPresented: Binding(
                get: { pendingDeleteAction != nil },
                set: { if !$0 { pendingDeleteAction = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let action = pendingDeleteAction {
                switch action {
                case .clearAll:
                    Button("清空全部", role: .destructive) {
                        pendingDeleteAction = nil
                        clearAllRides()
                    }
                case .batch(let ids):
                    Button("删除 \(ids.count) 次记录", role: .destructive) {
                        pendingDeleteAction = nil
                        deleteRideIDs(ids)
                        withAnimation {
                            editMode = .inactive
                        }
                    }
                }
            }
            Button("取消", role: .cancel) {
                pendingDeleteAction = nil
            }
        } message: {
            Text(deleteDialogMessage)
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

    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            Button {
                pendingDeleteAction = .clearAll
            } label: {
                Text("清空全部")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Color.red.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            if isEditing {
                let hasSelection = !selectedRideIDs.isEmpty
                Button {
                    pendingDeleteAction = .batch(selectedRideIDs)
                } label: {
                    Text(hasSelection ? "删除所选 (\(selectedRideIDs.count))" : "删除所选")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(hasSelection ? Color.white : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(hasSelection ? Color.red : Color(.secondarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!hasSelection)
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

    private var deleteDialogTitle: String {
        switch pendingDeleteAction {
        case .clearAll:
            return "确认清空全部采集记录？"
        case .batch(let ids):
            return "确认删除所选的 \(ids.count) 次采集记录？"
        case nil:
            return ""
        }
    }

    private var deleteDialogMessage: String {
        switch pendingDeleteAction {
        case .clearAll:
            if viewModel.activeRideID != nil {
                return "正在进行的采集会自动停止，同时删除全部 \(rides.count) 次记录。"
            }
            return "将删除全部 \(rides.count) 次采集记录，首页最新数据不受影响。"
        case .batch(let ids):
            if let activeID = viewModel.activeRideID, ids.contains(activeID) {
                return "所选记录包含正在进行的采集，删除前会自动停止采集。"
            }
            return "删除后无法恢复。"
        case nil:
            return ""
        }
    }

    private func reloadRides() {
        rides = storage.listRides()
        let validIDs = Set(rides.map(\.id))
        selectedRideIDs.formIntersection(validIDs)
        if rides.isEmpty {
            editMode = .inactive
        }
    }

    private func deleteRides(at offsets: IndexSet) {
        let ids = offsets.compactMap { index in
            rides.indices.contains(index) ? rides[index].id : nil
        }
        deleteRideIDs(ids)
    }

    private func deleteRideIDs<S: Sequence>(_ ids: S) where S.Element == String {
        let idSet = Set(ids)
        guard !idSet.isEmpty else { return }
        if let activeID = viewModel.activeRideID, idSet.contains(activeID) {
            viewModel.stopRecording()
        }
        storage.deleteRides(ids: idSet)
        selectedRideIDs.subtract(idSet)
        reloadRides()
    }

    private func clearAllRides() {
        if viewModel.activeRideID != nil {
            viewModel.stopRecording()
        }
        storage.deleteAllRides()
        selectedRideIDs.removeAll()
        editMode = .inactive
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
 * 单次骑行内的样本时间线 支持左滑删除单条 多选批量删除与删除整次记录
 */
struct RideSamplesView: View {
    let ride: RideSessionSummary
    @ObservedObject var viewModel: BatteryViewModel
    var onRidesChanged: (() -> Void)?
    private let storage = BatteryStorage.shared
    @Environment(\.dismiss) private var dismiss

    private enum PendingSampleDeleteAction {
        case deleteRide
        case batch(Set<String>)
    }

    @State private var sampleIDs: [String] = []
    @State private var loadedLimit = 60
    @State private var editMode: EditMode = .inactive
    @State private var selectedSampleIDs: Set<String> = []
    @State private var pendingDeleteAction: PendingSampleDeleteAction?

    private var isEditing: Bool {
        editMode.isEditing
    }

    private var displayedSampleIDs: [String] {
        Array(sampleIDs.prefix(loadedLimit))
    }

    private var allDisplayedSelected: Bool {
        let displayed = displayedSampleIDs
        return !displayed.isEmpty && selectedSampleIDs.count == displayed.count
    }

    var body: some View {
        List(selection: $selectedSampleIDs) {
            ForEach(displayedSampleIDs, id: \.self) { sampleID in
                if let sample = storage.loadSample(rideID: ride.id, sampleID: sampleID) {
                    NavigationLink {
                        HistoricalSampleView(sample: sample)
                    } label: {
                        sampleRow(sample)
                    }
                }
            }
            .onDelete(perform: deleteSamples)
            if sampleIDs.count > loadedLimit {
                Button("加载更多") {
                    loadedLimit += 60
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .listStyle(.insetGrouped)
        .environment(\.editMode, $editMode)
        .navigationTitle(BatteryDateFormatter.detailTime(ride.startedAt).isEmpty ? ride.id : BatteryDateFormatter.detailTime(ride.startedAt))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isEditing)
        .toolbar {
            if isEditing {
                ToolbarItem(placement: .topBarLeading) {
                    Button(allDisplayedSelected ? "取消全选" : "全选") {
                        if allDisplayedSelected {
                            selectedSampleIDs.removeAll()
                        } else {
                            selectedSampleIDs = Set(displayedSampleIDs)
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        withAnimation {
                            selectedSampleIDs.removeAll()
                            editMode = .inactive
                        }
                    }
                    .fontWeight(.semibold)
                }
            } else if !sampleIDs.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("编辑") {
                        withAnimation {
                            selectedSampleIDs.removeAll()
                            editMode = .active
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            bottomActionBar
        }
        .confirmationDialog(
            deleteDialogTitle,
            isPresented: Binding(
                get: { pendingDeleteAction != nil },
                set: { if !$0 { pendingDeleteAction = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let action = pendingDeleteAction {
                switch action {
                case .deleteRide:
                    Button("删除此次记录", role: .destructive) {
                        pendingDeleteAction = nil
                        deleteCurrentRide()
                    }
                case .batch(let ids):
                    Button("删除 \(ids.count) 条采样", role: .destructive) {
                        pendingDeleteAction = nil
                        deleteSampleIDs(ids)
                        if !sampleIDs.isEmpty {
                            withAnimation {
                                editMode = .inactive
                            }
                        }
                    }
                }
            }
            Button("取消", role: .cancel) {
                pendingDeleteAction = nil
            }
        } message: {
            Text(deleteDialogMessage)
        }
        .onAppear {
            sampleIDs = storage.listSampleIDs(inRide: ride.id)
        }
    }

    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            Button {
                pendingDeleteAction = .deleteRide
            } label: {
                Text("删除此次记录")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Color.red.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            if isEditing {
                let hasSelection = !selectedSampleIDs.isEmpty
                Button {
                    pendingDeleteAction = .batch(selectedSampleIDs)
                } label: {
                    Text(hasSelection ? "删除所选 (\(selectedSampleIDs.count))" : "删除所选")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(hasSelection ? Color.white : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(hasSelection ? Color.red : Color(.secondarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!hasSelection)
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

    private var deleteDialogTitle: String {
        switch pendingDeleteAction {
        case .deleteRide:
            return "确认删除此次采集记录？"
        case .batch(let ids):
            return "确认删除所选的 \(ids.count) 条采样？"
        case nil:
            return ""
        }
    }

    private var deleteDialogMessage: String {
        switch pendingDeleteAction {
        case .deleteRide:
            if viewModel.activeRideID == ride.id {
                return "此次记录正在采集中，删除前会自动停止采集。"
            }
            return "将删除此次骑行的全部采样数据，删除后无法恢复。"
        case .batch:
            return "若删空全部采样，此次记录会自动移除并返回列表。"
        case nil:
            return ""
        }
    }

    private func deleteSamples(at offsets: IndexSet) {
        let displayed = displayedSampleIDs
        let ids = offsets.compactMap { index in
            displayed.indices.contains(index) ? displayed[index] : nil
        }
        deleteSampleIDs(ids)
    }

    private func deleteSampleIDs<S: Sequence>(_ ids: S) where S.Element == String {
        let idSet = Set(ids)
        guard !idSet.isEmpty else { return }
        var rideEmptied = false
        for sampleID in idSet {
            if storage.deleteSample(rideID: ride.id, sampleID: sampleID) {
                rideEmptied = true
            }
        }
        selectedSampleIDs.subtract(idSet)
        sampleIDs = storage.listSampleIDs(inRide: ride.id)
        onRidesChanged?()
        if rideEmptied || sampleIDs.isEmpty {
            if viewModel.activeRideID == ride.id {
                viewModel.stopRecording()
            }
            editMode = .inactive
            dismiss()
        }
    }

    private func deleteCurrentRide() {
        if viewModel.activeRideID == ride.id {
            viewModel.stopRecording()
        }
        storage.deleteRide(id: ride.id)
        selectedSampleIDs.removeAll()
        editMode = .inactive
        onRidesChanged?()
        dismiss()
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
