import Foundation
import Testing

@Suite("iCloud 占用统计")
struct CloudStorageUsageTests {
    @Test("声明字节数优先于回退估算，并按记录类型拆分")
    func declaredByteCountWins() {
        let samples = [
            CloudRecordByteSample(kind: .item, declaredByteCount: 120, measuredByteCount: 999),
            CloudRecordByteSample(kind: .asset, declaredByteCount: 300, measuredByteCount: 999),
            CloudRecordByteSample(kind: .other, declaredByteCount: nil, measuredByteCount: 24),
            CloudRecordByteSample(kind: .item, declaredByteCount: 0, measuredByteCount: 999)
        ]

        let usage = CloudStorageUsageCalculator.usage(
            from: samples,
            measuredAt: Date(timeIntervalSince1970: 0)
        )

        #expect(usage.totalBytes == 444)
        #expect(usage.itemBytes == 120)
        #expect(usage.assetBytes == 300)
        #expect(usage.recordCount == 4)
        #expect(usage.measuredAt == Date(timeIntervalSince1970: 0))
    }

    @Test("负数字节数按零处理")
    func negativeByteCountClampsToZero() {
        let samples = [
            CloudRecordByteSample(kind: .asset, declaredByteCount: -8, measuredByteCount: 0),
            CloudRecordByteSample(kind: .asset, declaredByteCount: nil, measuredByteCount: -4)
        ]

        let usage = CloudStorageUsageCalculator.usage(from: samples)

        #expect(usage.totalBytes == 0)
        #expect(usage.assetBytes == 0)
        #expect(usage.recordCount == 2)
    }
}
