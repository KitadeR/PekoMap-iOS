import Foundation
import Observation

/// 地図の画面（検索結果）の状態と処理。お店の読み込みは `ShopListViewModel` に任せ、ここでは
/// 「どのお店を見ているか」「ピンをどの大きさで出すか」「次のページをいつ読むか」「条件を変えて探し直す」を受け持つ。
/// 地図や SwiftUI に頼らない計算だけを置き、単体テストで確かめられるようにする。
@Observable
final class ShopMapViewModel {
    /// ピンの見せ方。写真の大きさ（pt）と、名前を出すか・カードの形にするか。
    ///
    /// 画面の真ん中に近いかではなく、ピンのまわりに空きがあるかで決める。周りにほかのピンが近いと小さい写真のまま、
    /// 離れていると写真やカードにして、ピンどうしが重なって読めなくなるのを防ぐ。拡大するとお店どうしが画面の上で
    /// 離れるので、結果として「近づくほど大きくなる」動きになる。
    struct PinStyle: Equatable {
        var size: Double
        var showsName: Bool = false
        var showsCard: Bool = false
        var isHidden: Bool = false

        /// 大きいピンに場所を譲り、その下に隠れるお店。
        static let hidden = PinStyle(size: 0, isHidden: true)
        static let small = PinStyle(size: 28)
        static let medium = PinStyle(size: 40)
        static let large = PinStyle(size: 56, showsName: true)
        static let card = PinStyle(size: 56, showsName: true, showsCard: true)

        /// いちばん近いほかのお店までの画面の上の距離（pt）から決める。それぞれの形が隣のピンに重ならない
        /// くらいの空き（カードは幅約 140pt・名前は幅約 120pt）を目安にした。
        static func style(forRoom points: Double) -> PinStyle {
            if points >= cardRoom { return .card }
            if points >= largeRoom { return .large }
            if points >= mediumRoom { return .medium }
            return .small
        }

        /// その形にするのに要る空き。
        static func room(for style: PinStyle) -> Double {
            if style.showsCard { return cardRoom }
            if style.showsName { return largeRoom }
            return mediumRoom
        }

        static let cardRoom: Double = 160
        static let largeRoom: Double = 100
        static let mediumRoom: Double = 46
    }

    /// 読み込んだお店のうち、見ているお店より後ろがこの件数以下になったら次のページを読む。
    /// 1 回の読み込みは 20 件なので、10 件目あたりを見たときに読み始めることになり、最後のカードまで
    /// スワイプしても待たずに済む。
    static let prefetchDistance = 10
    let list: ShopListViewModel
    /// 下のカードで見ているお店。カードのスワイプとピンを押したときの両方で変わる。
    var selectedShopID: String?
    /// お店ごとのピンの見せ方。地図が動くたびに決め直す。
    private(set) var pinStyles: [String: PinStyle] = [:]

    /// 最初に見せたいお店。読み込んだお店の中にあればそれを、なければ 1 件目を選ぶ。
    @ObservationIgnored private var initialShopID: String?
    /// 使う人が条件を変えたときに知らせる先（ホーム）。この画面の中だけで条件を変えると、ホームに戻って検索の画面を
    /// 開いたときに前の条件のままになるため（#54）。画面を開いただけ・読み直しただけのときは知らせない。
    @ObservationIgnored private let onConditionChange: ((MapConditionChange) -> Void)?

    init(
        list: ShopListViewModel, initialShopID: String? = nil,
        onConditionChange: ((MapConditionChange) -> Void)? = nil
    ) {
        self.list = list
        self.initialShopID = initialShopID
        self.onConditionChange = onConditionChange
    }

    convenience init(
        query: ShopSearchQuery, initialShopID: String? = nil, searcher: any ShopSearching = HotPepperAPIClient(),
        onConditionChange: ((MapConditionChange) -> Void)? = nil
    ) {
        self.init(
            list: ShopListViewModel(query: query, searcher: searcher), initialShopID: initialShopID,
            onConditionChange: onConditionChange
        )
    }

    var query: ShopSearchQuery { list.query }

    /// 読み込めたお店。読み込み中・0 件・エラーのときは空。
    var shops: [Shop] {
        if case .loaded(let shops, _, _) = list.state { return shops }
        return []
    }

    var selectedShop: Shop? {
        shops.first { $0.id == selectedShopID }
    }

    /// 画面の表示時に呼ぶ。最初のお店を選んでおき、開いてすぐ下のカードが出るようにする。
    func loadIfNeeded() async {
        await list.loadIfNeeded()
        selectFirstShopIfNeeded()
    }

