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

    @Test func pinStyleFollowsRoomAroundThePin() {
        #expect(ShopMapViewModel.PinStyle.style(forRoom: 20) == .small)
        #expect(ShopMapViewModel.PinStyle.style(forRoom: 46) == .medium)
        #expect(ShopMapViewModel.PinStyle.style(forRoom: 100) == .large)
        #expect(ShopMapViewModel.PinStyle.style(forRoom: 160) == .card)
        #expect(ShopMapViewModel.PinStyle.style(forRoom: .infinity) == .card)
    }

    /// 見せ方は画面の真ん中からの距離ではなく、ほかのお店との近さで決まる。近くにお店がある 2 件は小さく、
    /// 離れた 1 件は大きくなる。拡大すると 2 件も画面の上で離れ、大きくなる。
    @Test func crowdedPinsStaySmallUntilZoomedIn() async throws {
        let pair = [
            try makeShop(id: "A", latitude: 35.6580, longitude: 139.7016),
            try makeShop(id: "B", latitude: 35.6582, longitude: 139.7016),
        ]
        let alone = try makeShop(id: "C", latitude: 35.6680, longitude: 139.7016)
        let shops = pair + [alone]
        let searcher = FakeShopSearcher([.success(ShopSearchResult(totalCount: 3, start: 1, shops: shops))])
        let viewModel = ShopMapViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()
        viewModel.selectedShopID = nil

        // 縦 0.03 度（約 3.3km）が 900pt に見えている：A と B は約 6pt、C は約 300pt 離れている。
        viewModel.cameraDidChange(latitudeDelta: 0.03, mapHeight: 900)
        #expect(viewModel.pinStyle(for: pair[0]) == .small)
        #expect(viewModel.pinStyle(for: pair[1]) == .small)
        #expect(viewModel.pinStyle(for: alone) == .card)

        // 縦 0.001 度（約 110m）まで拡大：A と B は約 180pt 離れる。
        viewModel.cameraDidChange(latitudeDelta: 0.001, mapHeight: 900)
        #expect(viewModel.pinStyle(for: pair[0]) == .card)
        #expect(viewModel.pinStyle(for: pair[1]) == .card)
    }

    /// 見ているお店は、周りが混んでいても少し大きくして見つけやすくする。
    @Test func selectedShopIsAtLeastMedium() async throws {
        let shops = [
            try makeShop(id: "A", latitude: 35.6580, longitude: 139.7016),
            try makeShop(id: "B", latitude: 35.6581, longitude: 139.7016),
        ]
        let searcher = FakeShopSearcher([.success(ShopSearchResult(totalCount: 2, start: 1, shops: shops))])
        let viewModel = ShopMapViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        viewModel.cameraDidChange(latitudeDelta: 0.03, mapHeight: 900)

        #expect(viewModel.selectedShopID == "A")
        #expect(viewModel.pinStyle(for: shops[0]) == .medium)
        #expect(viewModel.pinStyle(for: shops[1]) == .small)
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
