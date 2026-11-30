import Foundation
import Observation

/// 地図の画面（検索結果）の状態と処理。お店の読み込みは `ShopListViewModel` に任せ、ここでは
/// 「どのお店を見ているか」「ピンをどの大きさで出すか」「次のページをいつ読むか」「条件を変えて探し直す」を受け持つ。
/// 地図や SwiftUI に頼らない計算だけを置き、単体テストで確かめられるようにする。
@Observable
final class ShopMapViewModel {
    /// ピンの見せ方。写真の大きさ（pt）と、名前を出すか・カードの形にするか。
    ///
    /// Figma「📌 地図の画面（まとめ）」の P4 で、Rhyme の地図を参考に決めた。Rhyme は画面の真ん中に近いかではなく、
    /// ピンのまわりに空きがあるかで見せ方を変えている（周りにほかのピンが近いと小さな丸のまま、離れていると写真や
    /// カードになる。11/30 にるわさんの画面録画で確かめた）。拡大するとお店どうしが画面の上で離れるので、
    /// 結果として「近づくほど大きくなる」動きになる。
    struct PinStyle: Equatable {
        var size: Double
        var showsName: Bool = false
        var showsCard: Bool = false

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
    /// スワイプしても待たずに済む（11/30 るわさん「10 枚目見た時に 21 枚目から 20 枚分を読み込む」）。
    static let prefetchDistance = 10
    let list: ShopListViewModel
    /// 下のカードで見ているお店。カードのスワイプとピンを押したときの両方で変わる。
    var selectedShopID: String?
    /// お店ごとのピンの見せ方。地図が動くたびに決め直す。
    private(set) var pinStyles: [String: PinStyle] = [:]

    init(list: ShopListViewModel) {
        self.list = list
    }

    convenience init(query: ShopSearchQuery, searcher: any ShopSearching = HotPepperAPIClient()) {
        self.init(list: ShopListViewModel(query: query, searcher: searcher))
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
        await list.searchWider()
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
        var styles: [String: PinStyle] = [:]
        // お店は 1 ページ 20 件ずつ増え、多くても数百件なので、全部の組み合わせを比べても間に合う。
        for (index, shop) in shops.enumerated() {
            var neighbors: [(distance: Double, isBefore: Bool)] = []
            for other in shops.indices where other != index {
                let dx = points[other].x - points[index].x
                let dy = points[other].y - points[index].y
                neighbors.append(((dx * dx + dy * dy).squareRoot(), priority(of: other) < priority(of: index)))
            }
            styles[shop.id] = Self.style(neighbors: neighbors)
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
    /// 場所を譲る（11/30 るわさん：拡大しても、もう 1 軒が近くにあると大きくならなかった。同じ建物のお店は緯度経度が
    /// まったく同じなので、見た目は 2 軒でも 3 軒重なっていることがある）。譲った側は小さいままで、大きいピンの下に入る。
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

    /// ピンの見せ方。見ているお店は、周りが混んでいても見つけやすいよう、写真を少し大きくする。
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
        await research(next)
    }

    func change(genre: ShopGenre?) async {
        var next = query
        next.genre = genre
        await research(next)
    }

    /// 予算の区切りを選ぶ・外す。API に渡せるコードの数を超える区切りは選べない（`DinnerBudget` のコメント）。
    func toggle(budget: DinnerBudget) async {
        var next = query
        if next.budgets.contains(budget) {
            next.budgets.remove(budget)
        } else {
            guard budget.canBeAdded(to: next.budgets) else { return }
            next.budgets.insert(budget)
        }
        await research(next)
    }

    func clearBudgets() async {
        var next = query
        next.budgets = []
        await research(next)
    }

    private func research(_ next: ShopSearchQuery) async {
        selectedShopID = nil
        await list.research(with: next)
        selectFirstShopIfNeeded()
    }

    private func selectFirstShopIfNeeded() {
        if selectedShop == nil {
            selectedShopID = shops.first?.id
        }
    }
}
