import CoreLocation
import Testing

@testable import PekoMap_iOS

struct LocationProviderTests {
    private let shibuya = CLLocation(latitude: 35.658, longitude: 139.7016)

    /// 設定アプリで許可を変えたあと、CoreLocation の通知を待たずに読み直せる。
    @Test func refreshReadsTheCurrentAuthorizationWithoutWaitingForTheCallback() {
        let manager = FakeLocationManager(status: .denied)
        let provider = LocationProvider(manager: manager)
        #expect(provider.authorization == .denied)

        manager.authorizationStatus = .authorizedWhenInUse
        provider.refreshAuthorization()

        #expect(provider.authorization == .authorized)
    }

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

    // MARK: - 正確な位置を一時的に頼む（#10）

    /// おおよその位置のときは、Info.plist に書いた理由の名前で OS に頼み、許可されたら正確な位置になる。
    @Test func requestsFullAccuracyWithThePurposeKey() async {
        let manager = FakeLocationManager(status: .authorizedWhenInUse, accuracy: .reducedAccuracy)
        let provider = LocationProvider(manager: manager)

        await provider.requestFullAccuracy()

        #expect(manager.fullAccuracyPurposeKeys == [LocationProvider.fullAccuracyPurposeKey])
        #expect(!provider.isAccuracyReduced)
    }

    /// 精度の知らせより先に位置が届いても、位置を受け取ったときの精度で案内が決まる。
    @Test func rereadsAccuracyWhenALocationArrives() async throws {
        let manager = FakeLocationManager(status: .authorizedWhenInUse)
        let provider = LocationProvider(manager: manager)
        let request = Task { try await provider.currentCoordinate() }
        await settle()
        manager.accuracyAuthorization = .reducedAccuracy

        provider.handleLocations([CLLocation(latitude: 35.658, longitude: 139.7016)])
        _ = try await request.value

        #expect(provider.isAccuracyReduced)
    }

    /// 許可されなかったら、おおよその位置のまま。もともと正確な位置なら頼まない。
    @Test func staysReducedWhenFullAccuracyIsNotGranted() async {
        let manager = FakeLocationManager(status: .authorizedWhenInUse, accuracy: .reducedAccuracy)
        manager.grantsFullAccuracy = false
        let provider = LocationProvider(manager: manager)

        await provider.requestFullAccuracy()
        #expect(provider.isAccuracyReduced)

        let fullManager = FakeLocationManager(status: .authorizedWhenInUse)
        await LocationProvider(manager: fullManager).requestFullAccuracy()
        #expect(fullManager.fullAccuracyPurposeKeys.isEmpty)
    }

}
