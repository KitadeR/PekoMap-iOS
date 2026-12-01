import Foundation

/// ホームの「いまの時間におすすめ」のカード。押すと、カードの条件を選んだ状態で検索のシートを開く。
nonisolated enum HomeCard: CaseIterable, Hashable, Sendable {
    case lunch
    case cafe
    case meal
    case drink

    var title: String {
        switch self {
        case .lunch: "ランチ"
        case .cafe: "カフェ"
        case .meal: "ご飯"
        case .drink: "飲み"
        }
    }

    /// 「近くの〇〇」の見出し。先頭のカードに合わせて変える。
    var nearbyTitle: String {
        switch self {
        case .lunch: "近くのランチ"
        case .cafe: "近くのカフェ"
        case .meal: "近くのお店"
        case .drink: "近くの飲めるお店"
        }
    }

    /// 時間帯の呼び方（「12:10 ・ お昼」のように出す）。
    static func timeOfDayName(at date: Date, calendar: Calendar = .current) -> String {
        switch minutesOfDay(date, calendar: calendar) {
        case 5 * 60..<(10 * 60 + 30): "朝"
        case (10 * 60 + 30)..<(14 * 60 + 30): "お昼"
        case (14 * 60 + 30)..<(17 * 60): "午後"
        case (17 * 60)..<(22 * 60): "夜"
        default: "深夜"
        }
    }

    /// その時間に出すカードと並び。先頭は時間帯で決め、あとは決まった順に続ける。
    /// ランチは 10:30〜15:00 だけ出す（夜にランチを勧めないため）。
    static func cards(at date: Date, calendar: Calendar = .current) -> [HomeCard] {
        let minutes = minutesOfDay(date, calendar: calendar)
        let lead: HomeCard =
            switch minutes {
            case 5 * 60..<(10 * 60 + 30): .cafe
            case (10 * 60 + 30)..<(14 * 60 + 30): .lunch
            case (14 * 60 + 30)..<(17 * 60): .cafe
            case (17 * 60)..<(22 * 60): .meal
            default: .drink
            }
        let isLunchTime = isLunchTime(at: date, calendar: calendar)
        let order: [HomeCard] = [.lunch, .cafe, .meal, .drink]
        guard let leadIndex = order.firstIndex(of: lead) else { return order }
        let rotated = Array(order[leadIndex...] + order[..<leadIndex])
        return rotated.filter { $0 != .lunch || isLunchTime }
    }

    /// カードを押したときに、検索のシートで最初から選んでおく条件。範囲は今の範囲を引き継ぐ。
    /// 「ご飯」はジャンルを選んでもらうため、ジャンルは選ばない。
    func preset(range: SearchRange, at date: Date, calendar: Calendar = .current) -> SearchConditions {
        var conditions = SearchConditions()
        conditions.range = range
        switch self {
        case .lunch:
            conditions.toggleAnyGenre()
            conditions.toggle(.lunch)
        case .cafe:
            for genre in Self.cafeGenres { conditions.toggle(genre) }
        case .meal:
            break
        case .drink:
            for genre in Self.drinkGenres { conditions.toggle(genre) }
            // 22 時を過ぎたら、これから入れるお店を出すため「23時以降も営業」を最初から選んでおく。
            if Self.minutesOfDay(date, calendar: calendar) >= 22 * 60 {
                conditions.toggle(.midnight)
            }
        }
        return conditions
    }

    /// カードの写真と「近くの〇〇」に使う検索。カードごとに API の条件を固定する。
    func photoQuery(at coordinate: Coordinate, range: SearchRange) -> ShopSearchQuery {
        var query = ShopSearchQuery(latitude: coordinate.latitude, longitude: coordinate.longitude, range: range)
        query.count = 10
        switch self {
        case .lunch: query.features = [.lunch]
        case .cafe: query.genres = Set(Self.cafeGenres)
        case .meal: query.genres = Set(ShopGenre.genres(in: .food))
        case .drink: query.genres = Set(Self.drinkGenres)
        }
        return query
    }

    private static let cafeGenres = ShopGenre.all.filter { $0.code == "G014" }
    /// 居酒屋・ダイニングバー・バル・バー・カクテル。
    private static let drinkGenres = ShopGenre.all.filter { ["G001", "G002", "G012"].contains($0.code) }

    /// 0 時からの分。5 時より前は前の日の夜の続きとして扱うので、範囲の判定だけに使う。
    /// ランチの時間か（10:30〜15:00）。ランチを勧めるか・予算をランチと夜のどちらで出すかを、同じ時間で決めるため。
    static func isLunchTime(at date: Date, calendar: Calendar = .current) -> Bool {
        (10 * 60 + 30)..<(15 * 60) ~= minutesOfDay(date, calendar: calendar)
    }

    private static func minutesOfDay(_ date: Date, calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
