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

    /// まだ答えていないときは、OS の確認を出さずに案内の状態で止まる（確認は「続ける」を押してから）。
    @Test func waitsForContinueBeforeAskingPermission() async {
        let (viewModel, _, manager) = makeViewModel(status: .notDetermined)

        await viewModel.updateLocationIfNeeded()

        #expect(viewModel.locationState == .needsPermission)
        #expect(manager.authorizationRequestCount == 0)
        #expect(viewModel.searchQuery == nil)
    }

    /// 「続ける」で OS の確認を出し、許可されたら現在地を取る。
    @Test func continueAsksPermissionAndLocatesWhenAllowed() async {
        let (viewModel, provider, manager) = makeViewModel(status: .notDetermined)
        await viewModel.updateLocationIfNeeded()

        let request = Task { await viewModel.requestPermission() }
        await settle()
        #expect(manager.authorizationRequestCount == 1)
        #expect(viewModel.locationState == .locating)

        manager.authorizationStatus = .authorizedWhenInUse
        provider.handleAuthorizationChange(.authorizedWhenInUse)
        // 許可が変わると画面からも呼ばれるが、取得中なので重ねて問い合わせない。
        await viewModel.updateLocationIfNeeded()
        provider.handleLocations([shibuya])
        await request.value

        #expect(viewModel.locationState == .located(shibuyaCoordinate))
        #expect(manager.locationRequestCount == 1)
    }

    /// 「続ける」のあと許可されなかったら、設定の案内（`.denied`）になる。
    @Test func continueShowsDeniedWhenNotAllowed() async {
        let (viewModel, provider, manager) = makeViewModel(status: .notDetermined)
        await viewModel.updateLocationIfNeeded()

        let request = Task { await viewModel.requestPermission() }
        await settle()
        manager.authorizationStatus = .denied
        provider.handleAuthorizationChange(.denied)
        await request.value

        #expect(viewModel.locationState == .denied)
    }

    /// 案内を出している間に設定アプリで許可して戻ってきたら、「続ける」を押さなくても現在地を取る。
    @Test func leavesIntroWhenPermissionChangesInSettings() async {
        let (viewModel, provider, manager) = makeViewModel(status: .notDetermined)
        await viewModel.updateLocationIfNeeded()
        #expect(viewModel.locationState == .needsPermission)

        manager.authorizationStatus = .authorizedWhenInUse
        provider.handleAuthorizationChange(.authorizedWhenInUse)
        let update = Task { await viewModel.updateLocationIfNeeded() }
        await settle()
        provider.handleLocations([shibuya])
        await update.value

        #expect(viewModel.locationState == .located(shibuyaCoordinate))
    }

    /// 設定アプリで許可して戻ってきたとき、通知が届く前でも、読み直すとすぐ現在地を取りに行く。
    @Test func refreshOnReturnLeavesDeniedBeforeTheCallbackArrives() async {
        let (viewModel, provider, manager) = makeViewModel(status: .denied)
        await viewModel.updateLocationIfNeeded()
        #expect(viewModel.locationState == .denied)

        manager.authorizationStatus = .authorizedWhenInUse
        viewModel.refreshLocationAuthorization()
        #expect(viewModel.locationAuthorization == .authorized)
        let update = Task { await viewModel.updateLocationIfNeeded() }
        await settle()
        #expect(viewModel.locationState == .locating)
        provider.handleLocations([shibuya])
        await update.value

        #expect(viewModel.locationState == .located(shibuyaCoordinate))
    }

    /// 許可せずに戻ってきたときは、設定の案内のまま（説明をもう一度読める）。
    @Test func refreshOnReturnKeepsDeniedWhenStillDenied() async {
        let (viewModel, _, _) = makeViewModel(status: .denied)
        await viewModel.updateLocationIfNeeded()

        viewModel.refreshLocationAuthorization()
        await viewModel.updateLocationIfNeeded()

        #expect(viewModel.locationState == .denied)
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

    /// 現在地を取る前から、今の時間のカードを読み込み中として持つ（画面が先にカードの形を出せるように）。
    @Test func cardsAreLoadingBeforeTheLocationArrives() {
        let (viewModel, _, _) = makeViewModel()

        #expect(viewModel.cards == [.lunch, .cafe, .meal, .drink])
        #expect(viewModel.cards.allSatisfy { viewModel.state(of: $0) == .loading })
        #expect(viewModel.nearbyShops.isEmpty)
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

    // MARK: - おおよその位置の案内（#10）

    /// おおよその位置で現在地が取れたら案内を出し、✕ で閉じたら出さない。正確な位置なら出さない。
    @Test func showsAccuracyNoticeOnlyForReducedAccuracyUntilDismissed() async {
        let (viewModel, provider, manager) = makeViewModel()
        manager.accuracyAuthorization = .reducedAccuracy
        provider.handleAuthorizationChange(.authorizedWhenInUse)
        #expect(!viewModel.showsAccuracyNotice)

        await locate(viewModel, provider)
        #expect(viewModel.showsAccuracyNotice)

        viewModel.dismissAccuracyNotice()
        #expect(!viewModel.showsAccuracyNotice)

        let (fullViewModel, fullProvider, _) = makeViewModel()
        await locate(fullViewModel, fullProvider)
        #expect(!fullViewModel.showsAccuracyNotice)
    }

    /// 「正確な位置を使う」で許可されたら案内が消え、現在地を取り直す。許可されなかったら案内は残る。
    @Test func requestingPreciseLocationRefetchesTheLocationWhenGranted() async {
        let (viewModel, provider, manager) = makeViewModel()
        manager.accuracyAuthorization = .reducedAccuracy
        provider.handleAuthorizationChange(.authorizedWhenInUse)
        await locate(viewModel, provider)
        let requestsBefore = manager.locationRequestCount

        manager.grantsFullAccuracy = false
        await viewModel.requestPreciseLocation()
        #expect(viewModel.showsAccuracyNotice)
        #expect(manager.locationRequestCount == requestsBefore)

        manager.grantsFullAccuracy = true
        let request = Task { await viewModel.requestPreciseLocation() }
        await settle()
        #expect(viewModel.locationState == .locating)
        provider.handleLocations([shibuya])
        await request.value

        #expect(manager.locationRequestCount == requestsBefore + 1)
        #expect(viewModel.locationState == .located(shibuyaCoordinate))
        #expect(!viewModel.showsAccuracyNotice)
    }

}
