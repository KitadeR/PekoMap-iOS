import Foundation
import Testing

@testable import PekoMap_iOS

struct SearchConditionsTests {
    private let shibuya = Coordinate(latitude: 35.658, longitude: 139.7016)

    private func genre(_ name: String) throws -> ShopGenre {
        try #require(ShopGenre.all.first { $0.name == name })
    }

    /// 範囲は最初から 1km。ジャンル（「なんでも」を含む）を選ぶまでは次に進めない。
    @Test func startsWith1kmAndNoGenre() {
        let conditions = SearchConditions()

        #expect(conditions.range == .m1000)
        #expect(!conditions.hasChosenGenre)
        #expect(conditions.genreSummary == nil)
    }

    @Test func choosingAnyGenreClearsGenresAndTheOtherWayAround() throws {
        var conditions = SearchConditions()
        conditions.toggle(try genre("和食"))
        conditions.toggleAnyGenre()

        #expect(conditions.hasChosenGenre)
        #expect(conditions.genreSummary == "なんでも")
        #expect(!conditions.isSelected(try genre("和食")))

        conditions.toggle(try genre("ラーメン"))

        #expect(conditions.genreSummary == "ラーメン")
    }

    /// まとめのジャンルは、選んだ順ではなく画面の並びの順に出す。
    @Test func genreSummaryFollowsTheScreenOrder() throws {
        var conditions = SearchConditions()
        conditions.toggle(try genre("ラーメン"))
        conditions.toggle(try genre("和食"))

        #expect(conditions.genreSummary == "和食、ラーメン")
    }

    @Test func budgetsStopAtTwoCodes() {
        var conditions = SearchConditions()
        conditions.toggle(DinnerBudget.upTo2000)
        conditions.toggle(DinnerBudget.upTo3000)
        conditions.toggle(DinnerBudget.upTo4000)

        #expect(conditions.budgets == [.upTo2000, .upTo3000])
    }

    @Test func clearRefinementsKeepsGenreAndRange() throws {
        var conditions = SearchConditions()
        conditions.toggle(try genre("和食"))
        conditions.range = .m300
        conditions.toggle(ShopFeature.privateRoom)
        conditions.toggle(DinnerBudget.upTo3000)

        conditions.clearRefinements()

        #expect(!conditions.hasRefinements)
        #expect(conditions.genreSummary == "和食")
        #expect(conditions.range == .m300)

        conditions.clearAll()

        #expect(conditions == SearchConditions())
    }

    @Test func refinementSummaryListsBudgetThenFeatures() {
        var conditions = SearchConditions()
        #expect(conditions.refinementSummary == nil)

        conditions.toggle(ShopFeature.privateRoom)
        conditions.toggle(DinnerBudget.upTo3000)

        #expect(conditions.refinementSummary == "ディナー ¥2,001〜3,000、個室あり")
        #expect(conditions.summary(of: .seat) == "個室あり")
        #expect(conditions.summary(of: .time) == nil)
    }

    @Test func queryCarriesEveryCondition() throws {
        var conditions = SearchConditions()
        conditions.toggle(try genre("和食"))
        conditions.range = .m500
        conditions.toggle(ShopFeature.lunch)

        let query = conditions.query(at: shibuya)

        #expect(query.latitude == 35.658)
        #expect(query.range == .m500)
        #expect(query.genres == [try genre("和食")])
        #expect(query.features == [.lunch])
    }

    /// 地図の画面で変えた条件は、その条件だけを書き換え、ほかの条件（こだわりなど）は残す。
    @Test func applyingAMapChangeKeepsTheOtherConditions() throws {
        var conditions = SearchConditions()
        conditions.toggle(try genre("和食"))
        conditions.toggle(ShopFeature.privateRoom)

        conditions.apply(.range(.m2000))
        conditions.apply(.budgets([.upTo3000]))

        #expect(conditions.range == .m2000)
        #expect(conditions.budgets == [.upTo3000])
        #expect(conditions.genreSummary == "和食")
        #expect(conditions.isSelected(ShopFeature.privateRoom))

        conditions.apply(.genres([try genre("洋食"), try genre("和食")]))

        #expect(conditions.genreSummary == "和食、洋食")
    }

