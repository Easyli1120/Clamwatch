import Foundation
import HealthKit

/// Reads only the sleep records visible in the local device's HealthKit store.
struct SleepHealthReader: Sendable {
    let store = HKHealthStore()
    let type = HKCategoryType(.sleepAnalysis)

    func read() async throws -> PhoneSleepSnapshot {
        let now = Date.now
        let calendar = Calendar.current
        let firstDay = calendar.date(byAdding: .day, value: -23, to: calendar.startOfDay(for: now))!
        var start = min(now, max(firstDay, store.earliestPermittedSampleDate()))
        if #available(iOS 27, watchOS 27, *), let bound = try await store.earliestAuthorizedSampleDate(for: [type])[type] {
            start = min(now, max(start, bound))
        }
        let predicate = HKQuery.predicateForSamples(withStart: start, end: now)
        let query = HKSampleQueryDescriptor(predicates: [.categorySample(type: type, predicate: predicate)],
                                            sortDescriptors: [SortDescriptor(\.startDate)])
        let samples: [HKCategorySample]
        do { samples = try await query.result(for: store) }
        catch let error as HKError where error.code == .errorNoData { samples = [] }

        let inputs = samples.compactMap { sample -> SleepRecord? in
            let end = min(now, sample.endDate)
            guard sample.startDate < end else { return nil }
            let stage: SleepRecordStage
            switch HKCategoryValueSleepAnalysis(rawValue: sample.value) {
            case .awake: stage = .awake
            case .asleepUnspecified: stage = .unspecified
            case .asleepCore: stage = .core
            case .asleepDeep: stage = .deep
            case .asleepREM: stage = .rem
            default: return nil
            }
            let revision = sample.sourceRevision
            let id = [revision.source.bundleIdentifier, revision.productType ?? "", sample.device?.localIdentifier ?? ""]
                .joined(separator: "|")
            let manual = (sample.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue ?? false
            let native = SleepRecord.isNativeWatchSource(bundleID: revision.source.bundleIdentifier,
                                                         productType: revision.productType, deviceModel: sample.device?.model)
            return SleepRecord(interval: DateInterval(start: sample.startDate, end: end), stage: stage, sourceID: id,
                               sourceName: revision.source.name, isManual: manual, isNativeWatch: native)
        }
        let nights = MainSleepSessions.sleepRecords(inputs, observed: DateInterval(start: start, end: now), calendar: calendar)
        let message: String?
        if !nights.isEmpty { message = nil }
        else if samples.isEmpty {
            #if os(watchOS)
            message = "手表暂未读到睡眠。请检查睡眠记录和「知息」的睡眠读取权限。"
            #else
            message = "最近 24 天没有可读取的睡眠。请在 iPhone「健康」确认睡眠记录和「知息」的读取权限。"
            #endif
        } else {
            let asleep = inputs.filter { $0.stage != .awake }
            if asleep.isEmpty { message = "已读到健康记录，其中没有标记为睡着的时段。" }
            else if asleep.allSatisfy(\.isManual) { message = "只读到手动补录的睡眠，缺少自动记录的睡眠区间。" }
            else { message = "已读到睡眠片段，当前范围内无法确定入睡时段。" }
        }
        return PhoneSleepSnapshot(generatedAt: now, records: nights, message: message)
    }
}
