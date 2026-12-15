/// ------------------------------------------------------------------
/// 版权所有 © 2026 Gavan Wang  保留所有权利。
/// Project: VaultCell
/// CloudStorageUsageService.swift
/// created on: 07/12/2026
/// ------------------------------------------------------------------

import CloudKit
import Foundation

/// 查询 VaultCell 自己写入 iCloud 的记录占用。
///
/// CloudKit 没有公开 API 返回“本 App 在 iCloud 中占了多少字节”，因此这里
/// 从 VaultCellZone 的变更历史读取记录并累加字节数，不使用 `CKQuery`。新记录带
/// `storageByteCount` 元数据，查询时可用 `desiredKeys` 排除 CKAsset，不会为了统计
/// 而下载附件；旧记录缺少该字段时才按需回退读取实际载荷。
struct CloudStorageUsageService {
    private static let defaultContainerID = "iCloud.com.magpie.vaultcell"
    private static let zoneName = "VaultCellZone"
    private static let changeBatchSize = 200

    private let container: CKContainer
    private let database: CKDatabase
    private let zoneID: CKRecordZone.ID

    init(
        container: CKContainer? = nil,
        database: CKDatabase? = nil,
        zoneID: CKRecordZone.ID? = nil
    ) {
        let resolvedContainer = container ?? CKContainer(identifier: Self.defaultContainerID)
        self.container = resolvedContainer
        self.database = database ?? resolvedContainer.privateCloudDatabase
        self.zoneID = zoneID ?? CKRecordZone.ID(
            zoneName: Self.zoneName,
            ownerName: CKCurrentUserDefaultName
        )
    }

    func measure() async throws -> CloudStorageUsage {
        guard try await container.accountStatus() == .available else {
            throw CloudSyncError.iCloudUnavailable
        }

        let records: [CKRecord]
        do {
            records = try await fetchRecords()
        } catch let error where Self.isMissingCloudData(error) {
            // 已开启同步但还没有上传过数据（或云端 zone 已被清除）时按 0 处理。
            return CloudStorageUsage(
                totalBytes: 0,
                itemBytes: 0,
                assetBytes: 0,
                recordCount: 0,
                measuredAt: Date()
            )
        }

        var samplesByID: [CKRecord.ID: CloudRecordByteSample] = [:]
        var fallbackIDs: [CKRecord.ID] = []

        for record in records {
            samplesByID[record.recordID] = sample(for: record, usesMeasuredBytes: false)
            if record[CloudSyncRecords.storageByteCountKey] == nil {
                fallbackIDs.append(record.recordID)
            }
        }

        if !fallbackIDs.isEmpty {
            let fallbackRecords = try await fetchRecords(withIDs: fallbackIDs)
            for record in fallbackRecords {
                samplesByID[record.recordID] = sample(for: record, usesMeasuredBytes: true)
            }
        }

        return CloudStorageUsageCalculator.usage(from: Array(samplesByID.values))
    }

    /// zone 不存在或记录已删除表示“没有可统计的数据”，不算查询失败。
    /// CloudKit 也可能把它包在 `partialFailure` 里，因此两种情况都要识别。
    private static func isMissingCloudData(_ error: Error) -> Bool {
        guard let ckError = error as? CKError else { return false }
        if ckError.code == .zoneNotFound || ckError.code == .unknownItem { return true }
        guard ckError.code == .partialFailure,
              let nestedErrors = ckError.partialErrorsByItemID?.values else { return false }
        return nestedErrors.contains { nested in
            guard let nested = nested as? CKError else { return false }
            return nested.code == .zoneNotFound || nested.code == .unknownItem
        }
    }

    // MARK: - CloudKit 查询