    /// 1 ページ目の「もう一度読み込む」。
    func retry() async {
        await list.retry()
        selectFirstShopIfNeeded()
    }

    /// 0 件のときの「〇km で探し直す」。
    func searchWider() async {
        let before = query.range
        await list.searchWider()
        if query.range != before {
            onConditionChange?(.range(query.range))
        }
        selectFirstShopIfNeeded()
    }

    /// 選んでいるお店が変わったときに呼ぶ。残りが少なくなっていたら、次のページを先に読む。
    func selectionDidChange() async {
        guard let selectedShopID, let index = shops.firstIndex(where: { $0.id == selectedShopID }) else { return }
        if shops.count - 1 - index <= Self.prefetchDistance {
            await list.loadNextPage()
        }
    }

    /// 地図が動いたときに呼ぶ。お店ごとに、画面の上でいちばん近いほかのお店までの距離を測り、ピンの見せ方を決め直す。
    /// - Parameters:
    ///   - latitudeDelta: 地図に見えている縦の範囲（緯度の度）
    ///   - mapHeight: 地図の縦の大きさ（pt）
    func cameraDidChange(latitudeDelta: Double, mapHeight: Double) {
        guard latitudeDelta > 0, mapHeight > 0 else { return }
        let pointsPerDegree = mapHeight / latitudeDelta
        let shops = shops
        // 経度 1 度の長さは緯度によって縮むので、お店のあたりの緯度で直す（地図はこの範囲ではほぼ縦横同じ縮尺）。
        let longitudeScale = cos((shops.first?.latitude ?? 0) * .pi / 180)
        let points = shops.map {
            (x: $0.longitude * longitudeScale * pointsPerDegree, y: $0.latitude * pointsPerDegree)
        }
        // お店は 1 ページ 20 件ずつ増え、多くても数百件なので、全部の組み合わせを比べても間に合う。
        let neighbors = shops.indices.map { index in
            shops.indices.filter { $0 != index }.map { other in
                let dx = points[other].x - points[index].x
                let dy = points[other].y - points[index].y
                return (
                    other: other, distance: (dx * dx + dy * dy).squareRoot(),
                    isBefore: priority(of: other) < priority(of: index)
                )
            }
        }
        var found = neighbors.map { list in Self.style(neighbors: list.map { ($0.distance, $0.isBefore) }) }
        // 場所を譲った小さいピンは、大きいピンの下に入る。どちらを手前に描くかは MapKit が決め、SwiftUI の Map からは
        // 選べないので、譲った側が大きいピンの上に重なってしまう。大きいピンが手前に見えるよう、
        // その下に入るピンは描かない（拡大して離れれば、また出てくる）。
        let original = found
        for index in shops.indices where original[index] == .small {
            let isUnderBiggerPin = neighbors[index].contains { neighbor in
                neighbor.isBefore && original[neighbor.other] != .small
                    && neighbor.distance < PinStyle.room(for: original[neighbor.other])
            }
            if isUnderBiggerPin {
                found[index] = .hidden
            }
        }
        var styles: [String: PinStyle] = [:]
        for (index, shop) in shops.enumerated() {
            styles[shop.id] = found[index]
        }
        // 見せ方が変わったときだけ入れ替え、地図を動かしている間の描き直しを減らす。
        if styles != pinStyles {
            pinStyles = styles
        }
    }

    /// 近くのお店から、ピンの見せ方を決める。
    ///
    /// 基本は、いちばん近いお店までの空きで決める（`PinStyle.style(forRoom:)`）。ただし、近くにほかのお店が 1〜2 軒しか
    /// ないときは、どれも小さいままにならないよう、優先する方（見ているお店、なければ一覧の順＝おすすめ順で前）に
    /// 場所を譲る（譲らないと、拡大しても近くにもう 1 軒あるだけで大きくならない。同じ建物のお店は緯度経度が
    /// まったく同じなので、見た目は 2 軒でも 3 軒重なっていることがある）。譲った側は大きいピンの下に入り、描かない。
    /// 3 軒以上が近くにあるとき（駅前など）は譲らず、今までどおり小さいままにして、1 件だけが大きく隠すのを防ぐ。
    static func style(neighbors: [(distance: Double, isBefore: Bool)]) -> PinStyle {
        for candidate in [PinStyle.card, .large, .medium] {
            let room = PinStyle.room(for: candidate)
            let inside = neighbors.filter { $0.distance < room }
            // 優先するお店が近くにあれば、そのお店に譲る。譲ってもらえるのは 2 軒まで。
            if !inside.contains(where: \.isBefore), inside.count <= maxYieldingNeighbors {
                return candidate
            }
        }
        return .small
    }

