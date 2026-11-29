import Foundation
import Testing

@testable import PekoMap_iOS

struct ShopDetailContentTests {
    @Test func allItemsAreShownInDecidedOrder() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())

        #expect(content.name == "炭火焼鳥 とりまる 渋谷店")
        #expect(content.genre == "焼鳥")
        #expect(content.catchCopy == "備長炭で焼く朝引き鶏")
        #expect(content.photoURL == URL(string: "https://imgfp.hotp.jp/large.jpg"))
        #expect(content.pageURL == URL(string: "https://www.hotpepper.jp/strJ000000001/"))
        #expect(
            content.sections == [
                .init(
                    title: "営業時間",
                    items: [
                        .init(label: "営業時間", value: "月～金: 17:00～23:00"),
                        .init(label: "定休日", value: "年末年始"),
                    ]
                ),
                .init(
                    title: "場所",
                    items: [
                        .init(label: "住所", value: "東京都渋谷区道玄坂1-2-3"),
                        .init(label: "アクセス", value: "渋谷駅ハチ公口より徒歩3分"),
                    ],
                    location: content.sections[1].location
                ),
                .init(
                    title: "予算",
                    items: [
                        .init(label: "ディナーの目安", value: "2001～3000円"),
                        .init(label: "平均", value: "2500円"),
                    ]
                ),
            ]
        )
    }

    /// 空の項目は行ごと消さずに残し、値だけを nil（画面では「情報なし」）にする。
    @Test func emptyItemsStayWithoutValue() throws {
        let shop = try makeDetailShop(["close": "", "budget": ["name": " ", "average": ""]])

        let content = ShopDetailContent(shop: shop)

        let hours = try #require(content.sections.first { $0.title == "営業時間" })
        #expect(hours.items.map(\.label) == ["営業時間", "定休日"])
        #expect(hours.items[1].value == nil)
        let budget = try #require(content.sections.first { $0.title == "予算" })
        #expect(budget.items == [.init(label: "ディナーの目安", value: nil), .init(label: "平均", value: nil)])
    }

    /// ジャンルとキャッチコピーは店名の下の飾りなので、空なら nil にして出さない。
    /// 「情報なし」の案内を添えるのは、空の項目がある枠だけ（#32）。
    @Test func onlySectionsWithEmptyItemsHaveMissingValue() throws {
        let content = ShopDetailContent(shop: try makeDetailShop(["close": ""]))

        #expect(content.sections.map(\.hasMissingValue) == [true, false, false])
    }

    @Test func emptyGenreAndCatchCopyBecomeNil() throws {
        let shop = try makeDetailShop(["catch": "", "genre": ["name": "", "catch": ""]])

        let content = ShopDetailContent(shop: shop)

        #expect(content.genre == nil)
        #expect(content.catchCopy == nil)
    }

    /// 平均の予算はお店が書く自由な文で、昼の値段が入ることもある（実際の API で確認）。
    /// 見出しを「予算」にし、文は書き換えずにそのまま出す。
    @Test func averageBudgetIsShownAsWrittenUnderBudgetSection() throws {
        let shop = try makeDetailShop(["budget": ["name": "", "average": "ランチ 1501～2000円"]])

        let content = ShopDetailContent(shop: shop)

        let budget = try #require(content.sections.last)
        #expect(budget.title == "予算")
        #expect(budget.items[1] == .init(label: "平均", value: "ランチ 1501～2000円"))
    }

    @Test func valuesAreTrimmed() throws {
        let content = ShopDetailContent(shop: try makeDetailShop(["close": "  日曜日\n"]))

        #expect(content.sections[0].items[1].value == "日曜日")
    }

    /// 店舗ページの URL が空なら、ボタンを出さないために nil になる。
    @Test func missingPageURLBecomesNil() throws {
        let content = ShopDetailContent(shop: try makeDetailShop(["urls": ["pc": ""]]))

        #expect(content.pageURL == nil)
    }

    /// 「場所」の枠にだけ地図と経路を出し、「マップ」アプリの URL は Apple の unified Maps URLs の形で作る。
    @Test func placeSectionHasLocationWithMapsURLs() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())

        #expect(content.sections.filter { $0.location != nil }.map(\.title) == ["場所"])
        let location = try #require(content.sections.first { $0.title == "場所" }?.location)
        #expect(location.latitude == 35.658)
        #expect(location.longitude == 139.7016)
        #expect(
            location.walkingDirectionsURL
                == URL(string: "https://maps.apple.com/directions?destination=35.658,139.7016&mode=walking")
        )
        let place = try #require(URLComponents(url: location.placeURL, resolvingAgainstBaseURL: false))
        #expect(place.host == "maps.apple.com")
        #expect(place.path == "/place")
        #expect(
            place.queryItems == [
                URLQueryItem(name: "coordinate", value: "35.658,139.7016"),
                URLQueryItem(name: "name", value: "炭火焼鳥 とりまる 渋谷店"),
            ]
        )
    }

    /// 店名に日本語・空白・& が入っても、URL の中で区切りとして読まれないようにエンコードされる。
    @Test func shopNameIsEncodedInPlaceURL() throws {
        let content = ShopDetailContent(shop: try makeDetailShop(["name": "焼鳥 & 酒 とり"]))

        let location = try #require(content.sections[1].location)
        #expect(!location.placeURL.absoluteString.contains(" "))
        let place = try #require(URLComponents(url: location.placeURL, resolvingAgainstBaseURL: false))
        #expect(place.queryItems?.last == URLQueryItem(name: "name", value: "焼鳥 & 酒 とり"))
    }

    /// 緯度経度が (0, 0) や範囲外なら、海の上の地図やでたらめな経路を出さないよう nil にする。
    @Test(arguments: [(0.0, 0.0), (91.0, 139.7), (35.6, 181.0)])
    func invalidCoordinateHasNoLocation(latitude: Double, longitude: Double) throws {
        let content = ShopDetailContent(shop: try makeDetailShop(["lat": latitude, "lng": longitude]))

        #expect(content.sections[1].title == "場所")
        #expect(content.sections[1].location == nil)
        // 地図が出なくても、住所とアクセスの行は残る。
        #expect(content.sections[1].items.count == 2)
    }

    /// 共有では、受け取った人が何の店か分かるように店名を添える。
    @Test func shareMessageIsShopName() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())

        #expect(content.shareMessage == "炭火焼鳥 とりまる 渋谷店")
    }

    /// 詳細では、一覧で使う半角カナの `mobile_access` ではなく `access` を出す。
    @Test func accessUsesFullAccessText() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())

        let place = try #require(content.sections.first { $0.title == "場所" })
        #expect(place.items[1].value == "渋谷駅ハチ公口より徒歩3分")
        #expect(place.items[1].value != "渋谷駅ﾊﾁ公口徒歩3分")
    }
}

