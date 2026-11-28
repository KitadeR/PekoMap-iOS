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

    @Test func featuresAreSplitByWhoAndWhen() {
        #expect(ShopFeature.features(in: .companion) == [.privateRoom, .nonSmoking, .child])
        #expect(ShopFeature.features(in: .time) == [.lunch, .midnight])
    }

    @Test func hasFiltersOnlyWhenSomethingIsSelected() throws {
        var query = ShopSearchQuery(latitude: 35.0, longitude: 139.5)
        #expect(!query.hasFilters)

        query.features = [.nonSmoking]
        #expect(query.hasFilters)

        query.features = []
        query.genre = try #require(ShopGenre.all.first)
        #expect(query.hasFilters)
    }
}
