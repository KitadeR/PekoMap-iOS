import Foundation

/// お店が書いた平均予算の文から読み取った、ランチの値段。
///
/// ランチの値段は API の決まった項目に無く、お店が書く平均予算の文（`budget.average`）にだけある。書き方は
/// お店ごとに違う（「ランチ2000円、ディナー4000円」「【ランチ】4000円～4999円」「1200円(ランチ平均）」など）。
/// カードに出す値段と、値段で並べ替えるときの判断で読み方が食い違わないよう、読み取りはここ 1 か所にまとめる。
nonisolated struct LunchPrice: Hashable, Sendable {
    /// 値段（幅で書いてあるときは安い方）。
    let low: Int
    /// 幅で書いてあるときの高い方。1 つの値段だけなら nil。
    let high: Int?
    /// 「1200円～」のように上の値段を書いていない。
    let isOpenEnded: Bool

    /// 読み取れなければ nil。本物の API（10 か所・ランチをしているお店 2,617 件）では 35% のお店にだけ書いてあった。
    init?(average: String) {
        // 全角の数字・「～」を半角にそろえ、桁区切りのカンマを外してから読む。
        let text = average.precomposedStringWithCompatibilityMapping.replacingOccurrences(of: ",", with: "")
        let after = /ランチ[^0-9]{0,8}(\d{3,5})円?(?:\s*[~〜\-－]\s*(\d{3,5}))?(\s*円?\s*[~〜])?/
        let before = /(\d{3,5})円?(?:\s*[~〜\-－]\s*(\d{3,5}))?円?\s*[（(]?\s*ランチ/
        let low: Int
        var high: Int?
        var isOpenEnded = false
        if let match = text.firstMatch(of: after), let value = Int(match.output.1) {
            low = value
            high = match.output.2.flatMap { Int($0) }
            isOpenEnded = high == nil && match.output.3 != nil
        } else if let match = text.firstMatch(of: before), let value = Int(match.output.1) {
            low = value
            high = match.output.2.flatMap { Int($0) }
        } else {
            return nil
        }
        // 「ランチ営業 11 時から」のような、値段ではない数字を拾わないよう、ランチとしてありえる金額だけにする。
        guard (200...20_000).contains(low) else { return nil }
        self.low = low
        // 「1000～800円」のような書き間違いは、安い方の 1 つの値段として扱う。
        self.high = high.flatMap { $0 > low ? $0 : nil }
        self.isOpenEnded = isOpenEnded
    }

    /// 画面に出す形（「¥1,000〜1,500」「¥1,200〜」「¥900」）。
    var label: String {
        if let high {
            return "¥\(Self.yen(low))〜\(Self.yen(high))"
        }
        return isOpenEnded ? "¥\(Self.yen(low))〜" : "¥\(Self.yen(low))"
    }

    /// 金額の桁区切り。端末の言語の設定で書き方が変わらないよう、日本の書き方に固定する。
    static func yen(_ value: Int) -> String {
        value.formatted(.number.grouping(.automatic).locale(Locale(identifier: "ja_JP")))
    }
}

/// 検索条件の「ランチの予算」。API にランチの値段で絞る条件は無いので、API には渡さず、読み込んだお店の並べ方に使う
/// （`LunchOrdering`）。
///
/// 区切りは本物の API（10 か所・値段が読めた 941 件）で決めた：¥1,000 以下 43%・¥1,500 以下 68%・¥2,000 以下 80%・
/// ¥3,000 以下 89%。どれも「〜まで」なので 1 つだけ選ぶ（2 つ選んでも、高い方を選んだのと同じになるため）。
nonisolated enum LunchBudget: Int, CaseIterable, Hashable, Sendable {
    case upTo1000 = 1000
    case upTo1500 = 1500
    case upTo2000 = 2000
    case upTo3000 = 3000

    var limit: Int { rawValue }

    /// 検索の画面と地図のメニューに出す名前（「¥1,000 まで」）。
    var label: String { "¥\(LunchPrice.yen(limit)) まで" }

    /// 条件のまとめに出す名前。ディナーの予算と見分けられるよう「ランチ」を付ける。
    var summaryLabel: String { "ランチ \(label)" }

    /// 地図の上のチップに出す名前。チップは横に並ぶので短くする。
    var chipLabel: String { "ランチ ¥\(LunchPrice.yen(limit))" }

    /// 値段がこの予算に合うか。幅で書いてあるときは安い方で決める（その値段で食べられるメニューがあるため）。
    func accepts(_ price: LunchPrice) -> Bool {
        price.low <= limit
    }

    /// 合うお店が 1 軒も無いときの案内。並びが選ぶ前と同じになり、効いていないように見えるのを防ぐ。
    var noMatchMessage: String { "\(label)と分かるお店がないので、近い順です" }
}

/// ランチの予算に合わせたお店の並べ方。API は位置で探すと近い順に返すので、その順を崩しすぎないように並べ直す。
nonisolated enum LunchOrdering {
    /// 値段の分からないお店を、合うお店の何軒ごとに 1 軒挟むか。合うお店だけを上に集めると、値段を書いていない
    /// すぐ近くのお店が見えなくなるため（ランチをしているお店の 6 割は値段を書いていない）。
    static let matchesPerUnknown = 3

    struct Result: Equatable, Sendable {
        let shops: [Shop]
        /// 予算に合うと分かったお店の数。0 なら、並びは近い順のまま。
        let matchCount: Int
    }

    /// - 予算に合うお店を上に集める（その中は近い順のまま）
    /// - ランチはしているが値段の分からないお店は、合うお店 `matchesPerUnknown` 軒ごとに 1 軒挟む
    /// - ランチをしていないお店は、いちばん下に回す（消さない。軽く食べられるお店もあり、地図のピンの数も変えないため）
    /// - 予算に合わないと分かっているお店は出さない
    ///
    /// 合うお店が尽きたら、残りの値段の分からないお店を近い順に続ける。
    static func order(_ shops: [Shop], by budget: LunchBudget) -> Result {
        var matches: [Shop] = []
        var unknowns: [Shop] = []
        var withoutLunch: [Shop] = []
        for shop in shops {
            if let price = LunchPrice(average: shop.budget.average) {
                if budget.accepts(price) { matches.append(shop) }
            } else if shop.lunch.hasPrefix("なし") {
                withoutLunch.append(shop)
            } else {
                // 「あり」と、項目が空のお店。空はランチをしているか分からないので、消さずに挟む方に入れる。
                unknowns.append(shop)
            }
        }
        var ordered: [Shop] = []
        var restMatches = matches[...]
        var restUnknowns = unknowns[...]
        var matchesSinceUnknown = 0
        while !restMatches.isEmpty || !restUnknowns.isEmpty {
            if let match = restMatches.first, matchesSinceUnknown < matchesPerUnknown || restUnknowns.isEmpty {
                ordered.append(match)
                restMatches.removeFirst()
                matchesSinceUnknown += 1
            } else if let unknown = restUnknowns.popFirst() {
                ordered.append(unknown)
                matchesSinceUnknown = 0
            }
        }
        return Result(shops: ordered + withoutLunch, matchCount: matches.count)
    }
}