    /// 地図の画面でジャンルを全部外したら「なんでも」にする（選ぶ前に戻すと、検索の画面で次へ進めなくなるため）。
    @Test func clearingGenresOnTheMapMeansAnyGenre() throws {
        var conditions = SearchConditions()
        conditions.toggle(try genre("和食"))

        conditions.apply(.genres([]))

        #expect(conditions.hasChosenGenre)
        #expect(conditions.genreSummary == "なんでも")
    }

    /// 地図の画面の条件から作ると、地図で出している条件がそのまま選ばれる。ジャンルで絞っていなければ「なんでも」。
    @Test func conditionsFromAMapQueryKeepEveryCondition() throws {
        var query = ShopSearchQuery(latitude: 35.658, longitude: 139.7016, range: .m2000)
        query.genres = [try genre("和食")]
        query.features = [.privateRoom]
        query.budgets = [.upTo3000]

        let conditions = SearchConditions(query)

        #expect(conditions.query(at: shibuya) == query)
        #expect(conditions.genreSummary == "和食")
        #expect(SearchConditions(ShopSearchQuery(latitude: 35.658, longitude: 139.7016)).genreSummary == "なんでも")
    }

    /// 歩いて何分かは 80m を 1 分とし、端数は切り上げる。
    @Test func walkingMinutesRoundUpAt80MetersPerMinute() {
        #expect(SearchRange.allCases.map(\.walkingMinutes) == [4, 7, 13, 25, 38])
    }

    @Test func rangeLabelsUseKilometersFrom1000Meters() {
        #expect(SearchRange.allCases.map(\.label) == ["300m", "500m", "1km", "2km", "3km"])
    }

    // MARK: - ランチの予算（#48）

    /// ランチの予算も細かい条件の 1 つ。まとめに出し、検索の条件に渡し、「細かい条件をクリア」で消える。
    @Test func lunchBudgetIsARefinement() {
        var conditions = SearchConditions()
        conditions.select(lunch: .upTo1000)

        #expect(conditions.hasRefinements)
        #expect(conditions.refinementSummary == "ランチ ¥1,000 まで")
        #expect(conditions.query(at: shibuya).lunchBudget == .upTo1000)

        conditions.clearRefinements()

        #expect(conditions.lunchBudget == nil)
        #expect(!conditions.hasRefinements)
    }

    /// 予算はランチか夜のどちらか一方。片方を選ぶと、もう片方は外れる。
    @Test func lunchAndDinnerBudgetsAreExclusive() {
        var conditions = SearchConditions()
        conditions.toggle(DinnerBudget.upTo3000)

        conditions.select(lunch: .upTo1500)
        #expect(conditions.budgets.isEmpty)
        #expect(conditions.lunchBudget == .upTo1500)

        conditions.toggle(DinnerBudget.upTo4000)
        #expect(conditions.lunchBudget == nil)
        #expect(conditions.budgets == [.upTo4000])
    }

    /// 予算は選んでいる方を見せ、どちらも選んでいなければ、ランチの時間（10:30〜15:00）ならランチを見せる。
    @Test func budgetMealFollowsTheChoiceThenTheTime() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        func at(_ hour: Int, _ minute: Int) throws -> Date {
            try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: hour, minute: minute)))
        }
        var conditions = SearchConditions()

        #expect(conditions.budgetMeal(at: try at(12, 0), calendar: calendar) == .lunch)
        #expect(conditions.budgetMeal(at: try at(19, 0), calendar: calendar) == .dinner)

        conditions.toggle(DinnerBudget.upTo2000)
        #expect(conditions.budgetMeal(at: try at(12, 0), calendar: calendar) == .dinner)

        conditions.select(lunch: .upTo1000)
        #expect(conditions.budgetMeal(at: try at(19, 0), calendar: calendar) == .lunch)
    }

    /// 地図の画面で変えたランチの予算だけを取り込み、ほかの条件は残す。
    @Test func applyingALunchChangeKeepsTheOtherConditions() {
        var conditions = SearchConditions()
        conditions.range = .m500

        conditions.toggle(DinnerBudget.upTo3000)

        conditions.apply(.lunchBudget(.upTo2000))

        #expect(conditions.lunchBudget == .upTo2000)
        #expect(conditions.budgets.isEmpty)
        #expect(conditions.range == .m500)
        #expect(SearchConditions(conditions.query(at: shibuya)).lunchBudget == .upTo2000)

        conditions.apply(.budgets([.upTo4000]))

        #expect(conditions.lunchBudget == nil)
    }
}

