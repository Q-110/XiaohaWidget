import XCTest
@testable import XiaohaBattery

final class XiaohaCoreTests: XCTestCase {
    func testCryptoSelfTestAndResponseUnwrap() throws {
        try XiaohaCrypto.selfTest()
        let key = "0123456789abcdef"
        let json = #"{"code":0,"data":{"batteryNo":"B123","batteryLife":76}}"#
        let encrypted = try XiaohaCrypto.encrypt(json, key: key)
        let unwrapped = try XiaohaCrypto.unwrapResponseObject(raw: "\"\(encrypted)\"", aesKey: key)
        XCTAssertEqual(unwrapped["code"]?.intValue, 0)
        XCTAssertEqual(unwrapped["data"]?.objectValue?["batteryLife"]?.intValue, 76)
    }

    func testCellDelta4mVAndHighlights() {
        var list = Array(repeating: JSONValue.string("4.027"), count: 20)
        list[2] = .string("4.029/V")
        list[13] = .number(4.025)
        let readings = CellReadings.from(status: [
            "cellMaxVoltage": .string("4.029/V"),
            "cellMinVoltage": .string("4.025/V"),
            "cellVoltageList": .array(list)
        ])
        XCTAssertEqual(readings.deltaMV, 4)
        XCTAssertEqual(readings.highIndices, [3])
        XCTAssertEqual(readings.lowIndices, [14])
        XCTAssertEqual(readings.highlight(at: 3), .highest)
        XCTAssertEqual(readings.highlight(at: 14), .lowest)
        XCTAssertEqual(readings.highlight(at: 1), .normal)
    }

    func testTiedExtremesHighlightAllMatchingCells() {
        var list = Array(repeating: JSONValue.number(4.027), count: 20)
        list[1] = .number(4.029)
        list[10] = .number(4.029)
        list[6] = .number(4.025)
        list[19] = .number(4.025)
        let readings = CellReadings.from(status: ["cellVoltageList": .array(list)])
        XCTAssertEqual(readings.deltaMV, 4)
        XCTAssertEqual(readings.highIndices, [2, 11])
        XCTAssertEqual(readings.lowIndices, [7, 20])
        XCTAssertEqual(readings.highlight(at: 2), .highest)
        XCTAssertEqual(readings.highlight(at: 11), .highest)
        XCTAssertEqual(readings.highlight(at: 7), .lowest)
        XCTAssertEqual(readings.highlight(at: 20), .lowest)
    }

    func testAllEqualCellsShowZeroWithoutHighlights() {
        let list = Array(repeating: JSONValue.number(4.025), count: 20)
        let readings = CellReadings.from(status: ["cellVoltageList": .array(list)])
        XCTAssertEqual(readings.deltaMV, 0)
        XCTAssertTrue(readings.isAllEqual)
        XCTAssertTrue(readings.highIndices.isEmpty)
        XCTAssertTrue(readings.lowIndices.isEmpty)
        for index in 1...20 {
            XCTAssertEqual(readings.highlight(at: index), .normal)
        }
    }

    func testMissingCellKeepsOriginalSlotIndices() {
        var list = Array(repeating: JSONValue.number(4.027), count: 20)
        list[4] = .null
        list[5] = .number(4.029)
        list[15] = .number(4.025)
        let readings = CellReadings.from(status: ["cellVoltageList": .array(list)])
        XCTAssertNil(readings.voltage(at: 5))
        XCTAssertEqual(readings.voltage(at: 6), 4.029)
        XCTAssertEqual(readings.deltaMV, 4)
        XCTAssertEqual(readings.highIndices, [6])
        XCTAssertEqual(readings.lowIndices, [16])
    }

    func testBusinessSignatureDeduplication() {
        var listA = Array(repeating: JSONValue.number(4.027), count: 20)
        listA[0] = .number(4.029)
        listA[1] = .number(4.025)

        var listB = listA
        listB[2] = .number(4.028)

        let s1 = BatterySample(
            at: 1000,
            status: ["reportTime": .number(1000), "cellVoltageList": .array(listA)],
            detail: ["batteryLife": .number(76), "batteryLifeTimestamp": .number(1000)]
        )
        let s2 = BatterySample(
            at: 2000,
            status: ["reportTime": .number(2000), "cellVoltageList": .array(listA)],
            detail: ["batteryLife": .number(76), "batteryLifeTimestamp": .number(2000)]
        )
        let s3 = BatterySample(
            at: 3000,
            status: ["reportTime": .number(3000), "cellVoltageList": .array(listB)],
            detail: ["batteryLife": .number(76), "batteryLifeTimestamp": .number(3000)]
        )
        XCTAssertEqual(s1.businessSignature(), s2.businessSignature())
        XCTAssertNotEqual(s1.businessSignature(), s3.businessSignature())
        XCTAssertEqual(s1.cells.deltaMV, 4)
        XCTAssertEqual(s3.cells.deltaMV, 4)
    }

