import Foundation
import SwiftUI
import UIKit
import WidgetKit

/**
 * 主 App 电池状态与骑行采集调度器 负责手动刷新 0.5 秒前台轮询全量保存及小组件同步
 */
@MainActor
final class BatteryViewModel: ObservableObject {
    @Published var session: XiaohaSession?
    @Published var latestSample: BatterySample?
    @Published var isRefreshing: Bool = false
    @Published var isRecording: Bool = false
    @Published var recordedSampleCount: Int = 0
    @Published var errorMessage: String?
    @Published var isPresentingSetup: Bool = false
    @Published var isPresentingPhoneLogin = false
    @Published private(set) var needsLogin = false

    private let storage: BatteryStorage
    private let apiClient: XiaohaAPIClient
    private var activeStatusTask: Task<[String: JSONValue], Error>?
    private var activeDetailTask: Task<[String: JSONValue], Error>?
    private var pollingTask: Task<Void, Never>?
    private var currentRideID: String?
    private var lastSavedLatestSignature: String?
    private var hasStartedInitialLoad = false

    var activeRideID: String? {
        isRecording ? currentRideID : nil
    }

    init(storage: BatteryStorage = .shared, apiClient: XiaohaAPIClient = .shared) {
        self.storage = storage
        self.apiClient = apiClient
        self.session = KeychainStore.loadSession()
        if let cached = storage.loadLatestSample() {
            self.latestSample = cached
            self.lastSavedLatestSignature = cached.businessSignature()
        }
    }

    var hasConfiguredSession: Bool {
        session?.isReadyForRequest == true
    }

    func onInitialAppear() {
        guard !hasStartedInitialLoad else { return }
        hasStartedInitialLoad = true
        if hasConfiguredSession {
            Task { await refresh(includeDetail: true) }
        }
    }

