import Foundation
import Observation

/// ホームの状態と処理。現在地の取得・時間帯のカードの読み込み・検索の条件づくりを View から切り離す。
@Observable
final class HomeViewModel {
    /// 現在地の取得の状態。「取得中なのに失敗の案内も出ている」のような組み合わせを作らないよう 1 つにまとめる。
    enum LocationState: Equatable {
        /// まだ取得を始めていない。
        case idle
        /// 位置情報の確認にまだ答えていない。OS の確認をいきなり出さず、先に使う理由を全画面で伝えて、
        /// 「続ける」を押してから確認を出す（Apple HIG「Privacy」の、確認の前に出す画面の決まり）。
        case needsPermission
        case locating
        case located(Coordinate)
        /// 許可が無い、または端末全体の位置情報サービスがオフ。設定アプリでしか直せない。
        case denied
        /// 許可はあるが、位置を特定できなかった。もう一度試せば取れることがある。
        case unavailable
    }

    /// 時間帯のカード 1 枚の状態。写真が読めなくてもカードは出す（文字だけにする）ので、失敗は画面いっぱいには出さない。
    /// カードごとの検索は別のタスクで同時に走らせ、結果をこの型で受け取るので、メインアクターに縛らない。
    nonisolated enum CardState: Equatable, Sendable {
        case loading
        case loaded([Shop])
        case failed
    }

    private(set) var locationState: LocationState = .idle
    /// 検索のシートで選んでいる条件。ホームが持つので、アプリを開いている間はシートを閉じても残る。
    var conditions = SearchConditions()
    /// 今の時間に出すカード。画面を作った時刻で決め、読み込むたびにその時刻で決め直す。
    private(set) var cards: [HomeCard] = []
    private(set) var cardStates: [HomeCard: CardState] = [:]
    /// おおよその位置の案内を、使う人が ✕ で閉じたか。アプリを閉じるまでは出さない。
    private(set) var isAccuracyNoticeDismissed = false

    @ObservationIgnored private let locationProvider: LocationProvider
    @ObservationIgnored private let searcher: any ShopSearching
    @ObservationIgnored private let now: () -> Date

    init(
        locationProvider: LocationProvider = LocationProvider(),
        searcher: any ShopSearching = HotPepperAPIClient(),
        now: @escaping () -> Date = Date.init
    ) {
        self.locationProvider = locationProvider
        self.searcher = searcher
        self.now = now
        // どのカードを出すかは時刻だけで決まるので、現在地や検索を待たずに決めておく。読み込み中もカードの形を
        // 先に出せ、読み終わったときに枠が増えて下の中身が押し下げられることがない。
        cards = HomeCard.cards(at: now())
    }

    /// 位置情報の許可の状態。画面はこれが変わったときに `updateLocationIfNeeded()` を呼び、
    /// 設定アプリで許可して戻ってきたことに気づく。
    var locationAuthorization: LocationAuthorization {
        locationProvider.authorization
    }

    var coordinate: Coordinate? {
        if case .located(let coordinate) = locationState { return coordinate }
        return nil
    }

    /// 地図の画面に渡す条件。現在地が取れるまでは nil にして、探すボタンを押せないようにする。
    var searchQuery: ShopSearchQuery? {
        coordinate.map { conditions.query(at: $0) }
    }

    /// 先頭のカード。「近くの〇〇」の見出しとお店はこれに合わせる。
    var leadCard: HomeCard? { cards.first }

    /// 「近くの〇〇」に並べるお店。先頭のカードの写真と同じ検索の結果なので、通信は増えない。
    var nearbyShops: [Shop] {
        guard let leadCard, case .loaded(let shops) = cardStates[leadCard] else { return [] }
        return shops
    }

    func state(of card: HomeCard) -> CardState {
        cardStates[card] ?? .loading
    }

    /// 時刻の表示（「12:10 ・ お昼」）。
    var timeCaption: String {
        let date = now()
        return "\(date.formatted(date: .omitted, time: .shortened)) ・ \(HomeCard.timeOfDayName(at: date))"
    }

    /// カードを押したとき。カードの条件を選んだ状態にする（覚えていた条件よりカードを優先する。押したカードの意味と
    /// 合わせるため）。
    func choose(_ card: HomeCard) {
        conditions = card.preset(range: conditions.range, at: now())
    }