/// 詳細画面のテスト用の店舗。`overrides` で一部の項目だけを差し替えた JSON をデコードして作る。
/// 文字列に改行などを含めても壊れないよう、JSON は辞書から組み立てる。
private func makeDetailShop(_ overrides: [String: Any] = [:]) throws -> Shop {
    var json: [String: Any] = [
        "id": "J000000001", "name": "炭火焼鳥 とりまる 渋谷店", "logo_image": "",
        "address": "東京都渋谷区道玄坂1-2-3", "lat": 35.658, "lng": 139.7016,
        "genre": ["name": "焼鳥", "catch": "朝引き鶏の焼鳥"],
        "budget": ["name": "2001～3000円", "average": "2500円"],
        "catch": "備長炭で焼く朝引き鶏",
        "access": "渋谷駅ハチ公口より徒歩3分", "mobile_access": "渋谷駅ﾊﾁ公口徒歩3分",
        "urls": ["pc": "https://www.hotpepper.jp/strJ000000001/"],
        "photo": ["pc": ["l": "https://imgfp.hotp.jp/large.jpg"], "mobile": ["l": "https://imgfp.hotp.jp/small.jpg"]],
        "open": "月～金: 17:00～23:00", "close": "年末年始",
    ]
    json.merge(overrides) { _, new in new }
    let data = try JSONSerialization.data(withJSONObject: json)
    return try JSONDecoder().decode(Shop.self, from: data)
}
