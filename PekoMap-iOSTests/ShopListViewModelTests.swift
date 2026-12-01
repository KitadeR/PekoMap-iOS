import Foundation
import Testing

@testable import PekoMap_iOS

struct ShopListViewModelTests {
    private let query = ShopSearchQuery(latitude: 35.658, longitude: 139.7016, range: .m1000)

    private func shopIDs(_ state: ShopListViewModel.State) -> [String] {
        guard case .loaded(let shops, _, _) = state else { return [] }
        return shops.map(\.id)
    }

    @Test func showsFirstPageWithTotalCount() async throws {
        let searcher = FakeShopSearcher([.success(try makePage(start: 1, count: 20, total: 45))])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)
        #expect(viewModel.state == .loading)

        await viewModel.loadIfNeeded()

        guard case .loaded(let shops, let totalCount, let more) = viewModel.state else {
            Issue.record("一覧が表示されていない: \(viewModel.state)")
            return
        }
        #expect(shops.count == 20)
        #expect(totalCount == 45)
        #expect(more == .available)
        #expect(searcher.queries.first?.start == 1)
        #expect(searcher.queries.first?.range == .m1000)
    }

    @Test func appendsNextPageAndFinishesAtTheEnd() async throws {
        let searcher = FakeShopSearcher([
            .success(try makePage(start: 1, count: 20, total: 25)),
            .success(try makePage(start: 21, count: 5, total: 25)),
        ])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        await viewModel.loadNextPage()

        #expect(searcher.queries.map(\.start) == [1, 21])
        #expect(shopIDs(viewModel.state).count == 25)
        guard case .loaded(_, _, let more) = viewModel.state else {
            Issue.record("一覧が表示されていない")
            return
        }
        #expect(more == .finished)

        // 読み終えたあとに一番下が見えても、もう読まない。
        await viewModel.loadNextPage()
        #expect(searcher.queries.count == 2)
    }

    @Test func showsEmptyWhenNoShopsAreFound() async throws {
        let searcher = FakeShopSearcher([.success(try makePage(start: 1, count: 0, total: 0))])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)

        await viewModel.loadIfNeeded()

        #expect(viewModel.state == .empty)
    }

    @Test func showsErrorOnFirstPageAndRetries() async throws {
        let searcher = FakeShopSearcher([.networkError, .success(try makePage(start: 1, count: 3, total: 3))])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)

        await viewModel.loadIfNeeded()
        #expect(viewModel.state == .failed(.network))

        await viewModel.retry()
        #expect(shopIDs(viewModel.state) == ["J1", "J2", "J3"])
    }

    /// 2 ページ目で失敗しても、読めた店は消さずに残す。
    @Test func keepsShopsWhenNextPageFails() async throws {
        let searcher = FakeShopSearcher([
            .success(try makePage(start: 1, count: 20, total: 40)),
            .networkError,
            .success(try makePage(start: 21, count: 20, total: 40)),
        ])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        await viewModel.loadNextPage()
        guard case .loaded(let shops, _, let more) = viewModel.state else {
            Issue.record("一覧が消えている: \(viewModel.state)")
            return
        }
        #expect(shops.count == 20)
        #expect(more == .failed(.network))

        await viewModel.loadNextPage()
        #expect(shopIDs(viewModel.state).count == 40)
    }

    /// 一番下の行が何度表示されても、読み込み中は同じページを重ねて読まない。
    @Test func doesNotLoadTheSamePageTwice() async throws {
        let searcher = FakeShopSearcher([
            .success(try makePage(start: 1, count: 20, total: 40)),
            .success(try makePage(start: 21, count: 20, total: 40)),
        ])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        searcher.pause()
        let first = Task { await viewModel.loadNextPage() }
        await settle()
        await viewModel.loadNextPage()
        searcher.resume()
        await first.value

        #expect(searcher.queries.map(\.start) == [1, 21])
        #expect(shopIDs(viewModel.state).count == 40)
    }

    /// 詳細画面から戻ると `.task` がまた呼ばれるが、読み込み済みなら読み直さない。
    @Test func doesNotReloadWhenReturningToTheScreen() async throws {
        let searcher = FakeShopSearcher([.success(try makePage(start: 1, count: 5, total: 5))])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        await viewModel.loadIfNeeded()

        #expect(searcher.queries.count == 1)
    }

    /// 画面を閉じて止まったことは、エラーとして出さない。
    @Test func doesNotShowCancellationAsError() async throws {
        let searcher = FakeShopSearcher([.cancelled, .success(try makePage(start: 1, count: 1, total: 1))])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)

        await viewModel.loadIfNeeded()
        #expect(viewModel.state == .loading)

        // 次に開いたときは読み直せる。
        await viewModel.loadIfNeeded()
        #expect(shopIDs(viewModel.state) == ["J1"])
    }

    /// 同じ店が次のページにも入っていたら、2 回出さない。
    @Test func skipsDuplicatedShopsAcrossPages() async throws {
        let searcher = FakeShopSearcher([
            .success(try makePage(start: 1, count: 3, total: 5)),
            .success(try makePage(start: 3, count: 3, total: 5)),
        ])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        await viewModel.loadNextPage()

        #expect(shopIDs(viewModel.state) == ["J1", "J2", "J3", "J4", "J5"])
    }

    @Test(arguments: [
        (HotPepperAPIError.missingAPIKey, ShopListViewModel.LoadError.missingAPIKey),
        (.api(code: 2000, message: "APIキーが正しくありません"), .configuration),
        (.api(code: 1000, message: "サーバ障害"), .server),
        (.httpStatus(503), .server),
    ])
    func groupsAPIErrorsByWhatTheUserCanDo(error: HotPepperAPIError, expected: ShopListViewModel.LoadError) async {
        let viewModel = ShopListViewModel(query: query, searcher: FakeShopSearcher([.apiError(error)]))

        await viewModel.loadIfNeeded()

        #expect(viewModel.state == .failed(expected))
        // 設定の問題は使う人がやり直しても直らないので、「もう一度読み込む」を出さない。
        #expect(expected.isRetryable == (expected == .server))
    }

    // MARK: - 0 件のとき（#32）

    /// 0 件なら、絞り込みはそのままで範囲だけ 1 段広げ、この画面のまま探し直す。
    @Test func searchesWiderRangeWhenEmpty() async throws {
        var filtered = query
        filtered.features = [.privateRoom]
        let searcher = FakeShopSearcher([
            .success(try makePage(start: 1, count: 0, total: 0)),
            .success(try makePage(start: 1, count: 2, total: 2)),
        ])
        let viewModel = ShopListViewModel(query: filtered, searcher: searcher)
        await viewModel.loadIfNeeded()
        #expect(viewModel.widerRange == .m2000)

        await viewModel.searchWider()

        #expect(searcher.queries.map(\.range) == [.m1000, .m2000])
        #expect(searcher.queries.last?.features == [.privateRoom])
        #expect(searcher.queries.last?.start == 1)
        #expect(viewModel.query.range == .m2000)
        #expect(shopIDs(viewModel.state) == ["J1", "J2"])
    }

    /// 3km は API の上限なので、それ以上は広げない。
    @Test func doesNotWidenBeyondThreeKilometers() async throws {
        var farthest = query
        farthest.range = .m3000
        let searcher = FakeShopSearcher([.success(try makePage(start: 1, count: 0, total: 0))])
        let viewModel = ShopListViewModel(query: farthest, searcher: searcher)
        await viewModel.loadIfNeeded()

        await viewModel.searchWider()

        #expect(viewModel.widerRange == nil)
        #expect(searcher.queries.count == 1)
        #expect(viewModel.state == .empty)
    }

    /// 0 件ではないとき（一覧が出ているとき）に呼ばれても、探し直さない。
    @Test func searchWiderDoesNothingUnlessEmpty() async throws {
        let searcher = FakeShopSearcher([.success(try makePage(start: 1, count: 1, total: 1))])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        await viewModel.searchWider()

        #expect(searcher.queries.count == 1)
        #expect(viewModel.query.range == .m1000)
    }

    @Test(arguments: [
        (SearchRange.m1000, false, "1km 以内にはお店がありませんでした。"),
        (.m1000, true, "1km 以内には、この条件のお店がありませんでした。範囲を広げるか、絞り込みの条件を減らしてみてください。"),
        (.m3000, false, "3km 以内にもお店がありませんでした。場所を変えて、もう一度探してみてください。"),
        (.m3000, true, "3km 以内には、この条件のお店がありませんでした。絞り込みの条件を減らすか、場所を変えてみてください。"),
    ])
    func emptyMessageTellsWhatToDoNext(range: SearchRange, hasFilters: Bool, expected: String) {
        var condition = query
        condition.range = range
        condition.features = hasFilters ? [.lunch] : []
        let viewModel = ShopListViewModel(query: condition, searcher: FakeShopSearcher([]))

        #expect(viewModel.emptyMessage == expected)
    }

    @Test func widerRangeStepsUpToThreeKilometers() {
        #expect(SearchRange.allCases.map(\.wider) == [.m500, .m1000, .m2000, .m3000, nil])
    }

    // MARK: - ランチの予算で並べる（#48）

    private func lunchPage(_ shops: [Shop], total: Int) -> ShopSearchResult {
        ShopSearchResult(totalCount: total, start: 1, shops: shops)
    }

    /// ランチの予算を選ぶと、読み直さずに並べ直す（API に渡さない条件なので通信しない）。
    @Test func lunchBudgetReordersWithoutSearchingAgain() async throws {
        let shops = try [
            makeShop(id: "U1", averageBudget: "3000円", lunch: "あり"),
            makeShop(id: "M1", averageBudget: "ランチ900円", lunch: "あり"),
        ]
        let searcher = FakeShopSearcher([.success(lunchPage(shops, total: 2))])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()

        viewModel.setLunchBudget(.upTo1000)

        #expect(shopIDs(viewModel.state) == ["M1", "U1"])
        #expect(searcher.queries.count == 1)

        viewModel.setLunchBudget(nil)

        #expect(shopIDs(viewModel.state) == ["U1", "M1"])
    }

    /// 予算に合わない店を出さなくても、次のページは API の件数の続きから読む。
    @Test func nextPageStartsAfterEveryLoadedShopEvenWhenSomeAreHidden() async throws {
        let first = try [
            makeShop(id: "X1", averageBudget: "ランチ2000円", lunch: "あり"),
            makeShop(id: "M1", averageBudget: "ランチ900円", lunch: "あり"),
        ]
        var lunchQuery = query
        lunchQuery.lunchBudget = .upTo1000
        let searcher = FakeShopSearcher([
            .success(ShopSearchResult(totalCount: 3, start: 1, shops: first)),
            .success(
                ShopSearchResult(totalCount: 3, start: 3, shops: [try makeShop(id: "M2", averageBudget: "ランチ800円")])),
        ])
        let viewModel = ShopListViewModel(query: lunchQuery, searcher: searcher)
        await viewModel.loadIfNeeded()
        #expect(shopIDs(viewModel.state) == ["M1"])

        await viewModel.loadNextPage()

        #expect(searcher.queries.last?.start == 3)
        #expect(shopIDs(viewModel.state) == ["M1", "M2"])
    }

    /// 合う店が 1 軒も無いときは案内を出し、タップで閉じたら条件を変えるまで出さない。
    @Test func lunchNoticeAppearsWhenNothingMatchesUntilDismissed() async throws {
        let shops = try [makeShop(id: "U1", averageBudget: "3000円", lunch: "あり")]
        let searcher = FakeShopSearcher([.success(lunchPage(shops, total: 1))])
        let viewModel = ShopListViewModel(query: query, searcher: searcher)
        await viewModel.loadIfNeeded()
        #expect(viewModel.lunchNoticeMessage == nil)

        viewModel.setLunchBudget(.upTo1000)
        #expect(viewModel.lunchNoticeMessage == LunchBudget.upTo1000.noMatchMessage)

        viewModel.dismissLunchNotice()
        #expect(viewModel.lunchNoticeMessage == nil)

        viewModel.setLunchBudget(.upTo1500)
        #expect(viewModel.lunchNoticeMessage == LunchBudget.upTo1500.noMatchMessage)
    }
}
