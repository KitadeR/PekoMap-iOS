import Foundation
import Testing

@testable import PekoMap_iOS

struct ShopDetailContentTests {
    @Test func headerAndSummaryAreBuiltFromShop() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())

        #expect(content.name == "炭火焼鳥 とりまる 渋谷店")
        #expect(content.subtitle == "焼鳥 ・ 渋谷駅")
        #expect(content.catchCopy == "備長炭で焼く朝引き鶏")
        #expect(content.photoURL == URL(string: "https://imgfp.hotp.jp/large.jpg"))
        #expect(content.pageURL == URL(string: "https://www.hotpepper.jp/strJ000000001/"))
        #expect(
            content.summary == [
                .init(label: "ランチ", value: "¥1,000〜1,500"),
                .init(label: "ディナー", value: "2001～3000円"),
                .init(label: "定休日", value: "年末年始"),
            ]
        )
    }

    /// 要約は読み取れたマスだけ。ランチの値段が読めないお店では、ランチのマスを出さない。
    @Test func summaryHasOnlyKnownValues() throws {
        let shop = try makeDetailShop(["budget": ["name": "2001～3000円", "average": "2500円"], "close": ""])

        let content = ShopDetailContent(shop: shop)

        #expect(content.summary == [.init(label: "ディナー", value: "2001～3000円")])
    }

    /// 駅名に「駅」が付いていればそのまま、ジャンルも駅も無ければ名前の下の行は出さない。
    @Test func subtitleHandlesStationSuffixAndEmptyValues() throws {
        #expect(ShopDetailContent(shop: try makeDetailShop(["station_name": "渋谷駅"])).subtitle == "焼鳥 ・ 渋谷駅")
        let empty = try makeDetailShop(["station_name": "", "genre": ["name": "", "catch": ""]])
        #expect(ShopDetailContent(shop: empty).subtitle == nil)
    }

    @Test func emptyCatchCopyBecomesNil() throws {
        #expect(ShopDetailContent(shop: try makeDetailShop(["catch": " "])).catchCopy == nil)
    }

    /// 必ず出す項目は、空でも行を残して値だけ nil（画面では「情報なし」）にする。
    @Test func requiredItemsStayWhenEmpty() throws {
        let shop = try makeDetailShop([
            "address": "", "access": "", "open": "", "close": "", "budget": ["name": "", "average": ""],
        ])

        let content = ShopDetailContent(shop: shop)

        #expect(content.address == nil)
        #expect(content.access == nil)
        #expect(content.hours.isEmpty)
        #expect(content.closedDays == nil)
        #expect(content.budget == [.init(label: "ランチ", value: nil), .init(label: "ディナー", value: nil)])
        #expect(content.hasMissingValue)
    }

    @Test func noMissingValueWhenRequiredItemsExist() throws {
        #expect(!ShopDetailContent(shop: try makeDetailShop()).hasMissingValue)
    }

    /// ランチをしていないお店で「ランチ 情報なし」と出すと、ランチがあるように見えるので出さない。
    @Test func lunchRowIsHiddenWhenShopHasNoLunch() throws {
        let content = ShopDetailContent(shop: try makeDetailShop(["lunch": "なし"]))

        #expect(content.budget == [.init(label: "ディナー", value: "2001～3000円")])
        #expect(content.summary.map(\.label) == ["ディナー", "定休日"])
    }

    /// 平均予算の文と料金備考は、書き換えずにメモとして添える。「-」だけのメモは出さない。
    @Test func budgetNotesKeepShopTextAndSkipEmptyMemo() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())
        #expect(content.budgetNotes == ["平均：ランチ 1000～1500円 ディナー 2500円", "お通し代 300円"])

        let dashOnly = ShopDetailContent(
            shop: try makeDetailShop(["budget_memo": "-", "budget": ["name": "", "average": ""]]))
        #expect(dashOnly.budgetNotes.isEmpty)
    }

    /// 営業時間は曜日のまとまりごとに分け、ラストオーダーは別に持つ。同じ曜日の 2 つ目の時間帯は days が nil。
    @Test func hoursAreSplitIntoDaysHoursAndLastOrder() {
        let lines = ShopDetailContent.hoursLines(
            "月～金: 11:00～15:00 （料理L.O. 14:30）17:00～23:00 （料理L.O. 22:00 ドリンクL.O. 22:00）土、日、祝日: 11:00～23:00"
        )

        #expect(
            lines == [
                .init(days: "月～金", hours: "11:00～15:00", lastOrder: "料理L.O. 14:30"),
                .init(days: nil, hours: "17:00～23:00", lastOrder: "料理L.O. 22:00 ドリンクL.O. 22:00"),
                .init(days: "土、日、祝日", hours: "11:00～23:00", lastOrder: nil),
            ]
        )
    }

    /// 曜日の書いていない営業時間は、そのまま 1 行にする。
    @Test func hoursWithoutDaysStayAsOneLine() {
        #expect(ShopDetailContent.hoursLines("17:00～翌5:00") == [.init(days: nil, hours: "17:00～翌5:00", lastOrder: nil)])
    }

    /// こだわりは「あり」「利用可」「OK」のようにあると分かるものだけ。後ろのお店のメモは見ずに判断する。
    @Test func featuresShowOnlyAvailableOnes() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())

        #expect(content.features == ["全面禁煙", "カード利用可", "お子様連れOK", "飲み放題あり"])
    }

    @Test func featuresSkipUnavailableAndUnknownValues() {
        let facilities = Shop.Facilities(
            nonSmoking: "禁煙席なし", privateRoom: "なし ：個室はございません", card: "利用不可",
            child: "お子様連れ不可", wifi: "未確認", freeDrink: "なし", english: "なし"
        )

        #expect(ShopDetailContent.features(facilities).isEmpty)
    }

    /// お店からの案内は、空や「-」だけなら出さない。
    @Test func shopMessageSkipsEmptyMemo() throws {
        #expect(ShopDetailContent(shop: try makeDetailShop()).shopMessage == "ランチは 90 分でご案内しています。")
        #expect(ShopDetailContent(shop: try makeDetailShop(["shop_detail_memo": "－"])).shopMessage == nil)
    }

    /// 詳細だけで使う項目が API の応答に無くても、デコードは失敗しない（一覧と地図は出せるため）。
    @Test func missingDetailOnlyFieldsDoNotFailDecoding() throws {
        let shop = try makeShop(id: "J1")

        #expect(shop.stationName.isEmpty)
        #expect(ShopDetailContent(shop: shop).features.isEmpty)
    }

    /// 店舗ページの URL が空なら、ボタンを出さないために nil になる。
    @Test func missingPageURLBecomesNil() throws {
        let content = ShopDetailContent(shop: try makeDetailShop(["urls": ["pc": ""]]))

        #expect(content.pageURL == nil)
    }

    /// Apple の「マップ」は unified Maps URLs の検索の形で、お店の場所を中心に店名で探す。
    @Test func appleMapsURLSearchesNameAroundShop() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())

        let location = try #require(content.location)
        #expect(location.latitude == 35.658)
        #expect(location.longitude == 139.7016)
        let search = try #require(URLComponents(url: location.appleMapsURL, resolvingAgainstBaseURL: false))
        #expect(search.host == "maps.apple.com")
        #expect(search.path == "/search")
        #expect(
            search.queryItems == [
                URLQueryItem(name: "query", value: "炭火焼鳥 とりまる 渋谷店"),
                URLQueryItem(name: "center", value: "35.658,139.7016"),
            ]
        )
    }

    /// Google マップは Maps URLs の検索の形で、「店名,住所」で探してお店を開く。
    @Test func googleMapsURLSearchesNameAndAddress() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())

        let location = try #require(content.location)
        let search = try #require(URLComponents(url: location.googleMapsURL, resolvingAgainstBaseURL: false))
        #expect(search.host == "www.google.com")
        #expect(search.path == "/maps/search/")
        #expect(
            search.queryItems == [
                URLQueryItem(name: "api", value: "1"),
                URLQueryItem(name: "query", value: "炭火焼鳥 とりまる 渋谷店,東京都渋谷区道玄坂1-2-3"),
            ]
        )
    }

    /// 住所が無いお店は、Google マップでは緯度経度で場所を開く。
    @Test func googleMapsURLFallsBackToCoordinateWithoutAddress() throws {
        let content = ShopDetailContent(shop: try makeDetailShop(["address": ""]))

        let location = try #require(content.location)
        let search = try #require(URLComponents(url: location.googleMapsURL, resolvingAgainstBaseURL: false))
        #expect(search.queryItems?.last == URLQueryItem(name: "query", value: "35.658,139.7016"))
    }

    /// 店名に日本語・空白・& が入っても、URL の中で区切りとして読まれないようにエンコードされる。
    @Test func shopNameIsEncodedInMapsURLs() throws {
        let content = ShopDetailContent(shop: try makeDetailShop(["name": "焼鳥 & 酒 とり"]))

        let location = try #require(content.location)
        for url in [location.appleMapsURL, location.googleMapsURL] {
            #expect(!url.absoluteString.contains(" "))
            #expect(!url.absoluteString.contains("&酒"))
        }
        let place = try #require(URLComponents(url: location.appleMapsURL, resolvingAgainstBaseURL: false))
        #expect(place.queryItems?.first == URLQueryItem(name: "query", value: "焼鳥 & 酒 とり"))
        let search = try #require(URLComponents(url: location.googleMapsURL, resolvingAgainstBaseURL: false))
        #expect(search.queryItems?.last == URLQueryItem(name: "query", value: "焼鳥 & 酒 とり,東京都渋谷区道玄坂1-2-3"))
    }

    /// 緯度経度が (0, 0) や範囲外なら、海の上の地図やでたらめな経路を出さないよう nil にする。住所の行は残る。
    @Test(arguments: [(0.0, 0.0), (91.0, 139.7), (35.6, 181.0)])
    func invalidCoordinateHasNoLocation(latitude: Double, longitude: Double) throws {
        let content = ShopDetailContent(shop: try makeDetailShop(["lat": latitude, "lng": longitude]))

        #expect(content.location == nil)
        #expect(content.address == "東京都渋谷区道玄坂1-2-3")
    }

    /// 全部選ぶと、店名（ジャンル）・お店の情報・お店のページ・地図の順に、空行で区切って並ぶ。
    /// リンクはラベルの次の行に置く（長い URL が折り返しても、何のリンクかが分かるように）。
    @Test func shareTextIncludesAllSelectedItems() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())
        let googleMapsURL = try #require(content.location?.googleMapsURL)

        #expect(
            content.shareText(.init())
                == """
                炭火焼鳥 とりまる 渋谷店（焼鳥）

                📍 東京都渋谷区道玄坂1-2-3
                🚃 渋谷駅ハチ公口より徒歩3分
                💴 ランチ ¥1,000〜1,500 / ディナー 2001～3000円

                ▼ お店のページ（ホットペッパーグルメ）
                https://www.hotpepper.jp/strJ000000001/

                ▼ 地図（Google マップ）
                \(googleMapsURL.absoluteString)
                """
        )
    }

    /// 何も選ばなくても、店名だけは送る（何の店か分からない文にしないため）。
    @Test func shareTextAlwaysHasShopName() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())

        let options = ShopDetailContent.ShareOptions(
            includesPage: false, includesMap: false, includesGenre: false, includesDetails: false)
        #expect(content.shareText(options) == "炭火焼鳥 とりまる 渋谷店")
    }

    /// 選んでいても、お店に値が無いもの（URL・緯度経度・ジャンル・住所・アクセス・予算）は入れない。
    @Test func shareTextSkipsMissingValues() throws {
        let shop = try makeDetailShop([
            "urls": ["pc": ""], "lat": 0.0, "lng": 0.0, "genre": ["name": "", "catch": ""],
            "address": "", "access": "", "budget": ["name": "", "average": ""],
        ])

        #expect(ShopDetailContent(shop: shop).shareText(.init()) == "炭火焼鳥 とりまる 渋谷店")
    }

    /// お店の情報は、値があるものだけを並べる（住所だけのお店なら住所の 1 行だけ）。
    @Test func shareTextDetailsHaveOnlyKnownValues() throws {
        let shop = try makeDetailShop(["access": "", "budget": ["name": "", "average": ""]])

        let options = ShopDetailContent.ShareOptions(includesPage: false, includesMap: false, includesGenre: false)
        #expect(ShopDetailContent(shop: shop).shareText(options) == "炭火焼鳥 とりまる 渋谷店\n\n📍 東京都渋谷区道玄坂1-2-3")
    }

    /// 地図だけを選ぶと、店名と地図のリンクだけになる。
    @Test func shareTextWithOnlyMap() throws {
        let content = ShopDetailContent(shop: try makeDetailShop())
        let googleMapsURL = try #require(content.location?.googleMapsURL)

        let options = ShopDetailContent.ShareOptions(
            includesPage: false, includesMap: true, includesGenre: false, includesDetails: false)
        #expect(
            content.shareText(options)
                == "炭火焼鳥 とりまる 渋谷店\n\n▼ 地図（Google マップ）\n\(googleMapsURL.absoluteString)")
    }

    /// 詳細では、一覧で使う半角カナの `mobile_access` ではなく `access` を出す。
    @Test func accessUsesFullAccessText() throws {
        #expect(ShopDetailContent(shop: try makeDetailShop()).access == "渋谷駅ハチ公口より徒歩3分")
    }

    @Test func valuesAreTrimmed() throws {
        #expect(ShopDetailContent(shop: try makeDetailShop(["close": "  日曜日\n"])).closedDays == "日曜日")
    }
}

