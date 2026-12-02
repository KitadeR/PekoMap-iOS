import Testing

@testable import PekoMap_iOS

/// 例の文字は、実際の API が返した値（#8 のコメント）をもとにしている。
struct ShopTextTests {
    @Test func halfWidthKatakanaBecomesFullWidth() {
        #expect(
            ShopText.fullWidthKatakana("｢渋谷駅｣直結､渋谷ｽｸﾗﾝﾌﾞﾙｽｸｴｱ12階｡")
                == "「渋谷駅」直結、渋谷スクランブルスクエア12階。"
        )
        // 濁点・半濁点が別の文字になっているものは、1 文字にまとまる。
        #expect(ShopText.fullWidthKatakana("ｴﾚﾍﾞｰﾀｰ ﾊﾟﾙｺ") == "エレベーター パルコ")
    }

    /// 半角カナ以外（全角の「～」「（）」・英数字・漢字）は変えない。
    @Test func otherCharactersStayAsTheyAre() {
        let text = "東京メトロ，東急渋谷駅Ｃ３出口より徒歩約2分（～B1F）"

        #expect(ShopText.fullWidthKatakana(text) == text)
    }

    @Test func accessIsConvertedAndEmptyBecomesNil() {
        #expect(ShopText.access("東京ﾒﾄﾛ渋谷駅 徒歩1分 ") == "東京メトロ渋谷駅 徒歩1分")
        #expect(ShopText.access("") == nil)
        #expect(ShopText.access("  ") == nil)
    }

    /// 記号だけのアクセス（本物の API にあった「-」「_」「＿」）は、空と同じく nil にする。
    @Test func accessWithOnlySymbolsBecomesNil() {
        #expect(ShopText.access("-") == nil)
        #expect(ShopText.access("_") == nil)
        #expect(ShopText.access(" ＿ ") == nil)
        #expect(ShopText.access("－") == nil)
    }

    /// 短くても文字や数字があれば、お店が書いた情報として残す。
    @Test func shortAccessWithLettersStays() {
        #expect(ShopText.access("大阪駅") == "大阪駅")
        #expect(ShopText.access("B1F") == "B1F")
    }

    /// 2 つの時間帯がつながっている値は、切れ目で改行する。
    @Test func gluedTimeRangesAreSplit() {
        #expect(
            ShopText.openingHours("月～日: 11:00～16:3017:00～23:00 （料理L.O. 22:00 ドリンクL.O. 22:00）")
                == "月～日: 11:00～16:30\n17:00～23:00 （料理L.O. 22:00 ドリンクL.O. 22:00）"
        )
    }

    /// 時刻のすぐあとに次の曜日が続く値も、曜日の前で改行する。
    @Test func gluedDayGroupIsSplit() {
        #expect(
            ShopText.openingHours("月～金: 11:00～14:3016:00～23:30土、日、祝日: 11:00～23:30")
                == "月～金: 11:00～14:30\n16:00～23:30\n土、日、祝日: 11:00～23:30"
        )
    }

    /// ラストオーダーのカッコのあとに続く時間帯や曜日の前でも改行する。
    @Test func rangesAfterParenthesesAreSplit() {
        let text =
            "月～木: 11:00～15:00 （料理L.O. 13:00）17:00～23:00 （料理L.O. 20:00）金～日、祝日: 11:00～23:00"

        #expect(
            ShopText.openingHours(text)
                == "月～木: 11:00～15:00 （料理L.O. 13:00）\n17:00～23:00 （料理L.O. 20:00）\n金～日、祝日: 11:00～23:00"
        )
    }

    /// 曜日のまとまりが 1 つだけの値は変えない。最初の曜日の前や、曜日の並びの中でも改行しない。
    @Test func singleGroupStaysOnOneLine() {
        let text = "月～日、祝日、祝前日: 11:00～翌5:00 （料理L.O. 翌4:00 ドリンクL.O. 翌4:30）"

        #expect(ShopText.openingHours(text) == text)
    }

    @Test func emptyOpeningHoursBecomesNil() {
        #expect(ShopText.openingHours(" ") == nil)
    }
}

struct ShopTextLunchPriceTests {
    /// 本物の API で見た書き方（2026-11-30・600 件）から。
    @Test(arguments: [
        ("ランチ2000円、ディナー4000円", "¥2,000"),
        ("【ランチ】4000円～4999円", "¥4,000〜4,999"),
        ("1200円(ランチ平均）", "¥1,200"),
        ("ランチ　2001～3000円　ディナー　5001～7000円", "¥2,001〜3,000"),
        ("ランチ：１,０００円～", "¥1,000〜"),
    ])
    func readsLunchPrice(average: String, expected: String) {
        #expect(ShopText.lunchPrice(average) == expected)
    }

    @Test(arguments: ["", "約6000円", "ディナー4000円", "3000円～", "ランチ営業 11 時から"])
    func returnsNilWithoutLunchPrice(average: String) {
        #expect(ShopText.lunchPrice(average) == nil)
    }

    /// 一覧の予算は、分かる方だけを並べる。ランチをしていない店ではランチを出さない。
    @Test func budgetLineShowsOnlyKnownParts() throws {
        let both = try makeShop(id: "A", averageBudget: "ランチ 1000円 ディナー 3500円")
        #expect(ShopText.budgetLine(of: both) == "ランチ ¥1,000 ・ ディナー 3001～4000円")

        let noLunchService = try makeShop(id: "B", averageBudget: "ランチ 1000円", lunch: "なし")
        #expect(ShopText.budgetLine(of: noLunchService) == "ディナー 3001～4000円")
    }
}
