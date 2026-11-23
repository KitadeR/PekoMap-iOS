import CoreLocation
import Testing

@testable import PekoMap_iOS

/// 権限の状態と CoreLocation への要求を記録するだけの偽物。
final class FakeLocationManager: LocationManaging {
    var authorizationStatus: CLAuthorizationStatus
    var accuracyAuthorization: CLAccuracyAuthorization
    private(set) var authorizationRequestCount = 0
    private(set) var locationRequestCount = 0

    init(status: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization = .fullAccuracy) {
        authorizationStatus = status
        accuracyAuthorization = accuracy
    }

    func requestWhenInUseAuthorization() { authorizationRequestCount += 1 }
    func requestLocation() { locationRequestCount += 1 }
}

/// Task で始めた呼び出しが、continuation を登録するところまで進むのを待つ。
/// 子タスクの実行開始タイミングはスケジューラ次第なので、1 回の yield だけでは足りないことがある。
private func settle() async {
    for _ in 0..<50 { await Task.yield() }
}

struct LocationProviderTests {
    private let shibuya = CLLocation(latitude: 35.658, longitude: 139.7016)

    @Test func returnsCoordinateWhenAlreadyAuthorized() async throws {
        let manager = FakeLocationManager(status: .authorizedWhenInUse)
        let provider = LocationProvider(manager: manager)

        let coordinate = Task { try await provider.currentCoordinate() }
        await settle()
        #expect(manager.locationRequestCount == 1)
        provider.handleLocations([shibuya])

        #expect(try await coordinate.value == Coordinate(latitude: 35.658, longitude: 139.7016))
        #expect(provider.lastCoordinate == Coordinate(latitude: 35.658, longitude: 139.7016))
    }

    @Test func asksPermissionFirstThenFetchesLocationAfterGrant() async throws {
        let manager = FakeLocationManager(status: .notDetermined)
        let provider = LocationProvider(manager: manager)

        let coordinate = Task { try await provider.currentCoordinate() }
        await settle()
        #expect(manager.authorizationRequestCount == 1)
        #expect(manager.locationRequestCount == 0)

        manager.authorizationStatus = .authorizedWhenInUse
        provider.handleAuthorizationChange(.authorizedWhenInUse)
        #expect(manager.locationRequestCount == 1)
        provider.handleLocations([shibuya])

        #expect(try await coordinate.value.latitude == 35.658)
        #expect(provider.authorization == .authorized)
    }

    @Test func throwsDeniedWithoutAskingWhenAlreadyDenied() async {
        let manager = FakeLocationManager(status: .denied)
        let provider = LocationProvider(manager: manager)

        await #expect(throws: LocationError.denied) {
            try await provider.currentCoordinate()
        }
        #expect(manager.authorizationRequestCount == 0)
        #expect(manager.locationRequestCount == 0)
        #expect(provider.authorization == .denied)
    }

    @Test func throwsDeniedWhenUserRejectsDialog() async {
        let manager = FakeLocationManager(status: .notDetermined)
        let provider = LocationProvider(manager: manager)

        let coordinate = Task { try await provider.currentCoordinate() }
        await settle()
        manager.authorizationStatus = .denied
        provider.handleAuthorizationChange(.denied)

        await #expect(throws: LocationError.denied) { try await coordinate.value }
        #expect(provider.authorization == .denied)
    }

    @Test func restrictedIsTreatedAsDenied() async {
        let provider = LocationProvider(manager: FakeLocationManager(status: .restricted))
        #expect(provider.authorization == .denied)
        await #expect(throws: LocationError.denied) { try await provider.currentCoordinate() }
    }

    @Test func reportsUnavailableWhenLocationCannotBeDetermined() async {
        let manager = FakeLocationManager(status: .authorizedWhenInUse)
        let provider = LocationProvider(manager: manager)

        let coordinate = Task { try await provider.currentCoordinate() }
        await settle()
        provider.handleFailure(CLError(.locationUnknown))

        await #expect(throws: LocationError.unavailable) { try await coordinate.value }
    }

    @Test func concurrentCallersShareOneRequest() async throws {
        let manager = FakeLocationManager(status: .authorizedWhenInUse)
        let provider = LocationProvider(manager: manager)

        let first = Task { try await provider.currentCoordinate() }
        let second = Task { try await provider.currentCoordinate() }
        await settle()
        #expect(manager.locationRequestCount == 1)
        provider.handleLocations([shibuya])

        let results = [try await first.value, try await second.value]
        #expect(results.allSatisfy { $0.latitude == 35.658 })
    }

    /// 「正確な位置」がオフで許可されたとき、おおよその位置しか使えないことが分かる。
    @Test func reportsReducedAccuracyWhenPreciseLocationIsOff() {
        let provider = LocationProvider(
            manager: FakeLocationManager(status: .authorizedWhenInUse, accuracy: .reducedAccuracy))
        #expect(provider.isAccuracyReduced)
    }

    /// 設定アプリで「正確な位置」を切り替えると、同じ許可の変更通知で状態が更新される。
    @Test func updatesAccuracyWhenPreciseLocationIsToggled() {
        let manager = FakeLocationManager(status: .authorizedWhenInUse)
        let provider = LocationProvider(manager: manager)
        #expect(!provider.isAccuracyReduced)

        manager.accuracyAuthorization = .reducedAccuracy
        provider.handleAuthorizationChange(.authorizedWhenInUse)
        #expect(provider.isAccuracyReduced)

        manager.accuracyAuthorization = .fullAccuracy
        provider.handleAuthorizationChange(.authorizedWhenInUse)
        #expect(!provider.isAccuracyReduced)
    }
}
