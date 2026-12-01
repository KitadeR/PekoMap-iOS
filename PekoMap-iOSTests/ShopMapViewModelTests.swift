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

    /// ホームの「近くの〇〇」で押したお店があれば、そのお店のカードから見せる。
    @Test func selectsTheInitialShopWhenItIsLoaded() async throws {
        let searcher = FakeShopSearcher([.success(try makePage(start: 1, count: 20, total: 45))])
        let viewModel = ShopMapViewModel(query: query, initialShopID: "J5", searcher: searcher)

        await viewModel.loadIfNeeded()

        #expect(viewModel.selectedShopID == "J5")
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

    /// 4 軒以上で混んでいる所は小さいまま、離れた 1 件は大きくなる。拡大して画面の上で離れると、みんな大きくなる。
    @Test func crowdedPinsStaySmallUntilZoomedIn() async throws {
        let crowd = [
            try makeShop(id: "A", latitude: 35.6580, longitude: 139.7016),
            try makeShop(id: "B", latitude: 35.6582, longitude: 139.7016),
            try makeShop(id: "D", latitude: 35.6584, longitude: 139.7016),
            try makeShop(id: "E", latitude: 35.6586, longitude: 139.7016),
        ]
        let alone = try makeShop(id: "C", latitude: 35.6680, longitude: 139.7016)
        let viewModel = try await loadedViewModel(with: crowd + [alone])
        viewModel.selectedShopID = nil

        // 縦 0.03 度（約 3.3km）が 900pt に見えている：A・B・D・E は約 6pt おき、C は約 300pt 離れている。
        viewModel.cameraDidChange(latitudeDelta: 0.03, mapHeight: 900)
        #expect(crowd.allSatisfy { viewModel.pinStyle(for: $0) == .small })
        #expect(viewModel.pinStyle(for: alone) == .card)

        // 縦 0.001 度（約 110m）まで拡大：A・B・D・E は約 180pt おきに離れる。
        viewModel.cameraDidChange(latitudeDelta: 0.001, mapHeight: 900)
        #expect(crowd.allSatisfy { viewModel.pinStyle(for: $0) == .card })
    }

    /// 2 軒だけが近くにあるときは、どちらも小さいままにせず、一覧の順で前のお店が大きくなる。
    @Test func shopBeforeItInThePairGetsBigger() async throws {
        let pair = [
            try makeShop(id: "A", latitude: 35.6580, longitude: 139.7016),
            try makeShop(id: "B", latitude: 35.6582, longitude: 139.7016),
        ]
        let alone = try makeShop(id: "C", latitude: 35.6680, longitude: 139.7016)
        let viewModel = try await loadedViewModel(with: pair + [alone])
        viewModel.selectedShopID = nil

        viewModel.cameraDidChange(latitudeDelta: 0.03, mapHeight: 900)

        // A は B を無視して、C までの約 300pt の空きで決まる。B は A のカードの下に入るので描かない。
        #expect(viewModel.pinStyle(for: pair[0]) == .card)
        #expect(viewModel.pinStyle(for: pair[1]) == .hidden)
    }

    /// 同じ建物（同じ緯度経度）に 2 軒と、すぐ隣に 1 軒の 3 軒でも、一覧の順で前のお店が大きくなる
    /// （渋谷で実際にあった並び。見た目は 2 軒に見える）。
    @Test func shopBeforeItInAGroupOfThreeGetsBigger() async throws {
        let group = [
            try makeShop(id: "A", latitude: 35.65773, longitude: 139.70242),
            try makeShop(id: "B", latitude: 35.65773, longitude: 139.70242),
            try makeShop(id: "D", latitude: 35.65772, longitude: 139.70239),
        ]
        let viewModel = try await loadedViewModel(with: group)
        viewModel.selectedShopID = nil

        // 縦約 110m が 900pt：3 軒は 30pt 以内に集まり、周りにほかのお店は無い。
        viewModel.cameraDidChange(latitudeDelta: 0.001, mapHeight: 900)

        #expect(viewModel.pinStyle(for: group[0]) == .card)
        #expect(viewModel.pinStyle(for: group[1]) == .hidden)
        #expect(viewModel.pinStyle(for: group[2]) == .hidden)
    }

    /// 近い 2 軒では、見ているお店が優先して大きくなる。
    @Test func selectedShopWinsInThePair() async throws {
        let pair = [
            try makeShop(id: "A", latitude: 35.6580, longitude: 139.7016),
            try makeShop(id: "B", latitude: 35.6582, longitude: 139.7016),
        ]
        let viewModel = try await loadedViewModel(with: pair)

        viewModel.selectedShopID = "B"
        viewModel.cameraDidChange(latitudeDelta: 0.03, mapHeight: 900)

        #expect(viewModel.pinStyle(for: pair[1]) == .card)
        #expect(viewModel.pinStyle(for: pair[0]) == .hidden)
    }

    /// 見ているお店は、周りが混んでいても少し大きくして見つけやすくする。
    @Test func selectedShopIsAtLeastMedium() async throws {
        let crowd = [
            try makeShop(id: "A", latitude: 35.6580, longitude: 139.7016),
            try makeShop(id: "B", latitude: 35.6581, longitude: 139.7016),
            try makeShop(id: "D", latitude: 35.6582, longitude: 139.7016),
            try makeShop(id: "E", latitude: 35.6583, longitude: 139.7016),
        ]
        let viewModel = try await loadedViewModel(with: crowd)

        viewModel.cameraDidChange(latitudeDelta: 0.03, mapHeight: 900)

        #expect(viewModel.selectedShopID == "A")
        #expect(viewModel.pinStyle(for: crowd[0]) == .medium)
        #expect(viewModel.pinStyle(for: crowd[2]) == .small)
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

    // MARK: - 変えた条件をホームに知らせる（#54）

    /// チップで範囲・ジャンル・予算を変えると、変えた条件だけをホームに知らせる。
    @Test func tellsHomeWhatTheUserChanged() async throws {
        let genre = try #require(ShopGenre.all.first)
        let searcher = FakeShopSearcher(
            (0..<4).map { _ in .success(ShopSearchResult(totalCount: 1, start: 1, shops: [])) })
        var changes: [MapConditionChange] = []
        let viewModel = ShopMapViewModel(query: query, searcher: searcher) { changes.append($0) }
        await viewModel.loadIfNeeded()

        await viewModel.change(range: .m2000)
        await viewModel.toggle(genre: genre)
        await viewModel.toggle(budget: .upTo3000)

        #expect(changes == [.range(.m2000), .genres([genre]), .budgets([.upTo3000])])
    }

    /// 画面を開いて読み込んだだけ・今と同じ範囲を選び直しただけのときは知らせない（ホームの条件を上書きしない）。
    @Test func doesNotTellHomeWhenNothingChanged() async throws {
        let searcher = FakeShopSearcher([.success(try makePage(start: 1, count: 5, total: 5))])
        var changes: [MapConditionChange] = []
        let viewModel = ShopMapViewModel(query: query, searcher: searcher) { changes.append($0) }

        await viewModel.loadIfNeeded()
        await viewModel.change(range: .m1000)

        #expect(changes.isEmpty)
        #expect(searcher.queries.count == 1)
    }

    /// 地図の画面の上で開いた検索の画面で探すと、現在地はそのまま、条件を入れ替えて探し直し、条件をまるごと知らせる。
    @Test func searchingFromTheMapReplacesTheConditions() async throws {
        let searcher = FakeShopSearcher([
            .success(try makePage(start: 1, count: 5, total: 5)),
            .success(try makePage(start: 1, count: 5, total: 5)),
        ])
        var changes: [MapConditionChange] = []
        let viewModel = ShopMapViewModel(query: query, searcher: searcher) { changes.append($0) }
        await viewModel.loadIfNeeded()
        var conditions = SearchConditions(query)
        conditions.range = .m500
        conditions.toggle(ShopFeature.privateRoom)

        await viewModel.search(with: conditions)

        #expect(searcher.queries.last?.range == .m500)
        #expect(searcher.queries.last?.features == [.privateRoom])
        #expect(searcher.queries.last?.latitude == query.latitude)
        #expect(changes == [.all(conditions)])
    }

    /// 検索の画面で何も変えずに探したときは、探し直さず知らせもしない。
    @Test func searchingWithTheSameConditionsDoesNothing() async throws {
        let searcher = FakeShopSearcher([.success(try makePage(start: 1, count: 5, total: 5))])
        var changes: [MapConditionChange] = []
        let viewModel = ShopMapViewModel(query: query, searcher: searcher) { changes.append($0) }
        await viewModel.loadIfNeeded()

        await viewModel.search(with: SearchConditions(query))

        #expect(changes.isEmpty)
        #expect(searcher.queries.count == 1)
    }

    /// 0 件のときの「〇km で探し直す」で広げた範囲も知らせる。
    @Test func tellsHomeTheWiderRange() async throws {
        let searcher = FakeShopSearcher([
            .success(try makePage(start: 1, count: 0, total: 0)),
            .success(try makePage(start: 1, count: 5, total: 5)),
        ])
        var changes: [MapConditionChange] = []
        let viewModel = ShopMapViewModel(query: query, searcher: searcher) { changes.append($0) }
        await viewModel.loadIfNeeded()

        await viewModel.searchWider()

        #expect(changes == [.range(.m2000)])
    }

    // MARK: - ランチの予算（#48）

    /// ランチのチップで選ぶと、探し直さずに並べ直し、いちばん上のお店から見せ、ホームにも知らせる。
    @Test func choosingALunchBudgetReordersAndTellsHome() async throws {
        let shops = try [
            makeShop(id: "U1", averageBudget: "3000円", lunch: "あり"),
            makeShop(id: "M1", averageBudget: "ランチ900円", lunch: "あり"),
        ]
        let searcher = FakeShopSearcher([.success(ShopSearchResult(totalCount: 2, start: 1, shops: shops))])
        var changes: [MapConditionChange] = []
        let viewModel = ShopMapViewModel(query: query, searcher: searcher) { changes.append($0) }
        await viewModel.loadIfNeeded()
        #expect(viewModel.selectedShopID == "U1")

        await viewModel.select(lunchBudget: .upTo1000)

        #expect(viewModel.shops.map(\.id) == ["M1", "U1"])
        #expect(viewModel.selectedShopID == "M1")
        #expect(changes == [.lunchBudget(.upTo1000)])
        #expect(searcher.queries.count == 1)

        await viewModel.select(lunchBudget: .upTo1000)
        #expect(changes.count == 1)
    }

    /// 夜の予算で絞っているときにランチを選ぶと、夜の絞り込みを外して読み直す（予算はどちらか一方）。
    @Test func choosingLunchWhileFilteringByDinnerSearchesAgainWithoutTheDinnerBudget() async throws {
        let searcher = FakeShopSearcher([
            .success(try makePage(start: 1, count: 5, total: 5)),
            .success(try makePage(start: 1, count: 5, total: 5)),
        ])
        var dinnerQuery = query
        dinnerQuery.budgets = [.upTo3000]
        let viewModel = ShopMapViewModel(query: dinnerQuery, searcher: searcher)
        await viewModel.loadIfNeeded()

        await viewModel.select(lunchBudget: .upTo1000)

        #expect(searcher.queries.count == 2)
        #expect(searcher.queries.last?.budgets.isEmpty == true)
        #expect(viewModel.query.lunchBudget == .upTo1000)
    }
}
