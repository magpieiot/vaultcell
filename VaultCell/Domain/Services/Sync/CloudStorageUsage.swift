/// ------------------------------------------------------------------
/// 版权所有 © 2026 Gavan Wang  保留所有权利。
/// Project: VaultCell
/// CloudStorageUsage.swift
/// created on: 07/12/2026
/// ------------------------------------------------------------------

import Foundation

/// VaultCell 在用户 iCloud 私有数据库中的估算占用。
///
/// 仅统计 VaultCellZone 内由本 App 写入的记录字节，不含 CloudKit 自身的
/// 索引、元数据与复制开销，因此不等于系统设置里显示的 iCloud 总用量。
struct CloudStorageUsage: Equatable, Sendable {
    let totalBytes: Int64
    let itemBytes: Int64
    let assetBytes: Int64
    let recordCount: Int
    let measuredAt: Date
}

/// 单条云端记录的字节样本。
///
/// `declaredByteCount` 是上传时写入 CloudKit 的字节数；老记录没有该字段，
/// 此时才用 `measuredByteCount`（实际读取载荷后得到的字节数）兜底。
struct CloudRecordByteSample: Equatable, Sendable {
    enum Kind: String, Sendable {
        case item
        case asset
        case other
    }

    let kind: Kind
    let declaredByteCount: Int64?
    let measuredByteCount: Int64
}

enum CloudStorageUsageCalculator {
    static func usage(
        from samples: [CloudRecordByteSample],
        measuredAt: Date = Date()
    ) -> CloudStorageUsage {
        var totalBytes: Int64 = 0
        var itemBytes: Int64 = 0
        var assetBytes: Int64 = 0

        for sample in samples {
            let bytes = max(0, sample.declaredByteCount ?? sample.measuredByteCount)
            totalBytes += bytes
            switch sample.kind {
            case .item:
                itemBytes += bytes
            case .asset:
                assetBytes += bytes
            case .other:
                break
            }
        }

        return CloudStorageUsage(
            totalBytes: totalBytes,
            itemBytes: itemBytes,
            assetBytes: assetBytes,
            recordCount: samples.count,
            measuredAt: measuredAt
        )
    }
}
