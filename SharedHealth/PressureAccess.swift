import Foundation
import HealthKit

extension HealthSignalReader {
    static var pressureReadTypes: Set<HKObjectType> {
        [quantityType(.quietHeartRate), quantityType(.hrv)]
    }

    func needsPressureRequest() async -> Bool {
        guard HKHealthStore.isHealthDataAvailable() else { return false }
        let status = try? await store.statusForAuthorizationRequest(toShare: [], read: Self.pressureReadTypes)
        return status == .shouldRequest
    }
}