    /// 从 zone 的变更历史枚举当前仍存在的记录。
    ///
    /// 刻意不用 `CKQuery`：生产环境的 CloudKit 要求 predicate 字段被标记为
    /// queryable，`recordName` 默认不可查询，会报
    /// “Field 'recordName' is not marked queryable”。
    private func fetchRecords() async throws -> [CKRecord] {
        let configuration = CKFetchRecordZoneChangesOperation.ZoneConfiguration(
            previousServerChangeToken: nil,
            resultsLimit: Self.changeBatchSize,
            desiredKeys: [CloudSyncRecords.storageByteCountKey]
        )
        let operation = CKFetchRecordZoneChangesOperation(
            recordZoneIDs: [zoneID],
            configurationsByRecordZoneID: [zoneID: configuration]
        )
        operation.fetchAllChanges = true

        return try await withCheckedThrowingContinuation { continuation in
            var records: [CKRecord.ID: CKRecord] = [:]
            var firstError: Error?

            operation.recordWasChangedBlock = { recordID, result in
                switch result {
                case .success(let record):
                    records[recordID] = record
                case .failure(let error):
                    if Self.isMissingCloudData(error) {
                        records.removeValue(forKey: recordID)
                    } else if firstError == nil {
                        firstError = error
                    }
                }
            }
            operation.recordWithIDWasDeletedBlock = { recordID, _ in
                records.removeValue(forKey: recordID)
            }
            operation.recordZoneFetchResultBlock = { _, result in
                if case .failure(let error) = result,
                   !Self.isMissingCloudData(error),
                   firstError == nil {
                    firstError = error
                }
            }
            operation.fetchRecordZoneChangesResultBlock = { result in
                switch result {
                case .success:
                    if let firstError {
                        continuation.resume(throwing: firstError)
                    } else {
                        continuation.resume(returning: Array(records.values))
                    }
                case .failure(let error):
                    if Self.isMissingCloudData(error) {
                        continuation.resume(returning: [])
                    } else {
                        continuation.resume(throwing: error)
                    }
                }
            }
            database.add(operation)
        }
    }

    /// 只为缺少 `storageByteCount` 的旧记录读取完整字段；CKAsset 会在此处下载到暂存区。
    private func fetchRecords(withIDs recordIDs: [CKRecord.ID]) async throws -> [CKRecord] {
        guard !recordIDs.isEmpty else { return [] }

        let operation = CKFetchRecordsOperation(recordIDs: recordIDs)
        return try await withCheckedThrowingContinuation { continuation in
            var records: [CKRecord] = []
            var firstError: Error?

            operation.perRecordCompletionBlock = { record, _, error in
                if let error {
                    if let ckError = error as? CKError, ckError.code == .unknownItem { return }
                    if firstError == nil { firstError = error }
                    return
                }
                if let record { records.append(record) }
            }
            operation.fetchRecordsCompletionBlock = { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let firstError {
                    continuation.resume(throwing: firstError)
                } else {
                    continuation.resume(returning: records)
                }
            }
            database.add(operation)
        }
    }

    // MARK: - 字节计算

    private func sample(for record: CKRecord, usesMeasuredBytes: Bool) -> CloudRecordByteSample {
        let kind: CloudRecordByteSample.Kind
        switch record.recordType {
        case CloudSyncRecords.itemType:
            kind = .item
        case CloudSyncRecords.assetType:
            kind = .asset
        default:
            kind = .other
        }

        return CloudRecordByteSample(
            kind: kind,
            declaredByteCount: (record[CloudSyncRecords.storageByteCountKey] as? NSNumber)?.int64Value,
            measuredByteCount: usesMeasuredBytes ? Self.measureBytes(in: record) : 0
        )
    }

    private static func measureBytes(in record: CKRecord) -> Int64 {
        var bytes = CloudSyncRecords.estimatedInlineByteCount(of: record)
        for key in [
            CloudSyncRecords.payloadAssetKey,
            CloudSyncRecords.imageKey,
            CloudSyncRecords.thumbnailKey
        ] {
            guard let asset = record[key] as? CKAsset, let url = asset.fileURL else { continue }
            bytes += fileSize(at: url)
        }
        return bytes
    }

    private static func fileSize(at url: URL) -> Int64 {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return 0 }
        return Int64(size)
    }
}
