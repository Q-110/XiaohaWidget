import Foundation

/**
 * 电池快照与骑行记录持久化管理 同时兼容导入 Scriptable 导出的旧记录目录
 */
final class BatteryStorage {
    static let shared = BatteryStorage(baseURL: AppGroupResolver.current.containerURL)

    private let baseURL: URL

    init(baseURL: URL) {
        self.baseURL = baseURL
    }

    private var dataRootURL: URL {
        baseURL.appendingPathComponent("XiaohaBatteryData", isDirectory: true)
    }

    private var widgetSnapshotURL: URL {
        dataRootURL.appendingPathComponent("widget_snapshot.json")
    }

    private var latestSampleURL: URL {
        dataRootURL.appendingPathComponent("latest_sample.json")
    }

    private var ridesRootURL: URL {
        dataRootURL.appendingPathComponent("Rides", isDirectory: true)
    }

    private func ensureDirectory(_ url: URL) throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    func loadWidgetSnapshot() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: widgetSnapshotURL) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    func saveWidgetSnapshot(_ snapshot: WidgetSnapshot) {
        try? ensureDirectory(dataRootURL)
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        try? data.write(to: widgetSnapshotURL, options: [.atomic])
    }

    func loadLatestSample() -> BatterySample? {
        guard let data = try? Data(contentsOf: latestSampleURL) else { return nil }
        return try? JSONDecoder().decode(BatterySample.self, from: data)
    }

    func saveLatestSample(_ sample: BatterySample) throws {
        try ensureDirectory(dataRootURL)
        let data = try JSONEncoder().encode(sample)
        try data.write(to: latestSampleURL, options: [.atomic])
    }

    func clearCaches() {
        let fm = FileManager.default
        try? fm.removeItem(at: widgetSnapshotURL)
        try? fm.removeItem(at: latestSampleURL)
    }

    func createRideSession(at timestampMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) throws -> String {
        let fm = FileManager.default
        try ensureDirectory(ridesRootURL)
        var rideID = String(timestampMs)
        var folder = ridesRootURL.appendingPathComponent(rideID, isDirectory: true)
        var suffix: Int64 = 1
        while fm.fileExists(atPath: folder.path) {
            rideID = String(timestampMs + suffix)
            folder = ridesRootURL.appendingPathComponent(rideID, isDirectory: true)
            suffix += 1
        }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return rideID
    }

    func appendRideSample(_ sample: BatterySample, toRide rideID: String) throws {
        let folder = ridesRootURL.appendingPathComponent(rideID, isDirectory: true)
        try ensureDirectory(folder)
        let fileURL = folder.appendingPathComponent("\(sample.at).json")
        let data = try JSONEncoder().encode(sample)
        try data.write(to: fileURL, options: [.atomic])
    }

    func listRides() -> [RideSessionSummary] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: ridesRootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        let summaries = entries.compactMap { url -> RideSessionSummary? in
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir else { return nil }
            let id = url.lastPathComponent
            let count = listSampleIDs(inRide: id).count
            return RideSessionSummary(
                id: id,
                startedAt: BatteryDateFormatter.dateFromEpochID(id),
                sampleCount: count
            )
        }
        return summaries.sorted { lhs, rhs in
            if let lNum = Int64(lhs.id), let rNum = Int64(rhs.id) {
                return lNum > rNum
            }
            return lhs.id > rhs.id
        }
    }

    func listSampleIDs(inRide rideID: String) -> [String] {
        let fm = FileManager.default
        let folder = ridesRootURL.appendingPathComponent(rideID, isDirectory: true)
        guard let files = try? fm.contentsOfDirectory(atPath: folder.path) else { return [] }
        return files
            .filter { $0.hasSuffix(".json") }
            .map { String($0.dropLast(5)) }
            .sorted { lhs, rhs in
                if let lNum = Int64(lhs), let rNum = Int64(rhs) {
                    return lNum > rNum
                }
                return lhs > rhs
            }
    }

    func loadSample(rideID: String, sampleID: String) -> BatterySample? {
        let fileURL = ridesRootURL
            .appendingPathComponent(rideID, isDirectory: true)
            .appendingPathComponent("\(sampleID).json")
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(BatterySample.self, from: data)
    }

    func deleteRide(id: String) {
        let fm = FileManager.default
        let folder = ridesRootURL.appendingPathComponent(id, isDirectory: true)
        try? fm.removeItem(at: folder)
    }

    /**
     * 批量删除多条骑行记录目录
     */
    func deleteRides<S: Sequence>(ids: S) where S.Element == String {
        for id in ids {
            deleteRide(id: id)
        }
    }

    /**
     * 清空全部骑行记录目录 保留首页最新缓存与小组件快照
     */
    func deleteAllRides() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: ridesRootURL.path) else { return }
        try? fm.removeItem(at: ridesRootURL)
    }

    /**
     * 删除单条采样并在该次骑行删空后清理目录 返回是否已清空此次骑行
     */
    @discardableResult
    func deleteSample(rideID: String, sampleID: String) -> Bool {
        let fm = FileManager.default
        let fileURL = ridesRootURL
            .appendingPathComponent(rideID, isDirectory: true)
            .appendingPathComponent("\(sampleID).json")
        try? fm.removeItem(at: fileURL)
        let isEmptied = listSampleIDs(inRide: rideID).isEmpty
        if isEmptied {
            deleteRide(id: rideID)
        }
        return isEmptied
    }

    /**
     * 导入 Scriptable 导出的骑行记录目录或单个 JSON 快照文件
     */
    func importScriptableItems(from urls: [URL]) throws -> Int {
        let fm = FileManager.default
        let decoder = JSONDecoder()
        try ensureDirectory(ridesRootURL)
        var importedCount = 0
        var looseSamples: [BatterySample] = []

        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }

            if isDir.boolValue {
                importedCount += try importDirectory(url)
            } else if url.pathExtension.lowercased() == "json",
                      let data = try? Data(contentsOf: url),
                      let sample = try? decoder.decode(BatterySample.self, from: data) {
                looseSamples.append(sample)
            }
        }

        if !looseSamples.isEmpty {
            let earliest = looseSamples.map(\.at).min() ?? Int64(Date().timeIntervalSince1970 * 1000)
            let rideID = String(earliest)
            for sample in looseSamples {
                try appendRideSample(sample, toRide: rideID)
                importedCount += 1
            }
        }
        return importedCount
    }

    private func importDirectory(_ dirURL: URL) throws -> Int {
        let fm = FileManager.default
        let decoder = JSONDecoder()
        guard let children = try? fm.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var importedCount = 0
        let folderName = dirURL.lastPathComponent
        let isNumericRideFolder = folderName.allSatisfy(\.isNumber) && !folderName.isEmpty

        for child in children {
            let isChildDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            if isChildDir {
                importedCount += try importDirectory(child)
            } else if child.pathExtension.lowercased() == "json",
                      child.lastPathComponent != "latest.json",
                      let data = try? Data(contentsOf: child),
                      let sample = try? decoder.decode(BatterySample.self, from: data) {
                let rideID = isNumericRideFolder ? folderName : String(sample.at)
                try appendRideSample(sample, toRide: rideID)
                importedCount += 1
            }
        }
        return importedCount
    }
}