    func testScriptableConfigExtraction() {
        let script = """
        const BATTERY = 'TESTBAT001';
        const CITY = '0371';
        const HOST = 'https://switchpowerapi.hellobike.com';
        const KEY = '0123456789abcdef';
        const SIGN = 'sample-sign-key';
        """
        let extracted = XiaohaCrypto.parseScriptableConfig(from: script)
        XCTAssertEqual(extracted.batteryNo, "TESTBAT001")
        XCTAssertEqual(extracted.cityCode, "0371")
        XCTAssertEqual(extracted.host, "https://switchpowerapi.hellobike.com")
        XCTAssertEqual(extracted.aesKey, "0123456789abcdef")
        XCTAssertEqual(extracted.signKey, "sample-sign-key")
    }

    func testRideStorageAndScriptableImport() throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let importRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: tempRoot)
            try? FileManager.default.removeItem(at: importRoot)
        }
        let rideDir = importRoot.appendingPathComponent("1700000000000", isDirectory: true)
        try FileManager.default.createDirectory(at: rideDir, withIntermediateDirectories: true)
        let sample = BatterySample(at: 1700000001000, status: ["voltage": .number(80.54)], detail: ["batteryLife": .number(76)])
        try JSONEncoder().encode(sample).write(to: rideDir.appendingPathComponent("1700000001000.json"))

        let storage = BatteryStorage(baseURL: tempRoot)
        let count = try storage.importScriptableItems(from: [importRoot])
        XCTAssertEqual(count, 1)
        let rides = storage.listRides()
        XCTAssertEqual(rides.count, 1)
        XCTAssertEqual(rides.first?.id, "1700000000000")
        XCTAssertEqual(storage.loadSample(rideID: "1700000000000", sampleID: "1700000001000"), sample)
    }

    func testRideDeletionOperationsPreserveCaches() throws {
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: tempRoot)
        }
        let storage = BatteryStorage(baseURL: tempRoot)

        let sampleA1 = BatterySample(at: 1700000001000, status: ["voltage": .number(82.10)], detail: ["batteryLife": .number(81)])
        let sampleA2 = BatterySample(at: 1700000002000, status: ["voltage": .number(82.15)], detail: ["batteryLife": .number(81)])
        let sampleB1 = BatterySample(at: 1700000011000, status: ["voltage": .number(81.50)], detail: ["batteryLife": .number(79)])
        let sampleC1 = BatterySample(at: 1700000021000, status: ["voltage": .number(80.90)], detail: ["batteryLife": .number(77)])
        let sampleD1 = BatterySample(at: 1700000031000, status: ["voltage": .number(80.40)], detail: ["batteryLife": .number(75)])

        try storage.saveLatestSample(sampleA1)
        let snapshot = WidgetSnapshot(
            batteryNo: "TESTBAT001",
            soc: 81,
            chargeStatus: "1",
            voltage: 82.10,
            current: 6.30,
            maxCellVoltage: 4.138,
            minCellVoltage: 4.134,
            reportedAt: Date(timeIntervalSince1970: 1700000001),
            fetchedAt: Date(timeIntervalSince1970: 1700000001),
            lastFetchFailed: false
        )
        storage.saveWidgetSnapshot(snapshot)

        let rideA = try storage.createRideSession(at: 1700000000000)
        try storage.appendRideSample(sampleA1, toRide: rideA)
        try storage.appendRideSample(sampleA2, toRide: rideA)
        let rideB = try storage.createRideSession(at: 1700000010000)
        try storage.appendRideSample(sampleB1, toRide: rideB)
        let rideC = try storage.createRideSession(at: 1700000020000)
        try storage.appendRideSample(sampleC1, toRide: rideC)
        let rideD = try storage.createRideSession(at: 1700000030000)
        try storage.appendRideSample(sampleD1, toRide: rideD)

        XCTAssertEqual(storage.listRides().count, 4)

        // 删除单条采样后 其余样本和目录保留
        let emptiedAfterFirst = storage.deleteSample(rideID: rideA, sampleID: String(sampleA1.at))
        XCTAssertFalse(emptiedAfterFirst)
        XCTAssertNil(storage.loadSample(rideID: rideA, sampleID: String(sampleA1.at)))
        XCTAssertEqual(storage.loadSample(rideID: rideA, sampleID: String(sampleA2.at)), sampleA2)
        XCTAssertEqual(storage.listSampleIDs(inRide: rideA), [String(sampleA2.at)])

        // 删除最后一条采样后 自动清理空骑行目录
        let emptiedAfterLast = storage.deleteSample(rideID: rideA, sampleID: String(sampleA2.at))
        XCTAssertTrue(emptiedAfterLast)
        XCTAssertFalse(storage.listRides().map(\.id).contains(rideA))
        XCTAssertEqual(storage.listRides().count, 3)

        // 批量删除多条骑行记录
        storage.deleteRides(ids: [rideB, rideC])
        XCTAssertEqual(storage.listRides().map(\.id), [rideD])

        // 清空全部骑行记录同时保留首页缓存和小组件快照
        storage.deleteAllRides()
        XCTAssertTrue(storage.listRides().isEmpty)
        XCTAssertEqual(storage.loadLatestSample(), sampleA1)
        XCTAssertEqual(storage.loadWidgetSnapshot(), snapshot)
    }

    func testWidgetSnapshotCellReadingsCodableAndLegacyFallback() throws {
        var list = Array(repeating: JSONValue.number(4.135), count: 20)
        list[2] = .number(4.138)
        list[10] = .number(4.138)
        list[4] = .null
        list[13] = .number(4.134)
        let sample = BatterySample(
            at: 1700000001000,
            status: ["voltage": .number(82.71), "current": .number(6.30), "cellVoltageList": .array(list)],
            detail: ["batteryLife": .number(82), "chargeStatus": .string("1")]
        )
        let snapshot = WidgetSnapshot.from(sample: sample, batteryNo: "TESTBAT001", lastFetchFailed: false)
        let encoded = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(WidgetSnapshot.self, from: encoded)
        XCTAssertEqual(decoded, snapshot)
        XCTAssertEqual(decoded.cellReadings?.deltaMV, 4)
        XCTAssertEqual(decoded.cellReadings?.highIndices, [3, 11])
        XCTAssertEqual(decoded.cellReadings?.lowIndices, [14])
        XCTAssertNil(decoded.cellReadings?.voltage(at: 5))
        XCTAssertEqual(decoded.markingFailed(true).cellReadings, snapshot.cellReadings)

        // 校验旧版本未包含 cellReadings 字段的 JSON 仍可正常解码并回退极值压差
        let legacyJSON = """
        {
          "batteryNo": "TESTBAT001",
          "soc": 76,
          "chargeStatus": "0",
          "voltage": 80.54,
          "current": 0,
          "maxCellVoltage": 4.029,
          "minCellVoltage": 4.025,
          "fetchedAt": 0,
          "lastFetchFailed": false
        }
        """
        let legacy = try JSONDecoder().decode(WidgetSnapshot.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(legacy.cellReadings)
        XCTAssertEqual(legacy.resolvedCellReadings.high, 4.029)
        XCTAssertEqual(legacy.resolvedCellReadings.low, 4.025)
        XCTAssertEqual(legacy.resolvedCellReadings.deltaMV, 4)
    }

    func testSessionExportJSONRoundTripWithoutAESKey() throws {
        let session = XiaohaSession(
            batteryNo: "TESTBAT001",
            token: "sample-token",
            ticket: "sample-ticket",
            cityCode: "0371",
            version: "2.1.1",
            appVersion: "8.0.75",
            host: "https://switchpowerapi.hellobike.com",
            aesKey: "0123456789abcdef",
            signKey: "sample-sign-key-32-chars-example"
        )
        let exported = try session.encodedExportString()
        let parsed = try XiaohaCrypto.unwrapResponseObject(raw: exported, aesKey: "")
        XCTAssertEqual(parsed["batteryNo"]?.stringValue, "TESTBAT001")
        XCTAssertEqual(parsed["token"]?.stringValue, "sample-token")
        XCTAssertEqual(parsed["ticket"]?.stringValue, "sample-ticket")
        XCTAssertEqual(parsed["cityCode"]?.stringValue, "0371")
        XCTAssertEqual(parsed["host"]?.stringValue, "https://switchpowerapi.hellobike.com")
        XCTAssertEqual(parsed["aesKey"]?.stringValue, "0123456789abcdef")
        XCTAssertEqual(parsed["signKey"]?.stringValue, "sample-sign-key-32-chars-example")
    }
}
