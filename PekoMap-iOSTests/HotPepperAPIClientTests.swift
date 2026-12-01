import Foundation
import Testing

@testable import PekoMap_iOS

struct HotPepperAPIClientTests {
    // MARK: - デコード

    @Test func decodesShopsFromSampleResponse() throws {
        let result = try HotPepperAPIClient.decode(Data(SampleJSON.success.utf8))

        #expect(result.totalCount == 42)
        #expect(result.start == 1)
        #expect(result.shops.count == 2)

        let shop = try #require(result.shops.first)
        #expect(shop.id == "J000000001")
        #expect(shop.name == "ペコ食堂 渋谷店")
        #expect(shop.mobileAccess == "JR渋谷駅徒歩3分")
        #expect(shop.latitude == 35.658)
        #expect(shop.longitude == 139.7016)
        #expect(shop.genre.name == "居酒屋")
        #expect(shop.budget.name == "3001～4000円")
        // 一覧は mobile.l（168px）、詳細は pc.l（238px）を使う
        #expect(shop.photo.thumbnailURL == URL(string: "https://imgfp.hotp.jp/l.jpg"))
        #expect(shop.photo.largeURL == URL(string: "https://imgfp.hotp.jp/pc_l.jpg"))
        #expect(shop.pageURL == URL(string: "https://www.hotpepper.jp/strJ000000001/"))
    }

    /// 緯度経度が文字列、画像 URL が空文字でも、店舗ごと落とさずに読めること。
    @Test func toleratesStringNumbersAndEmptyURLs() throws {
        let result = try HotPepperAPIClient.decode(Data(SampleJSON.success.utf8))
        let shop = try #require(result.shops.last)

        #expect(shop.latitude == 35.66)
        #expect(shop.longitude == 139.70)
        #expect(shop.logoImageURL == nil)
        #expect(shop.photo.thumbnailURL == nil)
    }

    @Test func surfacesAPIErrorReturnedWithHTTP200() {
        #expect(throws: HotPepperAPIError.api(code: 2000, message: "APIキーが正しくありません")) {
            try HotPepperAPIClient.decode(Data(SampleJSON.authError.utf8))
        }
    }

    @Test func reportsBrokenJSONAsDecodingError() {
        #expect {
            try HotPepperAPIClient.decode(Data("{\"unexpected\": true}".utf8))
        } throws: { error in
            if case .decoding = error as? HotPepperAPIError { return true }
            return false
        }
    }

    // MARK: - リクエスト組み立て

    @Test func buildsRequestWithAllParameters() throws {
        let client = HotPepperAPIClient(apiKey: "dummy-key")
        let query = ShopSearchQuery(latitude: 35.0, longitude: 139.5, range: .m3000, start: 21, count: 20)

        let request = try client.makeRequest(for: query)
        let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        let items = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value) })

        #expect(components.scheme == "https")
        #expect(components.host == "webservice.recruit.co.jp")
        #expect(components.path == "/hotpepper/gourmet/v1/")
        #expect(items["key"] == "dummy-key")
        #expect(items["lat"] == "35.0")
        #expect(items["lng"] == "139.5")
        #expect(items["range"] == "5")
        #expect(items["start"] == "21")
        #expect(items["count"] == "20")
        #expect(items["format"] == "json")
    }

    /// 絞り込みを選んでいないときは、ジャンルも特徴も送らない（今までどおりの検索になる）。
    @Test func omitsFiltersWhenNoneAreSelected() throws {
        let client = HotPepperAPIClient(apiKey: "dummy-key")
        let names = try queryItemNames(client.makeRequest(for: ShopSearchQuery(latitude: 35.0, longitude: 139.5)))

        #expect(!names.contains("genre"))
        for feature in ShopFeature.allCases {
            #expect(!names.contains(feature.parameterName))
        }
    }

    @Test func sendsSelectedGenresAndFeatures() throws {
        let client = HotPepperAPIClient(apiKey: "dummy-key")
        let ramen = try #require(ShopGenre.all.first { $0.name == "ラーメン" })
        let japanese = try #require(ShopGenre.all.first { $0.name == "和食" })
        let query = ShopSearchQuery(
            latitude: 35.0, longitude: 139.5, genres: [ramen, japanese], features: [.privateRoom, .midnight])

        let request = try client.makeRequest(for: query)
        let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        let items = components.queryItems ?? []

        // 複数のジャンルは 1 つのパラメータにカンマでつなぎ、画面の並び（`ShopGenre.all`）の順で送る。
        #expect(items.filter { $0.name == "genre" }.map(\.value) == ["G004,G013"])
        #expect(items.first { $0.name == "private_room" }?.value == "1")
        #expect(items.first { $0.name == "midnight" }?.value == "1")
        #expect(!items.contains { $0.name == "non_smoking" })
        #expect(!items.contains { $0.name == "lunch" })
        #expect(!items.contains { $0.name == "child" })
    }

    /// 特徴は `Set` で持つが、URL の並びは毎回同じになる（キャッシュや比較で別の URL と扱われないように）。
    @Test func featuresAreSentInStableOrder() throws {
        let client = HotPepperAPIClient(apiKey: "dummy-key")
        let query = ShopSearchQuery(latitude: 35.0, longitude: 139.5, features: Set(ShopFeature.allCases))

        let names = try queryItemNames(client.makeRequest(for: query))

        #expect(names.suffix(ShopFeature.allCases.count) == ShopFeature.allCases.map(\.parameterName))
    }

    private func queryItemNames(_ request: URLRequest) throws -> [String] {
        let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        return (components.queryItems ?? []).map(\.name)
    }

    @Test func refusesToBuildRequestWithoutAPIKey() {
        let client = HotPepperAPIClient(apiKey: nil)
        #expect(throws: HotPepperAPIError.missingAPIKey) {
            try client.makeRequest(for: ShopSearchQuery(latitude: 0, longitude: 0))
        }
    }

    @Test func hasMoreReflectsRemainingResults() {
        let shops = try! HotPepperAPIClient.decode(Data(SampleJSON.success.utf8)).shops
        #expect(ShopSearchResult(totalCount: 42, start: 1, shops: shops).hasMore)
        #expect(!ShopSearchResult(totalCount: 2, start: 1, shops: shops).hasMore)
        #expect(!ShopSearchResult(totalCount: 42, start: 41, shops: shops).hasMore)
    }

    /// 0 件のとき API は開始位置を 0 で返す。そのまま計算すると「次のページあり」になっていた。
    @Test func zeroResultsHaveNoNextPage() throws {
        let result = try HotPepperAPIClient.decode(Data(SampleJSON.zeroResults.utf8))

        #expect(result.totalCount == 0)
        #expect(result.start == 0)
        #expect(result.shops.isEmpty)
        #expect(!result.hasMore)
    }

    // MARK: - 疎通（実 API）

    /// Secrets.xcconfig にキーが入っているときだけ、実際の API に問い合わせて疎通を確かめる。
    /// キーが無い環境（clone 直後や CI）ではスキップし、テスト全体を失敗させない。
    @Test(.enabled(if: AppConfiguration.hotPepperAPIKey() != nil, "Secrets.xcconfig に API キーが未設定"))
    func liveSearchAroundShibuyaReturnsShops() async throws {
        let client = HotPepperAPIClient()
        let result = try await client.searchShops(
            ShopSearchQuery(latitude: 35.6580, longitude: 139.7016, range: .m500, count: 3))

        #expect(result.totalCount > 0)
        let shop = try #require(result.shops.first)
        #expect(!shop.name.isEmpty)
        #expect(!shop.mobileAccess.isEmpty)
        #expect(shop.photo.largeURL != nil)
    }
}