/// 詳細のテスト用の店舗。`overrides` で一部の項目だけを差し替えた JSON をデコードして作る。
/// 文字列に改行などを含めても壊れないよう、JSON は辞書から組み立てる。
private func makeDetailShop(_ overrides: [String: Any] = [:]) throws -> Shop {
    var json: [String: Any] = [
        "id": "J000000001", "name": "炭火焼鳥 とりまる 渋谷店", "logo_image": "",
        "address": "東京都渋谷区道玄坂1-2-3", "lat": 35.658, "lng": 139.7016,
        "genre": ["name": "焼鳥", "catch": "朝引き鶏の焼鳥"],
        "budget": ["name": "2001～3000円", "average": "ランチ 1000～1500円 ディナー 2500円"],
        "catch": "備長炭で焼く朝引き鶏",
        "access": "渋谷駅ハチ公口より徒歩3分", "mobile_access": "渋谷駅ﾊﾁ公口徒歩3分",
        "urls": ["pc": "https://www.hotpepper.jp/strJ000000001/"],
        "photo": ["pc": ["l": "https://imgfp.hotp.jp/large.jpg"], "mobile": ["l": "https://imgfp.hotp.jp/small.jpg"]],
        "open": "月～金: 17:00～23:00", "close": "年末年始",
        "station_name": "渋谷", "lunch": "あり", "budget_memo": "お通し代 300円",
        "shop_detail_memo": "ランチは 90 分でご案内しています。",
        "non_smoking": "全面禁煙", "private_room": "なし", "card": "利用可",
        "child": "お子様連れOK ：ベビーカー入店可", "wifi": "未確認", "free_drink": "あり ：2 時間制", "english": "なし",
    ]
    json.merge(overrides) { _, new in new }
    let data = try JSONSerialization.data(withJSONObject: json)
    return try JSONDecoder().decode(Shop.self, from: data)
}
