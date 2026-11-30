import Foundation
import Observation

/// 地図の画面（検索結果）の状態と処理。お店の読み込みは `ShopListViewModel` に任せ、ここでは
/// 「どのお店を見ているか」「ピンをどの大きさで出すか」「次のページをいつ読むか」「条件を変えて探し直す」を受け持つ。
/// 地図や SwiftUI に頼らない計算だけを置き、単体テストで確かめられるようにする。
@Observable
final class ShopMapViewModel {
    /// ピンの見せ方。写真の大きさ（pt）と、名前を出すか・カードの形にするか・隠すか。
    ///
    /// Figma「📌 地図の画面（まとめ）」の P4 で、Rhyme の地図を参考に決めた。Rhyme は画面の真ん中に近いかではなく、
    /// ピンのまわりに空きがあるかで見せ方を変えている（11/30 にるわさんの画面録画で確かめた）。拡大するとお店どうしが
    /// 画面の上で離れるので、結果として「近づくほど大きくなる」動きになる。
    struct PinStyle: Equatable {
        var size: Double
        var showsName: Bool = false
        var showsCard: Bool = false
        var isHidden: Bool = false

        static let hidden = PinStyle(size: 0, isHidden: true)
        static let small = PinStyle(size: 28)
        static let medium = PinStyle(size: 40)
        static let large = PinStyle(size: 56, showsName: true)
        static let card = PinStyle(size: 56, showsName: true, showsCard: true)

        /// 大きいものから順に試す形。
        static let candidates: [PinStyle] = [.card, .large, .medium, .small]

        /// 画面の上で占める大きさ（pt）。ピンはお店の場所を下の真ん中にして上に伸びる。名前は幅約 120pt、
        /// カードは幅約 156pt なので、それを含めた大きさにする（ShopMapView のピンの形と合わせる）。
        var footprint: (width: Double, height: Double) {
            if showsCard { return (156, 150) }
            if showsName { return (124, 82) }
            return (size, size)
        }
    }

    /// 地図に見えている縦の長さ（m）ごとに、出してよいいちばん大きな形。縮小しているときに 1 件だけ大きな
    /// カードになると、渋谷駅前のような混んだ場所をまるごと隠してしまうため、カードは拡大したときだけにする。
    /// 長さは仮の値（1km で探した最初の地図は縦約 3.2km）で、触って直す。
    static func largestStyle(forVisibleHeightMeters meters: Double) -> PinStyle {
        if meters >= 4_000 { return .medium }
        if meters >= 1_500 { return .large }
        return .card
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
    /// 大きいピンの下に隠れているお店の数（大きいピンのお店ごと）。
    private(set) var hiddenCounts: [String: Int] = [:]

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

    /// 地図が動いたときに呼ぶ。ピンが重ならないように、お店ごとの見せ方を決め直す。
    ///
    /// 優先する順（見ているお店 → 一覧の順＝ホットペッパーのおすすめ順）に、重ならないいちばん大きな形を選んでいく。
    /// 近くのお店どうしで「どちらも大きくならない」ことがないよう、先のお店に場所を譲る（11/30 るわさん）。
    /// 一覧の順は地図を動かしても変わらないので、少し動かしただけで大きいピンが入れ替わることもない。
    /// 大きいピンの下に隠れる小さいピンは出さず、その数を大きいピンに「+2」のように出す。
    /// - Parameters:
    ///   - latitudeDelta: 地図に見えている縦の範囲（緯度の度）
    ///   - mapHeight: 地図の縦の大きさ（pt）
    ///   - heading: 地図の回転（度・北が 0）
    func cameraDidChange(latitudeDelta: Double, mapHeight: Double, heading: Double = 0) {
        guard latitudeDelta > 0, mapHeight > 0 else { return }
        let largest = Self.largestStyle(forVisibleHeightMeters: latitudeDelta * 111_000)
        let points = screenPoints(pointsPerDegree: mapHeight / latitudeDelta, heading: heading)

        var styles: [String: PinStyle] = [:]
        var counts: [String: Int] = [:]
        // 写真以上の大きさで置いたピン（小さいピンを隠す側）。
        var placed: [(id: String, rect: PinRect)] = []
        for shop in shopsInPriorityOrder {
            guard let point = points[shop.id] else { continue }
            let candidates = PinStyle.candidates.filter {
                $0.size <= largest.size && (!$0.showsCard || largest.showsCard)
            }
            // 重ならない形が無ければ、小さいピンになる（下の候補の最後が small なので必ず決まる）。
            let style =
                candidates.first { candidate in
                    candidate == .small
                        || !placed.contains { $0.rect.overlaps(PinRect(point: point, style: candidate)) }
                } ?? .small
            if style == .small {
                // 大きいピンの下に入るなら隠し、その大きいピンの数に足す。
                let rect = PinRect(point: point, style: .small)
                if let cover = placed.first(where: { $0.rect.overlaps(rect) }) {
                    styles[shop.id] = .hidden
                    counts[cover.id, default: 0] += 1
                    continue
                }
                styles[shop.id] = .small
            } else {
                styles[shop.id] = style
                placed.append((shop.id, PinRect(point: point, style: style)))
            }
        }
        // 見せ方が変わったときだけ入れ替え、地図を動かしている間の描き直しを減らす。
        if styles != pinStyles {
            pinStyles = styles
        }
        if counts != hiddenCounts {
            hiddenCounts = counts
        }
    }

    /// ピンの見せ方。決める前（地図の大きさが分かる前）は小さいピンにする。
    func pinStyle(for shop: Shop) -> PinStyle {
        pinStyles[shop.id] ?? .small
    }

    /// このピンの下に隠れているお店の数。
    func hiddenCount(for shop: Shop) -> Int {
        hiddenCounts[shop.id] ?? 0
    }

    /// 見ているお店を先頭に、あとは一覧の順。
    private var shopsInPriorityOrder: [Shop] {
        let shops = shops
        guard let selected = selectedShop else { return shops }
        return [selected] + shops.filter { $0.id != selected.id }
    }

    /// お店の場所を画面の上の位置（pt・右が x、下が y）にする。地図の回転にも合わせる。
    /// 経度 1 度の長さは緯度によって縮むので、お店のあたりの緯度で直す（地図はこの範囲ではほぼ縦横同じ縮尺）。
    private func screenPoints(pointsPerDegree: Double, heading: Double) -> [String: (x: Double, y: Double)] {
        let shops = shops
        let longitudeScale = cos((shops.first?.latitude ?? 0) * .pi / 180)
        let angle = -heading * .pi / 180
        return Dictionary(
            uniqueKeysWithValues: shops.map { shop in
                let east = shop.longitude * longitudeScale * pointsPerDegree
                let north = shop.latitude * pointsPerDegree
                let x = east * cos(angle) - north * sin(angle)
                let up = east * sin(angle) + north * cos(angle)
                return (shop.id, (x: x, y: -up))
            })
    }

    /// 画面の上でピンが占める四角。お店の場所を下の真ん中にして上に伸びる。
    private struct PinRect {
        let minX: Double
        let maxX: Double
        let minY: Double
        let maxY: Double

        init(point: (x: Double, y: Double), style: PinStyle) {
            let size = style.footprint
            minX = point.x - size.width / 2
            maxX = point.x + size.width / 2
            minY = point.y - size.height
            maxY = point.y
        }

        func overlaps(_ other: PinRect) -> Bool {
            minX < other.maxX && other.minX < maxX && minY < other.maxY && other.minY < maxY
        }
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
