#if !CALM_WIDGET
import Foundation
import HealthKit

extension HealthSignalReader {
    /// The watch already observes these samples in WatchHealthStore. The phone
    /// subscribes only while the pressure page is visible. Neither starts a sensor.
    @MainActor
    func followPressure(includePulse: Bool, update: @escaping @MainActor () async -> Void) async {
        let clock = ContinuousClock()
        let origin = clock.now
        #if DEBUG && targetEnvironment(simulator)
        let speed = ProcessInfo.processInfo.environment["ZHIXI_TEST_PULSE"] == "scheduled" ? 60.0 : 1.0
        #else
        let speed = 1.0
        #endif
        let changes = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let kinds: [SignalKind] = includePulse ? [.quietHeartRate, .hrv] : []
        let queries = kinds.map { kind in
            HKObserverQuery(sampleType: Self.quantityType(kind),
                            predicate: Self.motionFilter(for: kind)) { _, finish, error in
                if error == nil { changes.continuation.yield(()) }
                finish()
            }
        }
        if HKHealthStore.isHealthDataAvailable() {
            for query in queries { store.execute(query) }
        }
        let listener = queries.isEmpty ? nil : Task { @MainActor in
            for await _ in changes.stream {
                // Coalesce bursts of writes without changing the scheduled deadlines.
                do { try await Task.sleep(for: .seconds(1)) } catch { break }
                guard !Task.isCancelled else { break }
                await update()
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
            }
        }
        defer {
            listener?.cancel()
            changes.continuation.finish()
            for query in queries { store.stop(query) }
        }
        var cadence = PressureCadence()
        while !Task.isCancelled {
            let due = origin.advanced(by: .seconds(cadence.next / speed))
            do { try await clock.sleep(until: due, tolerance: .zero) } catch { break }
            let elapsed = origin.duration(to: clock.now).components
            if cadence.advance(elapsed: (Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18) * speed) {
                await update()
            }
        }
    }
}
#endif
