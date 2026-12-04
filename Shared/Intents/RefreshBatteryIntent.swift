import AppIntents
import Foundation
import WidgetKit

/**
 * 桌面小组件原地刷新 Intent 在扩展进程直接读取共享钥匙串并更新快照
 */
struct RefreshBatteryIntent: AppIntent {
    static var title: LocalizedStringResource = "刷新小哈电量"
    static var description = IntentDescription("原地刷新桌面小组件中的电量、电压、电流和单体极值")
    static var openAppWhenRun: Bool = false

    func perform() async throws -> some IntentResult {
        await WidgetRefreshCoordinator.refreshForWidget()
        return .result()
    }
}

/**
 * 小组件后台单次刷新协调器 失败时保留旧快照并标记时间变色
 */
enum WidgetRefreshCoordinator {
    static func refreshForWidget() async {
        let storage = BatteryStorage.shared
        guard let session = KeychainStore.loadSession(), session.isReadyForRequest else {
            return
        }
        do {
            try XiaohaCrypto.selfTest()
            async let detailTask = XiaohaAPIClient.shared.fetchDetail(session: session)
            async let statusTask: [String: JSONValue]? = try? XiaohaAPIClient.shared.fetchStatus(session: session)
            let detail = try await detailTask
            let status = await statusTask
            guard let soc = detail["batteryLife"]?.doubleValue, soc >= 0, soc <= 100 else {
                throw XiaohaAPIError.invalidBatteryData
            }

            let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
            let previousSample = storage.loadLatestSample()
            if let status, BatterySample.hasMeaningfulBusinessData(in: status) {
                let sample = BatterySample(at: nowMs, status: status, detail: detail)
                try? storage.saveLatestSample(sample)
                let snapshot = WidgetSnapshot.from(sample: sample, batteryNo: session.batteryNo, lastFetchFailed: false)
                storage.saveWidgetSnapshot(snapshot)
            } else {
                let snapshot = WidgetSnapshot(
                    batteryNo: session.batteryNo,
                    soc: soc,
                    chargeStatus: detail["chargeStatus"]?.stringValue ?? "",
                    voltage: nil,
                    current: detail["current"]?.doubleValue,
                    maxCellVoltage: nil,
                    minCellVoltage: nil,
                    reportedAt: BatteryDateFormatter.parseTimestamp(detail["batteryLifeTimestamp"] ?? detail["reportTime"]),
                    fetchedAt: Date(),
                    lastFetchFailed: false
                )
                storage.saveWidgetSnapshot(snapshot)
                if let previousSample {
                    let updated = BatterySample(at: nowMs, status: previousSample.status, detail: detail)
                    try? storage.saveLatestSample(updated)
                }
            }
        } catch {
            if let existing = storage.loadWidgetSnapshot() {
                storage.saveWidgetSnapshot(existing.markingFailed(true))
            }
        }
    }
}
