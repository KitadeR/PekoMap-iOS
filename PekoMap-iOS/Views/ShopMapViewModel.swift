import CoreLocation
import Foundation
import Observation

/// 地図の画面（検索結果）の状態と処理。お店の読み込みは `ShopListViewModel` に任せ、ここでは
/// 「どのお店を見ているか」「ピンをどの大きさで出すか」「次のページをいつ読むか」「条件を変えて探し直す」を受け持つ。
/// 地図や SwiftUI に頼らない計算だけを置き、単体テストで確かめられるようにする。
@Observable
final class ShopMapViewModel {
    /// 地図の拡大の度合いによるピンの見せ方。Figma「📌 地図の画面（まとめ）」の P4 で決めた 3 段階。
    enum PinLevel: Equatable {
        /// 縮小しているとき。小さな写真だけを並べ、全体のどこにお店があるかを見せる。
        case small
        /// 中くらい。地図の真ん中のすぐ近くにあるお店だけを大きくし、名前も出す。
        case photo
        /// 拡大しているとき。真ん中のすぐ近くにある 1 件だけを、写真・店名・ランチの値段・ジャンルの小さなカードにする。
        case card

        /// 画面に見えている地図の縦の長さ（m）から段階を決める。切り替える長さは仮の値で、実機で触って直す
        /// （11/30 るわさん「実際に作ってみないと難しい」）。1km で探したときの最初の地図は縦が約 3.2km
        /// 見えるので、そこで写真のピンになるようにした。カードは大きいので、渋谷駅前のようにお店が多い場所では
        /// 縦 600m でも重なりすぎた（11/30 るわさんの画面録画）。縦 300m くらいまで拡大してから出す。
        static func level(forVisibleHeightMeters meters: Double) -> PinLevel {
            if meters >= smallThresholdMeters { return .small }
            if meters >= cardThresholdMeters { return .photo }
            return .card
        }

        static let smallThresholdMeters: Double = 5_000
        static let cardThresholdMeters: Double = 300
    }

    /// ピンの写真の大きさ（pt）と、名前を出すか・カードの形にするか。
    struct PinStyle: Equatable {
        var size: Double
        var showsName: Bool = false
        var showsCard: Bool = false

        static let small = PinStyle(size: 30)
        static let medium = PinStyle(size: 40)
        static let large = PinStyle(size: 56, showsName: true)
        static let card = PinStyle(size: 56, showsName: true, showsCard: true)
    }

    /// 読み込んだお店のうち、見ているお店より後ろがこの件数以下になったら次のページを読む。
    /// 1 回の読み込みは 20 件なので、10 件目あたりを見たときに読み始めることになり、最後のカードまで
    /// スワイプしても待たずに済む（11/30 るわさん「10 枚目見た時に 21 枚目から 20 枚分を読み込む」）。
    static let prefetchDistance = 10
    /// 大きくするのは、真ん中からこの距離（見えている縦の長さに対する割合）より近いお店だけ。順位だけで決めると、
    /// お店が多い場所では少し拡大しただけで近くのピンが全部大きくなって重なった（11/30 るわさんの画面録画）。
    static let largeDistanceRatio = 0.08
    static let mediumDistanceRatio = 0.15
    /// 少し大きくするのは、真ん中に近い順でこの件数まで。大きいピンが並ぶと、また重なって見にくくなるため。
    static let mediumPinCount = 3

    let list: ShopListViewModel
    /// 下のカードで見ているお店。カードのスワイプとピンを押したときの両方で変わる。
    var selectedShopID: String?
    private(set) var pinLevel: PinLevel = .photo
    /// 地図の真ん中に近い順の順位（0 が一番近い）。ピンの大きさに使う。
    private(set) var centerRanks: [String: Int] = [:]
    /// 地図の真ん中からの距離を、見えている縦の長さに対する割合にしたもの。ピンの大きさに使う。
    private(set) var centerDistanceRatios: [String: Double] = [:]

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

    /// 地図が動いたときに呼ぶ。ピンの段階と、真ん中に近い順を決め直す。
    func cameraDidChange(center: CLLocationCoordinate2D, latitudeDelta: Double) {
        // 緯度 1 度はおよそ 111km。縦に見えている長さで段階を決める。
        let level = PinLevel.level(forVisibleHeightMeters: latitudeDelta * 111_000)
        if level != pinLevel {
            pinLevel = level
        }
        let distances = Dictionary(
            uniqueKeysWithValues: shops.map { ($0.id, Self.squaredDistance(from: center, to: $0).squareRoot()) })
        let ranked = shops.sorted { (distances[$0.id] ?? 0) < (distances[$1.id] ?? 0) }
        let ranks = Dictionary(uniqueKeysWithValues: ranked.enumerated().map { ($0.element.id, $0.offset) })
        if ranks != centerRanks {
            centerRanks = ranks
        }
        // 割合は細かく変わり続けるので、ピンの形が変わるかどうかに関わる 2 桁までに丸めて、描き直しを減らす。
        let ratios = distances.mapValues { latitudeDelta > 0 ? ($0 / latitudeDelta * 100).rounded() / 100 : 1 }
        if ratios != centerDistanceRatios {
            centerDistanceRatios = ratios
        }
    }

    /// ピンの見せ方。大きくするのは真ん中のすぐ近くの 1 件だけ、少し大きくするのは次の 2 件までにして、
    /// お店が多い場所でもピンが重なりすぎないようにする。
    func pinStyle(for shop: Shop) -> PinStyle {
        guard pinLevel != .small else { return .small }
        let rank = centerRanks[shop.id] ?? Int.max
        let ratio = centerDistanceRatios[shop.id] ?? 1
        if rank == 0, ratio < Self.largeDistanceRatio {
            return pinLevel == .card ? .card : .large
        }
        if rank < Self.mediumPinCount, ratio < Self.mediumDistanceRatio {
            return .medium
        }
        return .small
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

    /// 2 点の近さ（度の単位の距離の 2 乗）。近くを比べるだけなので、緯度による経度の縮みだけを直した平面で計算する。
    private static func squaredDistance(from center: CLLocationCoordinate2D, to shop: Shop) -> Double {
        let latitude = shop.latitude - center.latitude
        let longitude = (shop.longitude - center.longitude) * cos(center.latitude * .pi / 180)
        return latitude * latitude + longitude * longitude
    }
}
