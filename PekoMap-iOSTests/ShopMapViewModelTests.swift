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

    /// 近くのお店どうしでは、先のお店（見ているお店・一覧の順）が大きくなり、あとのお店は下に隠れて数になる。
    /// 離れたお店は、それぞれ大きくなる。
    @Test func nearbyShopYieldsToTheShopBeforeIt() async throws {
        let shops = [
            try makeShop(id: "A", latitude: 35.6580, longitude: 139.7016),
            try makeShop(id: "B", latitude: 35.65802, longitude: 139.7016),
            try makeShop(id: "C", latitude: 35.6610, longitude: 139.7016),
        ]
        let viewModel = try await loadedViewModel(with: shops)

        // 縦約 550m が 900pt に見えている：A と B は約 3pt、C は約 490pt 離れている。
        viewModel.cameraDidChange(latitudeDelta: 0.005, mapHeight: 900)

        #expect(viewModel.pinStyle(for: shops[0]) == .card)
        #expect(viewModel.pinStyle(for: shops[1]) == .hidden)
        #expect(viewModel.hiddenCount(for: shops[0]) == 1)
        #expect(viewModel.pinStyle(for: shops[2]) == .card)
        #expect(viewModel.hiddenCount(for: shops[2]) == 0)
    }

    /// 見ているお店を替えると、そのお店が優先されて大きくなる。
    @Test func selectedShopTakesPriority() async throws {
        let shops = [
            try makeShop(id: "A", latitude: 35.6580, longitude: 139.7016),
            try makeShop(id: "B", latitude: 35.65802, longitude: 139.7016),
        ]
        let viewModel = try await loadedViewModel(with: shops)

        viewModel.selectedShopID = "B"
        viewModel.cameraDidChange(latitudeDelta: 0.005, mapHeight: 900)

        #expect(viewModel.pinStyle(for: shops[1]) == .card)
        #expect(viewModel.pinStyle(for: shops[0]) == .hidden)
        #expect(viewModel.hiddenCount(for: shops[1]) == 1)
    }

    /// 拡大して画面の上で離れると、隠れていたお店もそれぞれ大きくなる。
    @Test func zoomingInSeparatesNearbyShops() async throws {
        let shops = [
            try makeShop(id: "A", latitude: 35.6580, longitude: 139.7016),
            try makeShop(id: "B", latitude: 35.6582, longitude: 139.7016),
        ]
        let viewModel = try await loadedViewModel(with: shops)

        // 縦約 55m が 900pt：A と B は約 360pt 離れ、カードどうしも重ならない。
        viewModel.cameraDidChange(latitudeDelta: 0.0005, mapHeight: 900)

        #expect(viewModel.pinStyle(for: shops[0]) == .card)
        #expect(viewModel.pinStyle(for: shops[1]) == .card)
        #expect(viewModel.hiddenCount(for: shops[0]) == 0)
    }

    /// 縮小しているときは、1 件が大きくなって混んだ場所を隠さないよう、写真の大きさまでにする。
    @Test func zoomedOutPinsAreAtMostMedium() async throws {
        let shops = [
            try makeShop(id: "A", latitude: 35.6580, longitude: 139.7016),
            try makeShop(id: "B", latitude: 35.6700, longitude: 139.7016),
        ]
        let viewModel = try await loadedViewModel(with: shops)

        // 縦約 5.5km。
        viewModel.cameraDidChange(latitudeDelta: 0.05, mapHeight: 900)

        #expect(viewModel.pinStyle(for: shops[0]) == .medium)
        #expect(viewModel.pinStyle(for: shops[1]) == .medium)
        #expect(ShopMapViewModel.largestStyle(forVisibleHeightMeters: 3_200) == .large)
        #expect(ShopMapViewModel.largestStyle(forVisibleHeightMeters: 1_000) == .card)
    }

    private func loadedViewModel(with shops: [Shop]) async throws -> ShopMapViewModel {
        let searcher = FakeShopSearcher([
            .success(ShopSearchResult(totalCount: shops.count, start: 1, shops: shops))
        ])
        let viewModel = ShopMapViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()
        return viewModel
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
