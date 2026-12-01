import Foundation

/// 検索のシートで選んでいる条件。現在地を足すと `ShopSearchQuery` になる。
///
/// ホームが持ち、アプリを開いている間だけ覚えておく（シートを閉じて開き直したときに選び直さなくて済むように）。
/// アプリを閉じると消す。条件は時間帯や場所で変わるので、次に使うときに前の条件が残っていると邪魔になりやすいため。
nonisolated struct SearchConditions: Hashable, Sendable {
    /// 選んだジャンル。空で `isAnyGenre` も false なら、まだ選んでいない。
    private(set) var genres: Set<ShopGenre> = []
    /// 「なんでも」を選んだ。ジャンルを決めたくない人も、ジャンルを選ぶ手順を終えられるようにするため。
    private(set) var isAnyGenre = false
    /// 範囲は最初から 1km を選んだ状態にする（API の初期値も 1000m）。
    var range: SearchRange = .m1000
    private(set) var features: Set<ShopFeature> = []
    private(set) var budgets: Set<DinnerBudget> = []
    /// ランチの予算（1 つだけ）。API には渡さず、お店の並べ方に使う（`LunchOrdering`）。
    /// 夜の予算とは同時に選ばない（`select(lunch:)`）。
    private(set) var lunchBudget: LunchBudget?

    init() {}

    /// 地図の画面で今出している条件から作る。地図の画面の上で検索の画面を開いたときに、今の結果の条件から選び直せるようにするため。
    /// ジャンルで絞っていない地図は、ジャンルを決めないで探したものなので「なんでも」を選んだ状態にする。
    init(_ query: ShopSearchQuery) {
        genres = query.genres
        isAnyGenre = query.genres.isEmpty
        range = query.range
        features = query.features
        budgets = query.budgets
        lunchBudget = query.lunchBudget
    }

    /// ジャンル（「なんでも」を含む）を選んだか。選ぶまで次の手順に進めない。
    var hasChosenGenre: Bool { isAnyGenre || !genres.isEmpty }

    /// 予算（ランチ・夜）とこだわりのどれかを選んでいるか。
    var hasRefinements: Bool { !features.isEmpty || !budgets.isEmpty || lunchBudget != nil }

    func isSelected(_ genre: ShopGenre) -> Bool { genres.contains(genre) }
    func isSelected(_ feature: ShopFeature) -> Bool { features.contains(feature) }
    func isSelected(_ budget: DinnerBudget) -> Bool { budgets.contains(budget) }

    mutating func toggle(_ genre: ShopGenre) {
        if genres.contains(genre) {
            genres.remove(genre)
        } else {
            genres.insert(genre)
            isAnyGenre = false
        }
    }

    /// 「なんでも」を選ぶと、選んでいたジャンルは外す（両方を選んだ状態は意味が通らないため）。
    mutating func toggleAnyGenre() {
        isAnyGenre.toggle()
        if isAnyGenre {
            genres = []
        }
    }

    mutating func toggle(_ feature: ShopFeature) {
        if features.contains(feature) {
            features.remove(feature)
        } else {
            features.insert(feature)
        }
    }

    /// 夜の予算の区切りを選ぶ・外す。API に渡せるコードの数を超える区切りは選べない（`DinnerBudget` のコメント）。
    /// 夜の予算を選んだら、ランチの予算は外す（`select(lunch:)`）。
    mutating func toggle(_ budget: DinnerBudget) {
        if budgets.contains(budget) {
            budgets.remove(budget)
        } else if budget.canBeAdded(to: budgets) {
            budgets.insert(budget)
            lunchBudget = nil
        }
    }

    /// ランチの予算を選ぶ（nil で指定しない）。選んだら夜の予算は外す。
    ///
    /// 探すのはお昼か夜のどちらか一方なので、予算もどちらか一方にする。両方を選べると、ランチの値段で探しているのに
    /// 夜の予算の絞り込みでランチの安いお店まで消える、のような分かりにくい結果になるため。
    mutating func select(lunch budget: LunchBudget?) {
        lunchBudget = budget
        if budget != nil {
            budgets = []
        }
    }

    /// 予算をランチと夜のどちらで見せるか。選んでいる方を見せ、どちらも選んでいなければ、いまの時間で決める
    /// （ランチの時間ならランチ。ホームのランチのカードと同じ時間）。
    func budgetMeal(at date: Date, calendar: Calendar = .current) -> BudgetMeal {
        if lunchBudget != nil { return .lunch }
        if !budgets.isEmpty { return .dinner }
        return HomeCard.isLunchTime(at: date, calendar: calendar) ? .lunch : .dinner
    }

    mutating func clearBudgets() {
        budgets = []
    }

    /// 「すべてクリア」。範囲は最初の 1km に戻す。
    mutating func clearAll() {
        self = SearchConditions()
    }

    /// 「細かい条件をクリア」。ジャンルと範囲は残す。
    mutating func clearRefinements() {
        features = []
        budgets = []
        lunchBudget = nil
    }

    /// 地図の画面で変えた条件を取り込む。次に検索の画面を開いたとき、さっき見つかった条件から続けられるようにするため。
    ///
    /// 変わった条件だけを書き換え、ほかは残す（地図の画面で何も変えずに戻ったときに、ホームで選んでいた条件を
    /// 地図の画面の条件で上書きしないように）。ジャンルを全部外したときは、ジャンルを決めないで探した
    /// ことになるので「なんでも」を選んだ状態にする（選ぶ前の状態に戻すと、次へ進めなくなるため）。
    mutating func apply(_ change: MapConditionChange) {
        switch change {
        case .range(let newRange):
            range = newRange
        case .genres(let newGenres):
            genres = newGenres
            isAnyGenre = newGenres.isEmpty
        case .budgets(let newBudgets):
            budgets = newBudgets
            if !newBudgets.isEmpty {
                lunchBudget = nil
            }
        case .lunchBudget(let newBudget):
            select(lunch: newBudget)
        case .all(let conditions):
            self = conditions
        }
    }

    func query(at coordinate: Coordinate) -> ShopSearchQuery {
        ShopSearchQuery(
            latitude: coordinate.latitude,
            longitude: coordinate.longitude,
            range: range,
            genres: genres,
            features: features,
            budgets: budgets,
            lunchBudget: lunchBudget
        )
    }

    // MARK: - 画面に出す言葉

    /// 選んだジャンルの名前。画面の並び（`ShopGenre.all`）の順にする。
    var genreSummary: String? {
        if isAnyGenre { return "なんでも" }
        let names = ShopGenre.all.filter { genres.contains($0) }.map(\.name)
        return names.isEmpty ? nil : names.joined(separator: "、")
    }

    /// 選んだ予算とこだわり。何も選んでいなければ nil。
    var refinementSummary: String? {
        let parts =
            [lunchBudget?.summaryLabel].compactMap(\.self)
            + DinnerBudget.allCases.filter { budgets.contains($0) }.map(\.summaryLabel)
            + ShopFeature.allCases.filter { features.contains($0) }.map(\.label)
        return parts.isEmpty ? nil : parts.joined(separator: "、")
    }

    /// 見出しの下に出す、選んだものの一覧。何も選んでいなければ nil。
    func summary(of group: ShopFeature.Group) -> String? {
        let labels = ShopFeature.features(in: group).filter { features.contains($0) }.map(\.label)
        return labels.isEmpty ? nil : labels.joined(separator: "、")
    }

    var budgetSummary: String? {
        let labels = DinnerBudget.allCases.filter { budgets.contains($0) }.map(\.label)
        return labels.isEmpty ? nil : labels.joined(separator: "、")
    }
}

