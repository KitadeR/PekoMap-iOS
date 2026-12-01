import Foundation

/// 検索条件の「ジャンル」。API の `genre` パラメータに渡すコードと、画面に出す名前を持つ。
///
/// 一覧はジャンルマスタ API（`/hotpepper/genre/v1/`）が 2026-11-28 に返した 17 件と同じ。画面を開くたびに
/// API から取ると、通信と「取れなかったとき」の画面が増えるので、アプリの中に持つ。ジャンルが増えたり名前が
/// 変わったりしたら、ここを直す。
nonisolated struct ShopGenre: Identifiable, Hashable, Sendable {
    /// 選ぶ画面での見出し。API のジャンルは 1 つの軸だが、料理の種類とお店のタイプが混ざっているので、
    /// 探しやすいように見出しを分ける（#37 で決めた）。
    nonisolated enum Category: CaseIterable, Sendable {
        case food
        case shopType

        var title: String {
            switch self {
            case .food: "料理で選ぶ"
            case .shopType: "お店のタイプで選ぶ"
            }
        }
    }

    let code: String
    let name: String
    let category: Category

    var id: String { code }

    /// 選ぶ画面に並べる順。見出しの中は、ジャンルマスタ API が返す順に近くした。
    static let all: [ShopGenre] = [
        ShopGenre(code: "G004", name: "和食", category: .food),
        ShopGenre(code: "G005", name: "洋食", category: .food),
        ShopGenre(code: "G006", name: "イタリアン・フレンチ", category: .food),
        ShopGenre(code: "G007", name: "中華", category: .food),
        ShopGenre(code: "G008", name: "焼肉・ホルモン", category: .food),
        ShopGenre(code: "G017", name: "韓国料理", category: .food),
        ShopGenre(code: "G009", name: "アジア・エスニック料理", category: .food),
        ShopGenre(code: "G010", name: "各国料理", category: .food),
        ShopGenre(code: "G013", name: "ラーメン", category: .food),
        ShopGenre(code: "G016", name: "お好み焼き・もんじゃ", category: .food),
        ShopGenre(code: "G003", name: "創作料理", category: .food),
        ShopGenre(code: "G001", name: "居酒屋", category: .shopType),
        ShopGenre(code: "G002", name: "ダイニングバー・バル", category: .shopType),
        ShopGenre(code: "G012", name: "バー・カクテル", category: .shopType),
        ShopGenre(code: "G014", name: "カフェ・スイーツ", category: .shopType),
        ShopGenre(code: "G011", name: "カラオケ・パーティ", category: .shopType),
        // 料理ともお店のタイプとも言いにくいが、選ぶ画面の最後に置くと見つけやすいので、ここに入れる。
        ShopGenre(code: "G015", name: "その他グルメ", category: .shopType),
    ]

    static func genres(in category: Category) -> [ShopGenre] {
        all.filter { $0.category == category }
    }
}

