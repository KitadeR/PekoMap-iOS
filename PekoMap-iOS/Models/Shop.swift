import Foundation

/// ホットペッパー グルメサーチ API の店舗 1 件。
///
/// API のレスポンスは項目が多いが、画面で使うものだけを持つ。使わない項目までモデルにすると
/// API 側の表記ゆれ（数値が文字列で返るなど）でデコード全体が失敗するリスクだけが増えるため。
nonisolated struct Shop: Identifiable, Decodable, Hashable, Sendable {
    let id: String
    let name: String
    let address: String
    /// 交通アクセス（例：「渋谷駅徒歩3分」）。一覧ではこちらの方が短いので `mobileAccess` を使う。
    let access: String
    let mobileAccess: String
    let latitude: Double
    let longitude: Double
    let open: String
    let close: String
    let catchCopy: String
    let genre: Genre
    let budget: Budget
    let photo: Photo
    let logoImageURL: URL?
    let pageURL: URL?
    /// 最寄駅名（例：「渋谷」）。「駅」は付いていない。
    let stationName: String
    /// 料金備考（例：「お通し代300円」）。お店が書く自由な文。
    let budgetMemo: String
    /// 備考。お店から使う人への案内（例：「ランチは 90 分でご案内」）。お店が書く自由な文。
    let shopDetailMemo: String
    /// ランチの営業（「あり」「なし」）。
    let lunch: String
    /// お店の設備・サービス（詳細の「こだわり」に出すもの）。値は「全面禁煙」「利用可」「あり ：お店のメモ」のように
    /// お店ごとに書き方が違うので、そのまま持ち、出すかどうかは `ShopDetailContent` で決める。
    let facilities: Facilities

    nonisolated struct Facilities: Hashable, Sendable {
        /// 禁煙席（「全面禁煙」「一部禁煙」「禁煙席なし」「未確認」）。
        let nonSmoking: String
        /// 個室（「あり」「なし」）。
        let privateRoom: String
        /// カード（「利用可」「利用不可」）。
        let card: String
        /// お子様連れ（「お子様連れOK」「お子様連れ歓迎」「お子様連れ不可」）。
        let child: String
        /// WiFi（「あり」「なし」「未確認」）。
        let wifi: String
        /// 飲み放題（「あり」「なし」）。
        let freeDrink: String
        /// 英語メニュー（「あり」「なし」）。
        let english: String
    }

    nonisolated struct Genre: Decodable, Hashable, Sendable {
        let name: String
        let catchCopy: String

        enum CodingKeys: String, CodingKey {
            case name
            case catchCopy = "catch"
        }
    }

    nonisolated struct Budget: Decodable, Hashable, Sendable {
        let name: String
        let average: String
    }

    /// 店舗写真。API は5種類の大きさを返すが、実際に取得して測ったところ
    /// mobile.s＝100px・pc.s＝58px・mobile.l と pc.m＝168px・pc.l＝238px（いずれも正方形）だった。
    /// iPhone の画面は1ポイントを2〜3ピクセルで描くので、小さい画像はぼやける。そのため一覧には 168px、
    /// 詳細には一番大きい 238px を使う（名前に PC と付いていても、モバイルには大きすぎるわけではない）。
    nonisolated struct Photo: Decodable, Hashable, Sendable {
        /// 一覧のサムネイル用（mobile.l・168×168px）。
        let thumbnailURL: URL?
        /// 詳細画面用（pc.l・238×238px。API が返す中で一番大きい）。
        let largeURL: URL?

        enum CodingKeys: String, CodingKey {
            case pc, mobile
        }

        enum SizeKeys: String, CodingKey {
            case large = "l"
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let mobile = try container.nestedContainer(keyedBy: SizeKeys.self, forKey: .mobile)
            let pc = try container.nestedContainer(keyedBy: SizeKeys.self, forKey: .pc)
            thumbnailURL = try mobile.decodeLenientURLIfPresent(forKey: .large)
            largeURL = try pc.decodeLenientURLIfPresent(forKey: .large)
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, address, access, open, close, genre, budget, photo, urls
        case mobileAccess = "mobile_access"
        case latitude = "lat"
        case longitude = "lng"
        case catchCopy = "catch"
        case logoImageURL = "logo_image"
        case stationName = "station_name"
        case budgetMemo = "budget_memo"
        case shopDetailMemo = "shop_detail_memo"
        case lunch
        case nonSmoking = "non_smoking"
        case privateRoom = "private_room"
        case card, child, wifi, english
        case freeDrink = "free_drink"
    }

    enum URLKeys: String, CodingKey {
        case pc
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        address = try container.decode(String.self, forKey: .address)
        access = try container.decode(String.self, forKey: .access)
        mobileAccess = try container.decode(String.self, forKey: .mobileAccess)
        latitude = try container.decodeNumberOrNumericString(Double.self, forKey: .latitude)
        longitude = try container.decodeNumberOrNumericString(Double.self, forKey: .longitude)
        open = try container.decode(String.self, forKey: .open)
        close = try container.decode(String.self, forKey: .close)
        catchCopy = try container.decode(String.self, forKey: .catchCopy)
        genre = try container.decode(Genre.self, forKey: .genre)
        budget = try container.decode(Budget.self, forKey: .budget)
        photo = try container.decode(Photo.self, forKey: .photo)
        logoImageURL = try container.decodeLenientURLIfPresent(forKey: .logoImageURL)
        let urls = try container.nestedContainer(keyedBy: URLKeys.self, forKey: .urls)
        pageURL = try urls.decodeLenientURLIfPresent(forKey: .pc)
        // 詳細にだけ出す項目は、無くても一覧と地図は出せるので、無ければ空文字にしてデコード全体を失敗させない。
        func optionalText(_ key: CodingKeys) throws -> String {
            try container.decodeIfPresent(String.self, forKey: key) ?? ""
        }
        stationName = try optionalText(.stationName)
        budgetMemo = try optionalText(.budgetMemo)
        shopDetailMemo = try optionalText(.shopDetailMemo)
        lunch = try optionalText(.lunch)
        facilities = Facilities(
            nonSmoking: try optionalText(.nonSmoking),
            privateRoom: try optionalText(.privateRoom),
            card: try optionalText(.card),
            child: try optionalText(.child),
            wifi: try optionalText(.wifi),
            freeDrink: try optionalText(.freeDrink),
            english: try optionalText(.english)
        )
    }
}