/// API 仕様の形に合わせたサンプル。実在の店舗データは使わない。
private enum SampleJSON {
    static let success = """
        {
          "results": {
            "api_version": "1.30",
            "results_available": 42,
            "results_returned": "2",
            "results_start": 1,
            "shop": [
              {
                "id": "J000000001",
                "name": "ペコ食堂 渋谷店",
                "logo_image": "https://imgfp.hotp.jp/logo.jpg",
                "address": "東京都渋谷区道玄坂1-1-1",
                "lat": 35.658,
                "lng": 139.7016,
                "genre": { "name": "居酒屋", "catch": "炭火焼き" },
                "budget": { "code": "B003", "name": "3001～4000円", "average": "3500円" },
                "catch": "駅近の隠れ家",
                "access": "JR渋谷駅ハチ公口より徒歩3分",
                "mobile_access": "JR渋谷駅徒歩3分",
                "urls": { "pc": "https://www.hotpepper.jp/strJ000000001/" },
                "photo": {
                  "pc": { "l": "https://imgfp.hotp.jp/pc_l.jpg", "m": "https://imgfp.hotp.jp/pc_m.jpg", "s": "https://imgfp.hotp.jp/pc_s.jpg" },
                  "mobile": { "l": "https://imgfp.hotp.jp/l.jpg", "s": "https://imgfp.hotp.jp/s.jpg" }
                },
                "open": "月～金: 17:00～23:00",
                "close": "日"
              },
              {
                "id": "J000000002",
                "name": "ペコカフェ",
                "logo_image": "",
                "address": "東京都渋谷区神南1-1-1",
                "lat": "35.66",
                "lng": "139.70",
                "genre": { "name": "カフェ・スイーツ", "catch": "" },
                "budget": { "code": "B009", "name": "501～1000円", "average": "" },
                "catch": "",
                "access": "渋谷駅から徒歩5分",
                "mobile_access": "渋谷駅徒歩5分",
                "urls": { "pc": "https://www.hotpepper.jp/strJ000000002/" },
                "photo": { "pc": { "l": "", "m": "", "s": "" }, "mobile": { "l": "", "s": "" } },
                "open": "10:00～20:00",
                "close": "なし"
              }
            ]
          }
        }
        """

    /// 海の上（0 件になる場所）で実際に API を呼んだときの応答と同じ形。
    /// 件数は数値、`results_returned` だけ文字列、開始位置は 0、`shop` は空の配列で返る。
    static let zeroResults = """
        {"results":{"api_version":"1.30","results_available":0,"results_returned":"0","results_start":0,"shop":[]}}
        """

    /// 無効なキーで実際に API を呼んだときの応答と同じ形（HTTP 200・`error` は配列）。
    static let authError = """
        {"results":{"api_version":"1.30","error":[{"code":2000,"message":"APIキーが正しくありません"}]}}
        """
}