    /// 1 つのピンに場所を譲ってよい近くのお店の数。
    static let maxYieldingNeighbors = 2

    /// 場所を譲り合うときの優先度（小さいほど先）。見ているお店が先頭で、あとは一覧の順。一覧の順は地図を動かしても
    /// 変わらないので、少し動かしただけで大きいピンが入れ替わることもない。
    private func priority(of index: Int) -> Int {
        shops[index].id == selectedShopID ? -1 : index
    }

    /// ピンの見せ方。見ているお店は、周りが混んでいても見つけやすいよう、写真を少し大きくする
    /// （見ているお店はいちばん優先されるので、隠れることはない）。
    func pinStyle(for shop: Shop) -> PinStyle {
        let style = pinStyles[shop.id] ?? .small
        if shop.id == selectedShopID, style.size < PinStyle.medium.size {
            return .medium
        }
        return style
    }

    // MARK: - 条件を変えて探し直す（上のチップ）

    func change(range: SearchRange) async {
        var next = query
        next.range = range
        await research(next, change: .range(range))
    }

    func toggle(genre: ShopGenre) async {
        var next = query
        if next.genres.contains(genre) {
            next.genres.remove(genre)
        } else {
            next.genres.insert(genre)
        }
        await research(next, change: .genres(next.genres))
    }

    func clearGenres() async {
        var next = query
        next.genres = []
        await research(next, change: .genres([]))
    }

    /// 夜の予算の区切りを選ぶ・外す。API に渡せるコードの数を超える区切りは選べない（`DinnerBudget` のコメント）。
    /// 夜の予算を選んだら、ランチの予算は外す（予算はどちらか一方・`SearchConditions.select(lunch:)`）。
    func toggle(budget: DinnerBudget) async {
        var next = query
        if next.budgets.contains(budget) {
            next.budgets.remove(budget)
        } else {
            guard budget.canBeAdded(to: next.budgets) else { return }
            next.budgets.insert(budget)
            next.lunchBudget = nil
        }
        await research(next, change: .budgets(next.budgets))
    }

    func clearBudgets() async {
        var next = query
        next.budgets = []
        await research(next, change: .budgets([]))
    }

    /// ランチの予算を選ぶ（nil で指定しない）。選んだら夜の予算は外す（予算はどちらか一方）。
    ///
    /// ランチの予算は API に渡さない条件なので、夜の予算で絞っていなければ読み直さず、読み込んだお店を並べ直す。
    /// 夜の予算で絞っていたときは、その絞り込みを外したお店を読み直す必要がある。どちらも並びが変わるので、
    /// いちばん上（予算に合う、いちばん近いお店）から見せる。
    func select(lunchBudget: LunchBudget?) async {
        guard lunchBudget != query.lunchBudget else { return }
        if lunchBudget != nil, !query.budgets.isEmpty {
            var next = query
            next.budgets = []
            next.lunchBudget = lunchBudget
            await research(next, change: .lunchBudget(lunchBudget))
            return
        }
        onConditionChange?(.lunchBudget(lunchBudget))
        list.setLunchBudget(lunchBudget)
        selectedShopID = shops.first?.id
    }

    /// 地図の画面の上で開いた検索の画面の「この条件で探す」。現在地は今の地図のまま、条件だけを入れ替えて探し直す。
    func search(with conditions: SearchConditions) async {
        var next = query
        next.range = conditions.range
        next.genres = conditions.genres
        next.features = conditions.features
        next.budgets = conditions.budgets
        next.lunchBudget = conditions.lunchBudget
        await research(next, change: .all(conditions))
    }

    /// 新しい条件で探し直し、変えた条件をホームに知らせる。同じ条件のまま（すでに選んでいるものを選び直した）なら、
    /// 探し直さず知らせもしない。知らせるのは読み込みの前にする（読み込みに失敗しても、変えた条件は使う人が選んだもの）。
    private func research(_ next: ShopSearchQuery, change: MapConditionChange) async {
        guard next != query else { return }
        onConditionChange?(change)
        selectedShopID = nil
        await list.research(with: next)
        selectFirstShopIfNeeded()
    }

    private func selectFirstShopIfNeeded() {
        if let initialShopID, shops.contains(where: { $0.id == initialShopID }) {
            selectedShopID = initialShopID
            // 条件を変えて探し直したときは、1 件目から見せる。
            self.initialShopID = nil
            return
        }
        initialShopID = nil
        if selectedShop == nil {
            selectedShopID = shops.first?.id
        }
    }
}