/// 予算をどちらで選ぶか。ランチは並べ替え、夜は絞り込みで、同時には選ばない。
nonisolated enum BudgetMeal: CaseIterable, Hashable, Sendable {
    case lunch
    case dinner

    var title: String {
        switch self {
        case .lunch: "ランチ"
        case .dinner: "ディナー"
        }
    }
}

/// 地図の画面で使う人が変えた条件。上のチップの範囲・ジャンル・予算（ランチ・夜）と、0 件のときの「〇km で探し直す」（範囲）は
/// 変えたものだけを、地図の画面の上で開いた検索の画面で探し直したときは条件をまるごと知らせる。
nonisolated enum MapConditionChange: Equatable, Sendable {
    case range(SearchRange)
    case genres(Set<ShopGenre>)
    case budgets(Set<DinnerBudget>)
    case lunchBudget(LunchBudget?)
    case all(SearchConditions)
}

nonisolated extension SearchRange {
    /// 画面に出す半径の表記。1000m 以上は km で書く。
    var label: String {
        meters < 1000 ? "\(meters)m" : "\(meters / 1000)km"
    }

    /// 歩いて何分くらいかの目安。不動産の広告の決まり（不動産の表示に関する公正競争規約施行規則）と同じく、
    /// 80m を 1 分とし、1 分に満たない分は切り上げる。範囲は現在地からまっすぐ測った距離で、実際に歩く道のりは
    /// これより長いので、画面では「約〇分〜」と書く。
    var walkingMinutes: Int {
        (meters + 79) / 80
    }
}
