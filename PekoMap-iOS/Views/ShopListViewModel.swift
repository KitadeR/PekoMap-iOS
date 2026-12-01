import Foundation
import Observation

/// 検索結果画面の状態と処理。検索・次のページの読み込み・エラーの振り分けを View から切り離す。
@Observable
final class ShopListViewModel {
    /// 画面の状態。「読み込み中なのにエラーも出ている」のような、ありえない組み合わせを作らないよう 1 つにまとめる。
    enum State: Equatable {
        /// 1 ページ目を読み込んでいる。
        case loading
        /// 条件に合うお店が 0 件。
        case empty
        /// 1 ページ目を読み込めなかった。まだ何も出ていないので、画面いっぱいに理由を出す。
        case failed(LoadError)
        /// 1 件以上読めた。`more` は次のページの状態。
        case loaded(shops: [Shop], totalCount: Int, more: MoreState)
    }

    /// 次のページの状態。2 ページ目以降の失敗では、読めた店を消さずに一番下だけで知らせるため、
    /// 1 ページ目の状態とは分けて持つ。
    enum MoreState: Equatable {
        /// 次のページがあり、まだ読んでいない。
        case available
        case loading
        case failed(LoadError)
        /// 全件読み終えた。
        case finished
    }

    /// 画面に出すエラーの種類。API クライアントのエラーをそのまま画面に出すと、
    /// 使う人には意味のない区別（HTTP のステータスなど）まで見せることになるので、対処が変わる単位にまとめる。
    enum LoadError: Equatable {
        /// 通信できなかった。電波の届く場所でやり直せば直る。
        case network
        /// API キーが正しくない・使えない IP アドレス。アプリ側の設定の問題で、使う人がやり直しても直らない。
        case configuration
        /// API キーが入っていない。`Secrets.xcconfig` は Git に入らないので、リポジトリから取ってそのまま
        /// ビルドしたときに起きる。使う人への案内は `configuration` と同じで、開発用のビルドでだけ入れ方を出す。
        case missingAPIKey
        /// サーバ側の問題や、想定外の応答。時間をおけば直ることがある。
        case server

        init(_ error: any Error) {
            switch error {
            case is URLError:
                self = .network
            case HotPepperAPIError.missingAPIKey:
                self = .missingAPIKey
            // 2000 は公式リファレンスで「API キーまたは IP アドレスの認証エラー」。
            case HotPepperAPIError.api(code: 2000, _):
                self = .configuration
            default:
                self = .server
            }
        }

        /// もう一度読み込めば直る見込みがあるか。設定の問題ではボタンを出しても直らないので出さない。
        var isRetryable: Bool {
            switch self {
            case .network, .server: true
            case .configuration, .missingAPIKey: false
            }
        }
    }

    /// 0 件のときに範囲を広げて探し直すと変わるので `var`。画面の外からは変えない。
    private(set) var query: ShopSearchQuery
    private(set) var state: State = .loading

    /// ランチの予算を選んでいて、合うと分かるお店が 1 軒も無いときの案内を、使う人が閉じたか。
    private(set) var isLunchNoticeDismissed = false

    @ObservationIgnored private let searcher: any ShopSearching
    /// 1 ページ目の読み込み中か。`.task` は画面に戻るたびに呼ばれるので、読み込みを重ねないために持つ。
    @ObservationIgnored private var isLoadingFirstPage = false
    /// API が返した順（近い順）のままのお店。ランチの予算で並べ替えたり、合わないお店を除いたりしても、次のページを
    /// 何件目から読むかは API の件数で数える必要があるので、並べ替える前のものを持っておく。
    @ObservationIgnored private var loadedShops: [Shop] = []
    /// 予算に合うと分かったお店の数（`LunchOrdering`）。
    @ObservationIgnored private var lunchMatchCount = 0

    init(query: ShopSearchQuery, searcher: any ShopSearching = HotPepperAPIClient()) {
        self.query = query
        self.searcher = searcher
    }

    /// 画面の表示時に呼ぶ。詳細画面から戻ったときにも呼ばれるが、読み込み済みなら何もしない
    /// （読み直すとスクロール位置と読んだページが消えるため）。
    func loadIfNeeded() async {
        guard state == .loading, !isLoadingFirstPage else { return }
        isLoadingFirstPage = true
        defer { isLoadingFirstPage = false }
        do {
            let result = try await searcher.searchShops(firstPageQuery)
            loadedShops = result.shops
            state =
                result.shops.isEmpty
                ? .empty
                : .loaded(shops: orderedShops(), totalCount: result.totalCount, more: Self.more(after: result))
        } catch is CancellationError {
            // 画面を閉じて止まっただけなので、エラーとして出さない。`.loading` のまま残し、次に開いたら読み直す。
        } catch {
            state = .failed(LoadError(error))
        }
    }

    /// 1 ページ目の「もう一度読み込む」。
    func retry() async {
        guard case .failed = state else { return }
        state = .loading
        await loadIfNeeded()
    }

