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

/// 検索条件の「もっと細かく」で選ぶ、お店の特徴。どれも API では「1 を渡すと、その特徴があるお店だけに絞る」パラメータ。
///
/// 画面の名前・API のパラメータ名・見出しの分け方を 1 か所にまとめ、画面とリクエストの組み立てで食い違わないようにする。
/// 人数の条件（`party_capacity`）は「宴会収容人数」で、今その人数で入れるかは分からず、渋谷 1km で 4 人を指定しても
/// 1,269 件中 1,083 件とほとんど絞れなかった（2026-11-28 に本物の API で確かめた）ので入れない。
nonisolated enum ShopFeature: CaseIterable, Hashable, Sendable {
    case privateRoom
    case nonSmoking
    case child
    case lunch
    case midnight

    /// 画面での見出し。「誰と行くか」「いつ行くか」で分け、使う人が自分の場面から選べるようにする。
    nonisolated enum Group: CaseIterable, Sendable {
        case companion
        case time

        var title: String {
            switch self {
            case .companion: "誰と行くか"
            case .time: "いつ行くか"
            }
        }
    }

    var label: String {
        switch self {
        case .privateRoom: "個室あり"
        case .nonSmoking: "禁煙席あり"
        case .child: "お子様連れOK"
        case .lunch: "ランチあり"
        case .midnight: "23時以降も営業"
        }
    }

    /// 公式リファレンスのパラメータ名。
    var parameterName: String {
        switch self {
        case .privateRoom: "private_room"
        case .nonSmoking: "non_smoking"
        case .child: "child"
        case .lunch: "lunch"
        case .midnight: "midnight"
        }
    }

    var group: Group {
        switch self {
        case .privateRoom, .nonSmoking, .child: .companion
        case .lunch, .midnight: .time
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

    /// API に渡せるコードの数の上限（公式リファレンス）。
    static let maxCodeCount = 2

    /// `current` を選んでいるときに、さらに `self` を選べるか。合わせたコードが上限を超えるなら選べない。
    func canBeAdded(to current: Set<DinnerBudget>) -> Bool {
        let codes = current.union([self]).flatMap(\.codes)
        return codes.count <= Self.maxCodeCount
    }
}
