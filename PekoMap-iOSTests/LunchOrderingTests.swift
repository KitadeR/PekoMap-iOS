import Foundation
import Testing

@testable import PekoMap_iOS

struct LunchOrderingTests {
    /// 予算に合う店（ランチ ¥900）。
    private func match(_ id: String) throws -> Shop {
        try makeShop(id: id, averageBudget: "ランチ900円、ディナー3000円", lunch: "あり")
    }

    /// ランチはしているが、値段を書いていない店。
    private func unknown(_ id: String) throws -> Shop {
        try makeShop(id: id, averageBudget: "3000円", lunch: "あり")
    }

    private func ids(_ result: LunchOrdering.Result) -> [String] {
        result.shops.map(\.id)
    }

    /// 合う店を上に集め、値段の分からない店は合う店 3 軒ごとに 1 軒挟む。合う店が尽きたら残りを続ける。
    @Test func putsMatchesFirstWithAnUnknownAfterEveryThree() throws {
        let shops = try [
            unknown("U1"), match("M1"), match("M2"), unknown("U2"), match("M3"), match("M4"), unknown("U3"),
        ]

        let result = LunchOrdering.order(shops, by: .upTo1000)

        #expect(ids(result) == ["M1", "M2", "M3", "U1", "M4", "U2", "U3"])
        #expect(result.matchCount == 4)
    }

    /// ランチをしていない店はいちばん下に回し、予算に合わないと分かる店は出さない。
    @Test func movesShopsWithoutLunchToTheEndAndDropsTooExpensiveOnes() throws {
        let shops = try [
            makeShop(id: "N1", averageBudget: "4000円", lunch: "なし"),
            makeShop(id: "X1", averageBudget: "ランチ1500円", lunch: "あり"),
            match("M1"),
            unknown("U1"),
        ]

        let result = LunchOrdering.order(shops, by: .upTo1000)

        #expect(ids(result) == ["M1", "U1", "N1"])
    }

    /// ランチの項目が空の店は、ランチをしているか分からないので、消さずに値段の分からない店として挟む。
    @Test func treatsAnEmptyLunchFieldAsUnknown() throws {
        let shops = try [makeShop(id: "E1", lunch: ""), match("M1")]

        #expect(ids(LunchOrdering.order(shops, by: .upTo1000)) == ["M1", "E1"])
    }

    /// 幅で書いてある値段は安い方で決める（「¥1,000〜1,999」は ¥1,000 までに合う）。
    @Test func judgesARangeByItsLowerPrice() throws {
        let price = try #require(LunchPrice(average: "ランチ1000～1999円"))

        #expect(LunchBudget.upTo1000.accepts(price))
        #expect(!LunchBudget.upTo1000.accepts(try #require(LunchPrice(average: "ランチ1100円"))))
    }

    /// 合う店が 1 軒も無いときは、並びは近い順のまま（ランチなしの店だけ下へ）。
    @Test func keepsTheOrderWhenNothingMatches() throws {
        let shops = try [makeShop(id: "N1", lunch: "なし"), unknown("U1"), unknown("U2")]

        let result = LunchOrdering.order(shops, by: .upTo1000)

        #expect(ids(result) == ["U1", "U2", "N1"])
        #expect(result.matchCount == 0)
    }

    @Test func labelsReadAsLimits() {
        #expect(LunchBudget.upTo1000.label == "¥1,000 まで")
        #expect(LunchBudget.upTo3000.chipLabel == "ランチ ¥3,000")
        #expect(LunchBudget.upTo1500.noMatchMessage == "¥1,500 までと分かるお店がないので、近い順です")
    }
}
