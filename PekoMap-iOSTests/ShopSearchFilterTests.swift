import Foundation
import Testing

@testable import PekoMap_iOS

struct ShopSearchFilterTests {
    /// ジャンルマスタ API が 2026-11-28 に返した 17 件と、コードも件数も同じであること（抜けや重複がないこと）。
    @Test func genresMatchTheGenreMaster() {
        let codes = ShopGenre.all.map(\.code)
        let master = (1...17).map { String(format: "G%03d", $0) }

        #expect(codes.count == 17)
        #expect(Set(codes) == Set(master))
    }

    @Test func everyGenreBelongsToOneHeadingInOrder() {
        let food = ShopGenre.genres(in: .food)
        let shopType = ShopGenre.genres(in: .shopType)

        #expect(food.count + shopType.count == ShopGenre.all.count)
        #expect(food.first?.name == "和食")
        #expect(shopType.first?.name == "居酒屋")
        // 料理ともお店のタイプとも言いにくいものは、最後に置いて見つけやすくする。
        #expect(shopType.last?.name == "その他グルメ")
    }

    @Test func featuresAreSplitByScene() {
        #expect(ShopFeature.features(in: .time) == [.lunch, .midnight, .midnightMeal])
        #expect(ShopFeature.features(in: .seat).first == .privateRoom)
        #expect(ShopFeature.features(in: .drink).first == .freeDrink)
        let grouped = ShopFeature.Group.allCases.flatMap { ShopFeature.features(in: $0) }
        #expect(grouped.count == ShopFeature.allCases.count)
    }

    @Test func hasFiltersOnlyWhenSomethingIsSelected() throws {
        var query = ShopSearchQuery(latitude: 35.0, longitude: 139.5)
        #expect(!query.hasFilters)

        query.features = [.nonSmoking]
        #expect(query.hasFilters)

        query.features = []
        query.genres = [try #require(ShopGenre.all.first)]
        #expect(query.hasFilters)
    }
}

struct DinnerBudgetTests {
    @Test func allowsUpToTwoCodes() {
        #expect(DinnerBudget.upTo3000.canBeAdded(to: [.upTo2000]))
        #expect(!DinnerBudget.upTo4000.canBeAdded(to: [.upTo2000, .upTo3000]))
        // 5,001〜7,000 円はコードを 2 つ使うので、ほかとは一緒に選べない。
        #expect(DinnerBudget.upTo7000.canBeAdded(to: []))
        #expect(!DinnerBudget.upTo7000.canBeAdded(to: [.upTo2000]))
    }

    @Test func sendsBudgetCodesJoinedByComma() throws {
        let client = HotPepperAPIClient(apiKey: "dummy-key")
        var query = ShopSearchQuery(latitude: 35.0, longitude: 139.5)
        query.budgets = [.upTo4000, .upTo3000]
        let request = try client.makeRequest(for: query)
        let url = try #require(request.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.first { $0.name == "budget" }?.value == "B002,B003")
    }
}
