import Foundation

/// 検索範囲。API の `range` パラメータ（1〜5）を、画面で扱いやすいメートル表記と対応させる。
nonisolated enum SearchRange: Int, CaseIterable, Sendable {
    case m300 = 1
    case m500 = 2
    case m1000 = 3
    case m2000 = 4
    case m3000 = 5

    var meters: Int {
        switch self {
        case .m300: 300
        case .m500: 500
        case .m1000: 1000
        case .m2000: 2000
        case .m3000: 3000
        }
    }
}

/// 店舗検索の条件。
nonisolated struct ShopSearchQuery: Sendable, Equatable {
    var latitude: Double
    var longitude: Double
    var range: SearchRange = .m1000
    /// 何件目から取得するか（1 始まり）。
    var start: Int = 1
    /// 1 回の取得件数。API の上限は 100 だが、一覧の初回表示を速くするため小さめにする。
    var count: Int = 20
}

nonisolated enum HotPepperAPIError: Error, Equatable {
    /// Secrets.xcconfig にキーが入っていない。
    case missingAPIKey
    /// HTTP ステータスが 2xx 以外。
    case httpStatus(Int)
    /// API がエラーを返した。コードは公式リファレンスより 1000＝サーバ障害、2000＝API キーまたは
    /// IP アドレスの認証エラー、3000＝パラメータ不正。
    case api(code: Int, message: String)
    /// レスポンスを想定した形で読めなかった。
    case decoding(String)
    /// リクエストの URL を組み立てられなかった。
    case invalidRequestURL
}

/// 店舗検索の窓口。ViewModel はこのプロトコルにだけ依存させ、テストでは通信しない実装に差し替える。
protocol ShopSearching: Sendable {
    nonisolated func searchShops(_ query: ShopSearchQuery) async throws -> ShopSearchResult
}

/// ホットペッパー グルメサーチ API のクライアント。View からは直接使わない。
nonisolated struct HotPepperAPIClient: ShopSearching {
    /// `URL` ではなく文字列で持つのは、`URL(string:)` の結果が Optional で、ここで強制アンラップせずに
    /// `makeRequest(for:)` の中で失敗をエラーとして扱うため。
    private static let endpoint = "https://webservice.recruit.co.jp/hotpepper/gourmet/v1/"

    private let apiKey: String?
    private let session: URLSession

    /// キーは呼び出し側で読まず、既定では `AppConfiguration` から取る（読み出し箇所を 1 つに保つため）。
    init(apiKey: String? = AppConfiguration.hotPepperAPIKey(), session: URLSession = .shared) {
        self.apiKey = apiKey
        self.session = session
    }

    /// `@concurrent` にするのは、JSON のデコードをメインスレッドで行わないため。
    /// 既定のアクター分離が MainActor のプロジェクトなので、付けないと画面側から呼んだときに
    /// デコードがメインスレッドで走り、スクロール中の引っかかりの原因になる。
    @concurrent
    func searchShops(_ query: ShopSearchQuery) async throws -> ShopSearchResult {
        let request = try makeRequest(for: query)
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw HotPepperAPIError.httpStatus(http.statusCode)
        }
        return try Self.decode(data)
    }

    /// リクエストの組み立て。通信と切り離してテストできるよう internal にしている。
    func makeRequest(for query: ShopSearchQuery) throws -> URLRequest {
        guard let apiKey else { throw HotPepperAPIError.missingAPIKey }
        // 固定の URL なので失敗はまず起きないが、強制アンラップで落とさず、呼び出し側でほかの通信エラーと
        // 同じように扱えるようにする（AGENTS.md「Swift の書き方」）。
        guard var components = URLComponents(string: Self.endpoint) else {
            throw HotPepperAPIError.invalidRequestURL
        }
        components.queryItems = [
            URLQueryItem(name: "key", value: apiKey),
            URLQueryItem(name: "lat", value: String(query.latitude)),
            URLQueryItem(name: "lng", value: String(query.longitude)),
            URLQueryItem(name: "range", value: String(query.range.rawValue)),
            URLQueryItem(name: "start", value: String(query.start)),
            URLQueryItem(name: "count", value: String(query.count)),
            URLQueryItem(name: "format", value: "json"),
        ]
        guard let url = components.url else { throw HotPepperAPIError.invalidRequestURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        return request
    }

    /// レスポンスの解釈。公式リファレンスに「エラー時も HTTP ステータスは常に 200 OK」とあり、
    /// エラーの内容は本文の `results.error` で返る。そのためステータスコードでは成否を判断できず、
    /// 中身を見て振り分ける（JSON での形は、無効なキーで実際に呼んで配列であることを確認した）。
    static func decode(_ data: Data) throws -> ShopSearchResult {
        let response: GourmetSearchResponse
        do {
            response = try JSONDecoder().decode(GourmetSearchResponse.self, from: data)
        } catch {
            throw HotPepperAPIError.decoding(String(describing: error))
        }
        let results = response.results
        if let error = results.error?.first {
            throw HotPepperAPIError.api(code: error.code, message: error.message)
        }
        let shops = results.shop ?? []
        return ShopSearchResult(
            totalCount: results.resultsAvailable ?? shops.count,
            start: results.resultsStart ?? 1,
            shops: shops
        )
    }
}
