import CoreLocation
import Foundation
import Testing

@testable import PekoMap_iOS

struct ShopMapViewModelTests {
    private let query = ShopSearchQuery(latitude: 35.658, longitude: 139.7016, range: .m1000)

    @Test func selectsFirstShopAfterLoading() async throws {
        let searcher = FakeShopSearcher([.success(try makePage(start: 1, count: 20, total: 45))])
        let viewModel = ShopMapViewModel(query: query, searcher: searcher)
        #expect(viewModel.selectedShopID == nil)

        await viewModel.loadIfNeeded()

        #expect(viewModel.selectedShopID == "J1")
        #expect(viewModel.shops.count == 20)
    }

    /// 20 件読んだうち 9 件目までは、まだ次のページを読まない（残りが 10 件より多い）。
    @Test func doesNotPrefetchWhileManyShopsRemain() async throws {
        let searcher = FakeShopSearcher([.success(try makePage(start: 1, count: 20, total: 45))])
        let viewModel = ShopMapViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        viewModel.selectedShopID = "J9"
        await viewModel.selectionDidChange()

        #expect(searcher.queries.count == 1)
    }

    /// 10 件目あたり（残りが 10 件）を見たら、21 件目からの次のページを先に読む。
    @Test func prefetchesNextPageNearTheTenthShop() async throws {
        let searcher = FakeShopSearcher([
            .success(try makePage(start: 1, count: 20, total: 45)),
            .success(try makePage(start: 21, count: 20, total: 45)),
        ])
        let viewModel = ShopMapViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        viewModel.selectedShopID = "J10"
        await viewModel.selectionDidChange()

        #expect(searcher.queries.count == 2)
        #expect(searcher.queries.last?.start == 21)
        #expect(viewModel.shops.count == 40)
    }

    @Test func pinLevelFollowsVisibleHeight() {
        #expect(ShopMapViewModel.PinLevel.level(forVisibleHeightMeters: 8_000) == .small)
        #expect(ShopMapViewModel.PinLevel.level(forVisibleHeightMeters: 5_000) == .small)
        #expect(ShopMapViewModel.PinLevel.level(forVisibleHeightMeters: 3_200) == .photo)
        #expect(ShopMapViewModel.PinLevel.level(forVisibleHeightMeters: 300) == .photo)
        #expect(ShopMapViewModel.PinLevel.level(forVisibleHeightMeters: 200) == .card)
    }

    /// 大きくするのは真ん中のすぐ近くの 1 件だけ、少し大きくするのは次の 2 件までで、遠いお店は小さいまま。
    @Test func onlyShopsRightAtTheCenterGetBiggerPins() async throws {
        let shops = try (0..<10).map { index in
            try makeShop(id: "S\(index)", latitude: 35.658 + Double(index) * 0.001, longitude: 139.7016)
        }
        let searcher = FakeShopSearcher([.success(ShopSearchResult(totalCount: 10, start: 1, shops: shops))])
        let viewModel = ShopMapViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        // 1.7km ほどが見えている（中くらい）。真ん中は S0 の場所で、お店は約 111m おきに北へ並ぶ。
        viewModel.cameraDidChange(
            center: CLLocationCoordinate2D(latitude: 35.658, longitude: 139.7016), latitudeDelta: 0.015)

        #expect(viewModel.pinLevel == .photo)
        #expect(viewModel.pinStyle(for: shops[0]) == .large)
        #expect(viewModel.pinStyle(for: shops[1]) == .medium)
        #expect(viewModel.pinStyle(for: shops[2]) == .medium)
        #expect(viewModel.pinStyle(for: shops[3]) == .small)
        #expect(viewModel.pinStyle(for: shops[9]) == .small)

        // 拡大して、真ん中から一番近いお店でも少し離れているときは、どのピンも大きくしない。
        viewModel.cameraDidChange(
            center: CLLocationCoordinate2D(latitude: 35.6575, longitude: 139.7016), latitudeDelta: 0.003)
        #expect(shops.allSatisfy { viewModel.pinStyle(for: $0) == .small })
    }

    /// 大きく拡大すると、真ん中のすぐ近くの 1 件だけがカードになる。
    @Test func onlyTheCenterShopBecomesACardWhenZoomedIn() async throws {
        let shops = try (0..<3).map { index in
            try makeShop(id: "S\(index)", latitude: 35.658 + Double(index) * 0.0005, longitude: 139.7016)
        }
        let searcher = FakeShopSearcher([.success(ShopSearchResult(totalCount: 3, start: 1, shops: shops))])
        let viewModel = ShopMapViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        viewModel.cameraDidChange(
            center: CLLocationCoordinate2D(latitude: 35.658, longitude: 139.7016), latitudeDelta: 0.002)

        #expect(viewModel.pinLevel == .card)
        #expect(viewModel.pinStyle(for: shops[0]) == .card)
        #expect(viewModel.pinStyle(for: shops[1]) == .small)
    }

    @Test func zoomedOutPinsAreSmallWithoutNames() async throws {
        let searcher = FakeShopSearcher([.success(try makePage(start: 1, count: 5, total: 5))])
        let viewModel = ShopMapViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        viewModel.cameraDidChange(
            center: CLLocationCoordinate2D(latitude: 35.658, longitude: 139.7016), latitudeDelta: 0.08)

        #expect(viewModel.pinLevel == .small)
        let shop = try #require(viewModel.shops.first)
        #expect(viewModel.pinStyle(for: shop) == .small)
    }

    /// チップで範囲を変えると、新しい範囲で 1 ページ目から読み直し、最初のお店を選び直す。
    @Test func changingRangeSearchesAgain() async throws {
        let searcher = FakeShopSearcher([
            .success(try makePage(start: 1, count: 20, total: 45)),
            .success(ShopSearchResult(totalCount: 1, start: 1, shops: [try makeShop(id: "W1")])),
        ])
        let viewModel = ShopMapViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()
        viewModel.selectedShopID = "J5"

        await viewModel.change(range: .m2000)

        #expect(searcher.queries.last?.range == .m2000)
        #expect(searcher.queries.last?.start == 1)
        #expect(viewModel.selectedShopID == "W1")
    }

    /// 予算コードは合わせて 2 つまで。3 つ目になる区切りは選べず、探し直しもしない。
    @Test func budgetsAreLimitedToTwoCodes() async throws {
        let searcher = FakeShopSearcher([
            .success(try makePage(start: 1, count: 5, total: 5)),
            .success(try makePage(start: 1, count: 5, total: 5)),
            .success(try makePage(start: 1, count: 5, total: 5)),
        ])
        let viewModel = ShopMapViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        await viewModel.toggle(budget: .upTo3000)
        await viewModel.toggle(budget: .upTo4000)
        await viewModel.toggle(budget: .upTo5000)

        #expect(viewModel.query.budgets == [.upTo3000, .upTo4000])
        #expect(searcher.queries.count == 3)
    }
}
