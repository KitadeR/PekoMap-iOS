import CoreLocation
import Foundation
import Testing

@testable import PekoMap_iOS

struct HomeViewModelTests {
    private let shibuya = CLLocation(latitude: 35.658, longitude: 139.7016)
    private let shibuyaCoordinate = Coordinate(latitude: 35.658, longitude: 139.7016)

    /// 端末の時刻で 12:10。ランチ・カフェ・ご飯・飲みの 4 枚が出る時間（ホームは端末の暦で時間帯を決める）。
    private static let noon =
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12, minute: 10)) ?? .now

    private func makeViewModel(
        status: CLAuthorizationStatus = .authorizedWhenInUse,
        searcher: FakeShopSearcher = FakeShopSearcher([])
    ) -> (HomeViewModel, LocationProvider, FakeLocationManager) {
        let manager = FakeLocationManager(status: status)
        let provider = LocationProvider(manager: manager)
        let viewModel = HomeViewModel(locationProvider: provider, searcher: searcher, now: { Self.noon })
        return (viewModel, provider, manager)
    }

    private func locate(_ viewModel: HomeViewModel, _ provider: LocationProvider) async {
        let update = Task { await viewModel.updateLocationIfNeeded() }
        await settle()
        provider.handleLocations([shibuya])
        await update.value
    }

    @Test func fetchesLocationOnAppearAndEnablesSearch() async {
        let (viewModel, provider, _) = makeViewModel()

        let update = Task { await viewModel.updateLocationIfNeeded() }
        await settle()
        #expect(viewModel.locationState == .locating)
        #expect(viewModel.searchQuery == nil)

        provider.handleLocations([shibuya])
        await update.value

        #expect(viewModel.locationState == .located(shibuyaCoordinate))
        #expect(viewModel.searchQuery == ShopSearchQuery(latitude: 35.658, longitude: 139.7016, range: .m1000))
    }

    @Test func chosenConditionsGoIntoSearchQuery() async throws {
        let (viewModel, provider, _) = makeViewModel()
        await locate(viewModel, provider)
        let cafe = try #require(ShopGenre.all.first { $0.name == "カフェ・スイーツ" })

        viewModel.conditions.toggle(cafe)
        viewModel.conditions.range = .m300
        viewModel.conditions.toggle(ShopFeature.privateRoom)

        #expect(viewModel.searchQuery?.genres == [cafe])
        #expect(viewModel.searchQuery?.range == .m300)
        #expect(viewModel.searchQuery?.features == [.privateRoom])
    }

    /// カードを押すと、覚えていた条件よりカードの条件を優先する。範囲だけは引き継ぐ。
    @Test func choosingACardReplacesConditionsButKeepsRange() async throws {
        let (viewModel, _, _) = makeViewModel()
        let japanese = try #require(ShopGenre.all.first { $0.name == "和食" })
        viewModel.conditions.toggle(japanese)
        viewModel.conditions.range = .m2000

        viewModel.choose(.cafe)

        #expect(viewModel.conditions.genreSummary == "カフェ・スイーツ")
        #expect(viewModel.conditions.range == .m2000)
    }

    @Test func showsDeniedAndDisablesSearchWhenPermissionIsDenied() async {
        let (viewModel, _, _) = makeViewModel(status: .denied)

        await viewModel.updateLocationIfNeeded()

        #expect(viewModel.locationState == .denied)
        #expect(viewModel.searchQuery == nil)
    }

    @Test func showsUnavailableAndCanRetry() async {
        let (viewModel, provider, manager) = makeViewModel()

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
        let (viewModel, provider, manager) = makeViewModel(status: .denied)
        await viewModel.updateLocationIfNeeded()
        #expect(viewModel.locationState == .denied)

        manager.authorizationStatus = .authorizedWhenInUse
        provider.handleAuthorizationChange(.authorizedWhenInUse)
        #expect(viewModel.locationAuthorization == .authorized)
        let update = Task { await viewModel.updateLocationIfNeeded() }
        await settle()
        provider.handleLocations([shibuya])
        await update.value

        #expect(viewModel.locationState == .located(shibuyaCoordinate))
    }

    /// 4 枚のカードを同時に検索し、1 枚が失敗してもほかのカードは出す。
    @Test func loadsEveryCardAndKeepsOthersWhenOneFails() async throws {
        let page = try makePage(start: 1, count: 3, total: 3)
        let searcher = FakeShopSearcher([.success(page), .networkError, .success(page), .success(page)])
        let (viewModel, provider, _) = makeViewModel(searcher: searcher)
        await locate(viewModel, provider)

        await viewModel.loadCards()

        #expect(viewModel.cards == [.lunch, .cafe, .meal, .drink])
        #expect(searcher.queries.count == 4)
        #expect(searcher.queries.allSatisfy { $0.count == 10 })
        let states = viewModel.cards.map { viewModel.state(of: $0) }
        #expect(states.filter { $0 == .failed }.count == 1)
        #expect(states.filter { if case .loaded = $0 { true } else { false } }.count == 3)
    }

    /// 「近くの〇〇」は先頭のカードの検索の結果を使う（通信を増やさない）。
    @Test func nearbyShopsComeFromTheLeadCard() async throws {
        let searcher = FakeShopSearcher(
            Array(repeating: .success(try makePage(start: 1, count: 3, total: 3)), count: 4))
        let (viewModel, provider, _) = makeViewModel(searcher: searcher)
        await locate(viewModel, provider)

        await viewModel.loadCards()

        #expect(viewModel.leadCard == .lunch)
        #expect(viewModel.nearbyShops.map(\.id) == ["J1", "J2", "J3"])
        #expect(viewModel.nearbyMapQuery?.features == [.lunch])
    }
}