/// 検索条件の「絞り込み」で選ぶ、お店の特徴。どれも API では「1 を渡すと、その特徴があるお店だけに絞る」パラメータ。
///
/// 画面の名前・API のパラメータ名・見出しの分け方を 1 か所にまとめ、画面とリクエストの組み立てで食い違わないようにする。
/// 入れる条件は、本物の API（渋谷・吉祥寺の 1km）で何件に絞れるかを測って決めた。入れていないもの：
/// - オープンエア・ソムリエ・エンタメ設備・携帯OK は、どちらの場所でも 0 件しか返らなかった
/// - 二次会・貸切・コース・ライブ・バンド演奏・TV は、前もって予定を立てて探すときの条件で、「その場ですぐ」に合わない
/// - カード可は 8〜9 割のお店が当てはまり、ほとんど絞れない
/// - 人数（`party_capacity`）は「宴会収容人数」で、今その人数で入れるかは分からない（4 人でも 1,269 件中 1,083 件）
nonisolated enum ShopFeature: CaseIterable, Hashable, Sendable {
    case lunch
    case midnight
    case midnightMeal
    case privateRoom
    case tatami
    case nonSmoking
    case child
    case pet
    case barrierFree
    case wifi
    case parking
    case english
    case nightView
    case freeDrink
    case freeFood
    case sake
    case shochu
    case wine
    case cocktail

    /// 画面での見出し。使う人が自分の場面に関係ある見出しだけを開けるよう、場面で分ける。
    nonisolated enum Group: CaseIterable, Sendable {
        case time
        case seat
        case drink

        var title: String {
            switch self {
            case .time: "時間帯"
            case .seat: "席・設備"
            case .drink: "飲み放題・お酒"
            }
        }
    }

    var label: String {
        switch self {
        case .lunch: "ランチあり"
        case .midnight: "23時以降も営業"
        case .midnightMeal: "23時以降も食事OK"
        case .privateRoom: "個室あり"
        case .tatami: "座敷あり"
        case .nonSmoking: "禁煙席あり"
        case .child: "お子様連れOK"
        case .pet: "ペット可"
        case .barrierFree: "バリアフリー"
        case .wifi: "Wi-Fi あり"
        case .parking: "駐車場あり"
        case .english: "英語メニューあり"
        case .nightView: "夜景がきれい"
        case .freeDrink: "飲み放題"
        case .freeFood: "食べ放題"
        case .sake: "日本酒が充実"
        case .shochu: "焼酎が充実"
        case .wine: "ワインが充実"
        case .cocktail: "カクテルが充実"
        }
    }

    /// 公式リファレンスのパラメータ名。
    var parameterName: String {
        switch self {
        case .lunch: "lunch"
        case .midnight: "midnight"
        case .midnightMeal: "midnight_meal"
        case .privateRoom: "private_room"
        case .tatami: "tatami"
        case .nonSmoking: "non_smoking"
        case .child: "child"
        case .pet: "pet"
        case .barrierFree: "barrier_free"
        case .wifi: "wifi"
        case .parking: "parking"
        case .english: "english"
        case .nightView: "night_view"
        case .freeDrink: "free_drink"
        case .freeFood: "free_food"
        case .sake: "sake"
        case .shochu: "shochu"
        case .wine: "wine"
        case .cocktail: "cocktail"
        }
    }

    var group: Group {
        switch self {
        case .lunch, .midnight, .midnightMeal: .time
        case .privateRoom, .tatami, .nonSmoking, .child, .pet, .barrierFree, .wifi, .parking, .english, .nightView:
            .seat
        case .freeDrink, .freeFood, .sake, .shochu, .wine, .cocktail: .drink
        }
    }

    static func features(in group: Group) -> [ShopFeature] {
        allCases.filter { $0.group == group }
    }
}

/// 検索条件の「予算」。API の `budget`（検索用ディナー予算コード）に渡す区切り。
///
/// 公式リファレンスで予算コードは 2 つまで。本物の API で 3 つ渡すと、エラーにならず 3 つ目が無視された
/// （渋谷 1km で B009,B010,B011 の件数が B009＋B010 と同じ 12 件・2026-11-30）。黙って無視されると選んだつもりと
/// 違う結果になるので、区切りはコード 1〜2 個分にし、選んだ区切りのコードが合わせて 2 つを超えないようにする。
/// ランチの値段で絞る条件は API に無いので、ここは夜の予算だけ。
nonisolated enum DinnerBudget: CaseIterable, Hashable, Sendable {
    case upTo2000
    case upTo3000
    case upTo4000
    case upTo5000
    case upTo7000

    /// 公式リファレンスの予算マスタのコード（2026-11-30 に予算マスタ API で確かめた）。
    var codes: [String] {
        switch self {
        case .upTo2000: ["B001"]
        case .upTo3000: ["B002"]
        case .upTo4000: ["B003"]
        case .upTo5000: ["B008"]
        // 5001〜6000円と 6001〜7000円の 2 つで 1 つの区切りにする。
        case .upTo7000: ["B015", "B016"]
        }
    }

    var label: String {
        switch self {
        case .upTo2000: "¥1,501〜2,000"
        case .upTo3000: "¥2,001〜3,000"
        case .upTo4000: "¥3,001〜4,000"
        case .upTo5000: "¥4,001〜5,000"
        case .upTo7000: "¥5,001〜7,000"
        }
    }

    /// 条件のまとめに出す名前。ランチの予算と見分けられるよう「ディナー」を付ける。
    var summaryLabel: String { "ディナー \(label)" }

    /// API に渡せるコードの数の上限（公式リファレンス）。
    static let maxCodeCount = 2

    /// `current` を選んでいるときに、さらに `self` を選べるか。合わせたコードが上限を超えるなら選べない。
    func canBeAdded(to current: Set<DinnerBudget>) -> Bool {
        let codes = current.union([self]).flatMap(\.codes)
        return codes.count <= Self.maxCodeCount
    }
}