struct HomeCardTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
        return calendar
    }

    private func date(_ hour: Int, _ minute: Int) throws -> Date {
        try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: hour, minute: minute)))
    }

    @Test func leadCardFollowsTheTimeOfDay() throws {
        #expect(HomeCard.cards(at: try date(7, 0), calendar: calendar).first == .cafe)
        #expect(HomeCard.cards(at: try date(12, 10), calendar: calendar).first == .lunch)
        #expect(HomeCard.cards(at: try date(15, 10), calendar: calendar).first == .cafe)
        #expect(HomeCard.cards(at: try date(18, 30), calendar: calendar).first == .meal)
        #expect(HomeCard.cards(at: try date(22, 10), calendar: calendar).first == .drink)
        #expect(HomeCard.cards(at: try date(2, 0), calendar: calendar).first == .drink)
    }

    /// ランチは 10:30〜15:00 だけ出す（夜にランチを勧めない）。
    @Test func lunchOnlyAppearsAroundNoon() throws {
        #expect(HomeCard.cards(at: try date(10, 29), calendar: calendar).contains(.lunch) == false)
        #expect(HomeCard.cards(at: try date(14, 59), calendar: calendar) == [.cafe, .meal, .drink, .lunch])
        #expect(HomeCard.cards(at: try date(15, 0), calendar: calendar).contains(.lunch) == false)
    }

    @Test func presetsFixTheCardConditions() throws {
        let noon = try date(12, 0)
        let lunch = HomeCard.lunch.preset(range: .m500, at: noon, calendar: calendar)
        #expect(lunch.range == .m500)
        #expect(lunch.genreSummary == "なんでも")
        #expect(lunch.isSelected(ShopFeature.lunch))

        let cafe = HomeCard.cafe.preset(range: .m1000, at: noon, calendar: calendar)
        #expect(cafe.genreSummary == "カフェ・スイーツ")

        // 「ご飯」はジャンルを選んでもらうので、何も選ばない。
        #expect(!HomeCard.meal.preset(range: .m1000, at: noon, calendar: calendar).hasChosenGenre)
    }

    /// 22 時を過ぎたら、飲みのカードは「23時以降も営業」を最初から選ぶ。
    @Test func drinkPresetAddsMidnightLateAtNight() throws {
        let evening = HomeCard.drink.preset(range: .m1000, at: try date(20, 0), calendar: calendar)
        let late = HomeCard.drink.preset(range: .m1000, at: try date(22, 30), calendar: calendar)

        #expect(evening.genreSummary == "居酒屋、ダイニングバー・バル、バー・カクテル")
        #expect(!evening.isSelected(ShopFeature.midnight))
        #expect(late.isSelected(ShopFeature.midnight))
    }

    @Test func photoQueriesUseFixedConditionsPerCard() {
        let shibuya = Coordinate(latitude: 35.658, longitude: 139.7016)

        #expect(HomeCard.lunch.photoQuery(at: shibuya, range: .m1000).features == [.lunch])
        #expect(HomeCard.cafe.photoQuery(at: shibuya, range: .m1000).genres.map(\.code) == ["G014"])
        #expect(HomeCard.meal.photoQuery(at: shibuya, range: .m1000).genres == Set(ShopGenre.genres(in: .food)))
        #expect(HomeCard.drink.photoQuery(at: shibuya, range: .m300).range == .m300)
    }
}
