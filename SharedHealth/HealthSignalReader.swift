import Foundation
import HealthKit

struct HealthSignalReader: Sendable {
    let store = HKHealthStore()

    static func quantityType(_ kind: SignalKind) -> HKQuantityType {
        switch kind {
        case .hrv: HKQuantityType(.heartRateVariabilitySDNN)
        case .quietHeartRate: HKQuantityType(.heartRate)
        case .restingHeartRate: HKQuantityType(.restingHeartRate)
        }
    }

    #if os(watchOS) && !CALM_WIDGET
    func requestAccess() async throws {
        let types: Set<HKObjectType> = [
            Self.quantityType(.hrv), Self.quantityType(.quietHeartRate), Self.quantityType(.restingHeartRate)
        ]
        try await store.requestAuthorization(toShare: [], read: types)
    }

    private var sdnn: HKQuantityType { Self.quantityType(.hrv) }
    private var milliseconds: HKUnit { .secondUnit(with: .milli) }

    func latestHRV(now: Date) async throws -> TimedValue? {
        let end = HKQuery.predicateForSamples(withStart: nil, end: now, options: .strictEndDate)
        let positive = HKQuery.predicateForQuantitySamples(with: .greaterThan, quantity: HKQuantity(unit: milliseconds, doubleValue: 0))
        let predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [end, positive])
        let query = HKSampleQueryDescriptor(predicates: [.quantitySample(type: sdnn, predicate: predicate)],
                                            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        do {
            return try await query.result(for: store).first.flatMap { hrvValue($0, now: now) }
        } catch let error as HKError where error.code == .errorNoData {
            return nil
        }
    }

    private func hrvValue(_ sample: HKQuantitySample, now: Date) -> TimedValue? {
        let value = sample.quantity.doubleValue(for: milliseconds)
        guard value.isFinite, value > 0, sample.endDate <= now else { return nil }
        return reading(sample, date: sample.endDate, value: value)
    }

    #endif

    func quantities(_ kind: SignalKind, days: Int, now: Date) async throws -> [TimedValue] {
        let start = startDate(days: days, now: now)
        var predicate = HKQuery.predicateForSamples(withStart: start, end: now)
        if let sedentary = Self.motionFilter(for: kind) {
            predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [predicate, sedentary])
        }
        let unit: HKUnit = kind == .hrv ? .secondUnit(with: .milli) : .count().unitDivided(by: .minute())
        // Daily RHR estimates can span an entire day; label them by their health-record day.
        return try await timedValues(type: Self.quantityType(kind), predicate: predicate, unit: unit,
                                     date: kind == .restingHeartRate ? \.startDate : \.endDate, now: now)
            .filter { $0.date >= start }
    }

    func rmssd(now: Date = .now) async throws -> [TimedValue] {
        guard #available(iOS 27.0, watchOS 27.0, macOS 27.0, *) else { return [] }
        return try await timedValues(type: HKQuantityType(.heartRateVariabilityRMSSD),
                                     predicate: datePredicate(days: 30, now: now),
                                     unit: .secondUnit(with: .milli), date: \.endDate, now: now)
    }

    private func timedValues(type: HKQuantityType, predicate: NSPredicate, unit: HKUnit,
                             date: KeyPath<HKQuantitySample, Date>, now: Date) async throws -> [TimedValue] {
        let samples = try await samplesMatching(HKSamplePredicate.quantitySample(type: type, predicate: predicate))
        return samples.compactMap {
            let value = $0.quantity.doubleValue(for: unit)
            guard value.isFinite, value > 0 else { return nil }
            let sampleDate = $0[keyPath: date]
            return sampleDate <= now ? reading($0, date: sampleDate, value: value) : nil
        }.sorted { $0.date < $1.date }
    }

    private func reading(_ sample: HKQuantitySample, date: Date, value: Double) -> TimedValue {
        let id = sample.quantityType.identifier
        guard id == HKQuantityTypeIdentifier.heartRateVariabilitySDNN.rawValue
                || id == HKQuantityTypeIdentifier.heartRate.rawValue else {
            return TimedValue(date: date, value: value)
        }
        return TimedValue(date: date, value: value, source: sample.sourceRevision.source.bundleIdentifier,
                          duration: sample.endDate.timeIntervalSince(sample.startDate),
                          isManual: (sample.metadata?[HKMetadataKeyWasUserEntered] as? NSNumber)?.boolValue ?? false)
    }

    static func motionFilter(for kind: SignalKind) -> NSPredicate? {
        guard kind == .quietHeartRate else { return nil }
        return HKQuery.predicateForObjects(withMetadataKey: HKMetadataKeyHeartRateMotionContext,
                                           allowedValues: [NSNumber(value: HKHeartRateMotionContext.sedentary.rawValue)])
    }

    func startDate(days: Int, now: Date) -> Date {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: 1 - days, to: calendar.startOfDay(for: now))!
        return max(start, store.earliestPermittedSampleDate())
    }

    private func datePredicate(days: Int, now: Date) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: startDate(days: days, now: now), end: now)
    }

    private func samplesMatching<S: HKSample>(_ predicate: HKSamplePredicate<S>) async throws -> [S] {
        do {
            return try await HKSampleQueryDescriptor(predicates: [predicate], sortDescriptors: [SortDescriptor(\.startDate)])
                .result(for: store)
        } catch let error as HKError where error.code == .errorNoData {
            return []
        }
    }
}
