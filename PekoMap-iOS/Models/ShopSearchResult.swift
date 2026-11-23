import Foundation

/// 検索 1 回分の結果。ページングに必要な件数情報と店舗一覧を持つ。
nonisolated struct ShopSearchResult: Sendable, Equatable {
    /// 条件に合う全件数。
    let totalCount: Int
    /// このページの先頭が全体の何件目か（1 始まり）。
    let start: Int
    let shops: [Shop]

    /// 次のページがあるか。一覧の追加読み込みの判定に使う。
    var hasMore: Bool {
        start - 1 + shops.count < totalCount
    }
}

/// API レスポンスの外側の入れ物。`results` の中に正常時は店舗、異常時は `error` が入る。
nonisolated struct GourmetSearchResponse: Decodable, Sendable {
    let results: Results

    nonisolated struct Results: Decodable, Sendable {
        let resultsAvailable: Int?
        let resultsStart: Int?
        let shop: [Shop]?
        let error: [APIErrorBody]?

        enum CodingKeys: String, CodingKey {
            case shop, error
            case resultsAvailable = "results_available"
            case resultsStart = "results_start"
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            resultsAvailable =
                try container.contains(.resultsAvailable)
                ? container.decodeNumberOrNumericString(Int.self, forKey: .resultsAvailable) : nil
            resultsStart =
                try container.contains(.resultsStart)
                ? container.decodeNumberOrNumericString(Int.self, forKey: .resultsStart) : nil
            shop = try container.decodeIfPresent([Shop].self, forKey: .shop)
            error = try container.decodeIfPresent([APIErrorBody].self, forKey: .error)
        }
    }

    nonisolated struct APIErrorBody: Decodable, Sendable {
        let code: Int
        let message: String
    }
}