    /// 0 件のときに、1 段広げて探し直せる範囲。3km（API の上限）なら nil で、広げるボタンは出さない。
    var widerRange: SearchRange? {
        query.range.wider
    }

    /// 0 件のときの説明。何が見つからなかったかと、次にできることを書く（#32・Apple HIG「Writing」）。
    var emptyMessage: String {
        let range = query.range.label
        switch (widerRange, query.hasFilters) {
        case (.some, false):
            return "\(range) 以内にはお店がありませんでした。"
        case (.some, true):
            return "\(range) 以内には、この条件のお店がありませんでした。範囲を広げるか、絞り込みの条件を減らしてみてください。"
        case (nil, false):
            return "\(range) 以内にもお店がありませんでした。場所を変えて、もう一度探してみてください。"
        case (nil, true):
            return "\(range) 以内には、この条件のお店がありませんでした。絞り込みの条件を減らすか、場所を変えてみてください。"
        }
    }

    /// 0 件のときの「〇km で探し直す」。絞り込みはそのままで範囲だけ 1 段広げ、この画面のまま読み直す。
    /// 検索条件画面に戻って選び直す手間を省くため（#32）。
    func searchWider() async {
        guard state == .empty, let wider = widerRange else { return }
        query.range = wider
        state = .loading
        await loadIfNeeded()
    }

    /// 地図の画面のチップで範囲・ジャンル・予算を変えたときに呼ぶ。読み込んだお店を捨てて、新しい条件で 1 ページ目から読み直す。
    func research(with newQuery: ShopSearchQuery) async {
        guard newQuery != query else { return }
        query = newQuery
        isLunchNoticeDismissed = false
        state = .loading
        await loadIfNeeded()
    }

    /// ランチの予算を変える。API には渡さない条件なので読み直さず、読み込んだお店を並べ直すだけにする（通信を増やさず、
    /// すぐ結果が変わるようにするため）。
    func setLunchBudget(_ budget: LunchBudget?) {
        guard budget != query.lunchBudget else { return }
        query.lunchBudget = budget
        isLunchNoticeDismissed = false
        if case .loaded(_, let totalCount, let more) = state {
            state = .loaded(shops: orderedShops(), totalCount: totalCount, more: more)
        }
    }

    /// ランチの予算を選んでいて、合うと分かるお店が 1 軒も無く、まだ閉じていないときに案内を出す。
    /// 次のページで合うお店が見つかったら消える。
    var lunchNoticeMessage: String? {
        guard case .loaded = state, let budget = query.lunchBudget, lunchMatchCount == 0, !isLunchNoticeDismissed
        else { return nil }
        return budget.noMatchMessage
    }

    /// 案内をタップしたとき。条件を変えるまでは出さない。
    func dismissLunchNotice() {
        isLunchNoticeDismissed = true
    }

    /// 一覧の一番下が見えたとき、と 2 ページ目以降の「もう一度読み込む」で呼ぶ。
    func loadNextPage() async {
        guard case .loaded(let shops, let totalCount, let more) = state else { return }
        switch more {
        case .available, .failed:
            break
        case .loading, .finished:
            // 読み込み中に何度呼ばれても、同じページを重ねて読まない。
            return
        }
        state = .loaded(shops: shops, totalCount: totalCount, more: .loading)

        var next = firstPageQuery
        next.start = loadedShops.count + 1
        do {
            let result = try await searcher.searchShops(next)
            // ページの間にお店の並びが変わると、同じ店が 2 回返ることがある。一覧は店の ID で行を区別するので、
            // 重ねて出さないよう、すでにある店は足さない。
            let knownIDs = Set(loadedShops.map(\.id))
            loadedShops += result.shops.filter { !knownIDs.contains($0.id) }
            // 足したお店も含めて、同じ決まりで並べ直す（ランチをしていないお店がいちばん下に来るように）。
            state = .loaded(shops: orderedShops(), totalCount: result.totalCount, more: Self.more(after: result))
        } catch is CancellationError {
            // 一覧の一番下が画面から外れて止まっただけ。次に見えたらまた読むよう、読み込み前の状態に戻す。
            state = .loaded(shops: shops, totalCount: totalCount, more: more)
        } catch {
            state = .loaded(shops: shops, totalCount: totalCount, more: .failed(LoadError(error)))
        }
    }

    /// 画面に出す順。ランチの予算を選んでいなければ API の順（近い順）のまま。
    private func orderedShops() -> [Shop] {
        guard let budget = query.lunchBudget else {
            lunchMatchCount = 0
            return loadedShops
        }
        let result = LunchOrdering.order(loadedShops, by: budget)
        lunchMatchCount = result.matchCount
        // 読み込んだお店が全部「予算に合わない」と分かるお店だったときは、何も出ないより近い順で出す
        // （合うお店が無いので、案内も出る）。
        return result.shops.isEmpty ? loadedShops : result.shops
    }

    private var firstPageQuery: ShopSearchQuery {
        var first = query
        first.start = 1
        return first
    }

    private static func more(after result: ShopSearchResult) -> MoreState {
        result.hasMore ? .available : .finished
    }
}
