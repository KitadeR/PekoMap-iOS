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

    nonisolated struct Photo: Decodable, Hashable, Sendable {
        /// 一覧のサムネイル用（168x168）。
        let thumbnailURL: URL?
        /// 詳細画面用（238x?）。PC 用の大きい画像はモバイルでは過剰なので使わない。
        let largeURL: URL?

        enum CodingKeys: String, CodingKey {
            case mobile
        }

        enum MobileKeys: String, CodingKey {
            case small = "s"
            case large = "l"
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let mobile = try container.nestedContainer(keyedBy: MobileKeys.self, forKey: .mobile)
            thumbnailURL = try mobile.decodeLenientURLIfPresent(forKey: .small)
            largeURL = try mobile.decodeLenientURLIfPresent(forKey: .large)
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, address, access, open, close, genre, budget, photo, urls
        case mobileAccess = "mobile_access"
        case latitude = "lat"
        case longitude = "lng"
        case catchCopy = "catch"
        case logoImageURL = "logo_image"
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
    }
}