    /// 「近くの〇〇」の「地図で見る」で渡す条件。先頭のカードの検索と同じお店が出るようにする。
    var nearbyMapQuery: ShopSearchQuery? {
        guard let coordinate, let leadCard else { return nil }
        var query = leadCard.photoQuery(at: coordinate, range: conditions.range)
        query.count = ShopSearchQuery(latitude: 0, longitude: 0).count
        return query
    }

    // MARK: - 現在地

    /// 画面の表示時と、位置情報の許可が変わったときに呼ぶ。必要なときだけ現在地を取り直す。
    func updateLocationIfNeeded() async {
        switch locationState {
        case .idle where locationProvider.authorization == .notDetermined:
            locationState = .needsPermission
        case .idle:
            await fetchLocation()
        // 案内を出している間に、設定アプリで許可や拒否をして戻ってきたときは、案内をやめて取りに行く。
        case .needsPermission where locationProvider.authorization != .notDetermined:
            await fetchLocation()
        case .denied where locationProvider.authorization == .authorized:
            await fetchLocation()
        case .needsPermission, .locating, .located, .denied, .unavailable:
            break
        }
    }

    /// アプリに戻ってきたときに呼ぶ。許可の状態を読み直し、変わっていれば画面が `updateLocationIfNeeded()` を呼ぶ。
    func refreshLocationAuthorization() {
        locationProvider.refreshAuthorization()
    }

    /// 案内の「続ける」。現在地を取りに行くと、まだ答えていないので OS が位置情報の確認を出す。
    /// 答えるまで待ち、許可されたら現在地、許可されなかったら `.denied` になる。
    func requestPermission() async {
        await fetchLocation()
    }

    /// 現在地を取得する。「もう一度取得」ボタンからも呼ぶ。カードの読み込みは、現在地と範囲が決まったときに画面から
    /// `loadCards()` を呼ぶ（範囲を変えたときにも読み直すため）。
    func fetchLocation() async {
        // 許可ダイアログの回答で許可の状態が変わると、画面から再び呼ばれる。取得中の問い合わせを重ねない。
        guard locationState != .locating else { return }
        locationState = .locating
        do {
            locationState = .located(try await locationProvider.currentCoordinate())
        } catch LocationError.denied {
            locationState = .denied
        } catch {
            locationState = .unavailable
        }
    }

    // MARK: - おおよその位置の案内

    /// 「正確な位置」がオフで、現在地が取れていて、まだ閉じていないときに案内を出す。おおよその位置は数 km ずれることが
    /// あり、半径 300m〜3km で探すと、何の説明もなく別の場所のお店が出てしまうため。
    var showsAccuracyNotice: Bool {
        coordinate != nil && locationProvider.isAccuracyReduced && !isAccuracyNoticeDismissed
    }

    func dismissAccuracyNotice() {
        isAccuracyNoticeDismissed = true
    }

    /// 案内の「正確な位置を使う」。今回だけ正確な位置を頼み、許可されたら現在地を取り直す（取り直した現在地で、画面が
    /// 時間帯のカードを読み直す）。許可されなかったら何もせず、案内は残す。
    func requestPreciseLocation() async {
        await locationProvider.requestFullAccuracy()
        guard !locationProvider.isAccuracyReduced else { return }
        await fetchLocation()
    }

    // MARK: - 時間帯のカード

    /// カードごとに検索する。順番に待つと遅いので、全部を同時に送る（渋谷 3km で 1 回 100 件より、
    /// 4 回同時に 10 件ずつの方が速かった）。1 枚が失敗しても、ほかのカードはそのまま出す。
    func loadCards() async {
        guard let coordinate else { return }
        let cards = HomeCard.cards(at: now())
        self.cards = cards
        cardStates = Dictionary(uniqueKeysWithValues: cards.map { ($0, .loading) })
        let range = conditions.range
        let searcher = searcher
        await withTaskGroup(of: (HomeCard, CardState?).self) { group in
            for card in cards {
                let query = card.photoQuery(at: coordinate, range: range)
                group.addTask {
                    do {
                        let result = try await searcher.searchShops(query)
                        return (card, .loaded(result.shops))
                    } catch is CancellationError {
                        // 画面が消えて止めたときは、失敗として出さない。
                        return (card, nil)
                    } catch {
                        return (card, .failed)
                    }
                }
            }
            for await (card, state) in group {
                if let state {
                    cardStates[card] = state
                }
            }
        }
    }
}
