import CoreLocation
import Testing

@testable import PekoMap_iOS

struct SearchConditionViewModelTests {
    private let shibuya = CLLocation(latitude: 35.658, longitude: 139.7016)
    private let shibuyaCoordinate = Coordinate(latitude: 35.658, longitude: 139.7016)

    @Test func fetchesLocationOnAppearAndEnablesSearch() async {
        let manager = FakeLocationManager(status: .authorizedWhenInUse)
        let provider = LocationProvider(manager: manager)
        let viewModel = SearchConditionViewModel(locationProvider: provider)

        let update = Task { await viewModel.updateLocationIfNeeded() }
        await settle()
        #expect(viewModel.locationState == .locating)
        #expect(viewModel.searchQuery == nil)

        provider.handleLocations([shibuya])
        await update.value

        #expect(viewModel.locationState == .located(shibuyaCoordinate))
        #expect(viewModel.searchQuery == ShopSearchQuery(latitude: 35.658, longitude: 139.7016, range: .m1000))
    }

    @Test func selectedRangeGoesIntoSearchQuery() async {
        let provider = LocationProvider(manager: FakeLocationManager(status: .authorizedWhenInUse))
        let viewModel = SearchConditionViewModel(locationProvider: provider)
        let update = Task { await viewModel.updateLocationIfNeeded() }
        await settle()
        provider.handleLocations([shibuya])
        await update.value

        viewModel.range = .m300

        #expect(viewModel.searchQuery?.range == .m300)
    }

    @Test func selectedFiltersGoIntoSearchQuery() async throws {
        let provider = LocationProvider(manager: FakeLocationManager(status: .authorizedWhenInUse))
        let viewModel = SearchConditionViewModel(locationProvider: provider)
        let update = Task { await viewModel.updateLocationIfNeeded() }
        await settle()
        provider.handleLocations([shibuya])
        await update.value
        #expect(viewModel.searchQuery?.hasFilters == false)

        let cafe = try #require(ShopGenre.all.first { $0.name == "カフェ・スイーツ" })
        viewModel.genre = cafe
        viewModel.setFeature(.privateRoom, isSelected: true)
        viewModel.setFeature(.lunch, isSelected: true)
        viewModel.setFeature(.lunch, isSelected: false)

        #expect(viewModel.isSelected(.privateRoom))
        #expect(!viewModel.isSelected(.lunch))
        #expect(viewModel.searchQuery?.genre == cafe)
        #expect(viewModel.searchQuery?.features == [.privateRoom])
        #expect(viewModel.searchQuery?.hasFilters == true)
    }

    @Test func showsDeniedAndDisablesSearchWhenPermissionIsDenied() async {
        let viewModel = SearchConditionViewModel(
            locationProvider: LocationProvider(manager: FakeLocationManager(status: .denied)))

        await viewModel.updateLocationIfNeeded()

        #expect(viewModel.locationState == .denied)
        #expect(viewModel.searchQuery == nil)
    }

    @Test func showsUnavailableAndCanRetry() async {
        let manager = FakeLocationManager(status: .authorizedWhenInUse)
        let provider = LocationProvider(manager: manager)
        let viewModel = SearchConditionViewModel(locationProvider: provider)

        let update = Task { await viewModel.updateLocationIfNeeded() }
        await settle()
        provider.handleFailure(CLError(.locationUnknown))
        await update.value
        #expect(viewModel.locationState == .unavailable)

        let retry = Task { await viewModel.fetchLocation() }
        await settle()
        #expect(manager.locationRequestCount == 2)
        provider.handleLocations([shibuya])
        await retry.value

        #expect(viewModel.locationState == .located(shibuyaCoordinate))
    }

    /// 設定アプリで許可して戻ってきたら、ボタンを押さなくても現在地を取り直す。
    @Test func refetchesWhenPermissionIsGrantedInSettings() async {
        let manager = FakeLocationManager(status: .denied)
        let provider = LocationProvider(manager: manager)
        let viewModel = SearchConditionViewModel(locationProvider: provider)
        await viewModel.updateLocationIfNeeded()
        #expect(viewModel.locationState == .denied)

        manager.authorizationStatus = .authorizedWhenInUse
        provider.handleAuthorizationChange(.authorizedWhenInUse)
        #expect(viewModel.locationAuthorization == .authorized)
        let update = Task { await viewModel.updateLocationIfNeeded() }
        await settle()
        #expect(manager.locationRequestCount == 1)
        provider.handleLocations([shibuya])
        await update.value

        #expect(viewModel.locationState == .located(shibuyaCoordinate))
    }

    /// 許可ダイアログの回答で画面から再び呼ばれても、取得中や取得済みなら問い合わせを重ねない。
    @Test func doesNotRequestAgainWhileLocatingOrAfterLocated() async {
        let manager = FakeLocationManager(status: .authorizedWhenInUse)
        let provider = LocationProvider(manager: manager)
        let viewModel = SearchConditionViewModel(locationProvider: provider)

        let first = Task { await viewModel.updateLocationIfNeeded() }
        await settle()
        await viewModel.updateLocationIfNeeded()
        #expect(manager.locationRequestCount == 1)

        provider.handleLocations([shibuya])
        await first.value
        await viewModel.updateLocationIfNeeded()

        #expect(manager.locationRequestCount == 1)
    }

    @Test func rangeLabelsUseKilometersFrom1000Meters() {
        #expect(SearchRange.allCases.map(\.label) == ["300m", "500m", "1km", "2km", "3km"])
    }
}