    func manualRefresh() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        guard hasConfiguredSession else {
            isPresentingSetup = true
            return
        }
        Task { await refresh(includeDetail: true) }
    }

    func toggleRecording() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func startRecording() {
        guard !isRecording else { return }
        guard hasConfiguredSession else {
            isPresentingSetup = true
            return
        }
        do {
            let rideID = try storage.createRideSession()
            currentRideID = rideID
            recordedSampleCount = 0
            isRecording = true
            errorMessage = nil
            UIApplication.shared.isIdleTimerDisabled = true

            pollingTask?.cancel()
            pollingTask = Task { [weak self] in
                guard let self else { return }
                let needsInitialDetail = self.latestSample?.detail.isEmpty ?? true
                Task { @MainActor [weak self] in
                    await self?.refresh(includeDetail: needsInitialDetail)
                }
                while !Task.isCancelled && self.isRecording {
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled && self.isRecording else { break }
                    if self.activeStatusTask == nil {
                        Task { @MainActor [weak self] in
                            await self?.refresh(includeDetail: false)
                        }
                    }
                }
            }
        } catch {
            stopRecording()
            errorMessage = "创建骑行记录目录失败"
        }
    }

    func stopRecording() {
        pollingTask?.cancel()
        pollingTask = nil
        isRecording = false
        currentRideID = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func handleScenePhaseChange(_ phase: ScenePhase) {
        if phase != .active && isRecording {
            stopRecording()
        }
    }

    func saveSession(_ newSession: XiaohaSession) throws {
        try XiaohaCrypto.selfTest()
        try KeychainStore.saveSession(newSession)
        session = newSession
        needsLogin = false
        errorMessage = nil
        isPresentingSetup = false
        Task { await refresh(includeDetail: true) }
    }

    func clearCredentialsAndCache() {
        stopRecording()
        KeychainStore.clearSession()
        storage.clearCaches()
        session = nil
        needsLogin = false
        latestSample = nil
        lastSavedLatestSignature = nil
        errorMessage = nil
        WidgetCenter.shared.reloadAllTimelines()
    }

    func activatePhoneSession(_ candidate: XiaohaSession) async throws {
        let sample = try await apiClient.verifiedBatterySample(for: candidate)
        try Task.checkCancellation()
        try KeychainStore.saveSession(candidate)
        stopRecording()
        activeStatusTask?.cancel()
        activeDetailTask?.cancel()
        session = candidate
        latestSample = sample
        errorMessage = nil
        needsLogin = false
        lastSavedLatestSignature = nil
        if (try? storage.saveLatestSample(sample)) != nil {
            lastSavedLatestSignature = sample.businessSignature()
        }
        storage.saveWidgetSnapshot(.from(sample: sample, batteryNo: candidate.batteryNo, lastFetchFailed: false))
        WidgetCenter.shared.reloadAllTimelines()
        isPresentingPhoneLogin = false
        isPresentingSetup = false
    }

    func refresh(includeDetail: Bool) async {
        guard let session, session.isReadyForRequest else {
            errorMessage = XiaohaAPIError.missingConfiguration.localizedDescription
            return
        }
        do {
            try XiaohaCrypto.selfTest()
        } catch {
            stopRecording()
            errorMessage = "读取失败 · \(error.localizedDescription)"
            return
        }
        // 自动采集期间点击手动刷新时复用正在进行的 status 请求 并补发 detail
        if activeStatusTask != nil {
            if includeDetail && activeDetailTask == nil {
                activeDetailTask = Task { try await apiClient.fetchDetail(session: session) }
            }
            return
        }

        let statusTask = Task { try await apiClient.fetchStatus(session: session) }
        activeStatusTask = statusTask
        if includeDetail {
            activeDetailTask = Task { try await apiClient.fetchDetail(session: session) }
        }
        isRefreshing = true

        defer {
            activeStatusTask = nil
            activeDetailTask = nil
            isRefreshing = false
        }

        var collectedErrors: [Error] = []
        var statusValue: [String: JSONValue]?
        var detailValue: [String: JSONValue]?

        do {
            statusValue = try await statusTask.value
        } catch {
            collectedErrors.append(error)
        }

        if let detailTask = activeDetailTask {
            do {
                detailValue = try await detailTask.value
            } catch {
                collectedErrors.append(error)
            }
        }

        guard !statusTask.isCancelled else { return }
        if collectedErrors.contains(where: { ($0 as? XiaohaAPIError) == .sessionExpired }) {
            needsLogin = true
        } else if collectedErrors.isEmpty {
            needsLogin = false
        }
        let fatalError = collectedErrors.first { error in
            (error as? XiaohaAPIError)?.isFatalForPolling == true
        }
        if fatalError != nil {
            stopRecording()
        }

        var failureText: String?
        if let firstError = fatalError ?? collectedErrors.first {
            failureText = "读取失败 · \(firstError.localizedDescription)"
        }

        if let statusValue, BatterySample.hasMeaningfulBusinessData(in: statusValue) {
            let mergedDetail = detailValue ?? latestSample?.detail ?? [:]
            let sample = BatterySample(
                at: Int64(Date().timeIntervalSince1970 * 1000),
                status: statusValue,
                detail: mergedDetail
            )
            latestSample = sample
            let signature = sample.businessSignature()

            if isRecording, let rideID = currentRideID {
                do {
                    try storage.appendRideSample(sample, toRide: rideID)
                    recordedSampleCount += 1
                } catch {
                    stopRecording()
                    failureText = "本机骑行记录保存失败"
                }
            }

            if includeDetail || signature != lastSavedLatestSignature {
                try? storage.saveLatestSample(sample)
                lastSavedLatestSignature = signature
                let snapshot = WidgetSnapshot.from(
                    sample: sample,
                    batteryNo: session.batteryNo,
                    lastFetchFailed: failureText != nil
                )
                storage.saveWidgetSnapshot(snapshot)
                WidgetCenter.shared.reloadAllTimelines()
            }
        } else if failureText == nil {
            failureText = "读取失败 · 电池数据异常"
        }

        if failureText != nil, statusValue == nil, let existingSnapshot = storage.loadWidgetSnapshot() {
            storage.saveWidgetSnapshot(existingSnapshot.markingFailed(true))
            WidgetCenter.shared.reloadAllTimelines()
        }
        errorMessage = failureText
    }
}
