import Foundation

/// 店舗詳細画面に出す内容。`Shop` から、項目の並び順と空の項目の扱いを決める。
///
/// 並び順や「空なら情報なし」の判断を View に書くと単体テストで確かめられないので、ここに切り出す。
/// 詳細画面は通信しない（一覧の API の応答に必要な値が全部入っている）ため、ViewModel ではなく値の型にした。
nonisolated struct ShopDetailContent: Equatable, Sendable {
    /// 情報の 1 行。
    nonisolated struct Item: Equatable, Sendable {
        let label: String
        /// 空のときは nil。行ごと消すと「無いのか、ほかの場所にあるのか」が分からなくなるので、
        /// 画面では行を残して「情報なし」と出す（#13 で決めた）。
        let value: String?
    }

    /// 角の丸い枠 1 つ分のまとまり。
    nonisolated struct Section: Equatable, Sendable {
        let title: String
        let items: [Item]
        /// 地図と経路のボタンを出すときだけ値がある（「場所」の枠）。住所と同じ枠に置き、場所の情報をまとめて見られるようにする。
        var location: Location? = nil
    }

    /// 地図と経路に使う、お店の場所。
    nonisolated struct Location: Equatable, Sendable {
        let latitude: Double
        let longitude: Double
        /// 地図を押したときに、「マップ」アプリでお店の場所を開く URL。
        let placeURL: URL
        /// 「マップ」アプリで、今いる場所からお店までの徒歩の経路を開く URL。
        let walkingDirectionsURL: URL
    }

    let name: String
    /// 店名の下に出すジャンル。予算は「予算」の枠で出すので、ここには入れない。
    let genre: String?
    /// 店名の下に小さく出す一言。店の説明の飾りで、探す情報ではないので、空なら出さない。
    let catchCopy: String?
    let photoURL: URL?
    /// 何の店か → いつ行けるか → どこにあるか → いくらか、の順（#14 で決めた順番）。
    let sections: [Section]
    /// 無い店ではボタンを出さない。共有するのもこの URL（API が返すお店の URL はこれだけのため）。
    let pageURL: URL?
    /// 共有するときに URL に添える文。URL だけだと、受け取った人が何の店か分からないため店名を添える。
    let shareMessage: String

    init(shop: Shop) {
        name = shop.name
        genre = Self.nonEmpty(shop.genre.name)
        catchCopy = Self.nonEmpty(shop.catchCopy)
        photoURL = shop.photo.largeURL
        pageURL = shop.pageURL
        shareMessage = shop.name
        sections = [
            Section(
                title: "営業時間",
                items: [
                    Item(label: "営業時間", value: Self.nonEmpty(shop.open)),
                    Item(label: "定休日", value: Self.nonEmpty(shop.close)),
                ]
            ),
            Section(
                title: "場所",
                items: [
                    Item(label: "住所", value: Self.nonEmpty(shop.address)),
                    // 一覧の `mobileAccess` は半角カナで短い。詳細では全角で詳しい `access` を出す。
                    Item(label: "アクセス", value: Self.nonEmpty(shop.access)),
                ],
                location: Self.makeLocation(latitude: shop.latitude, longitude: shop.longitude, name: shop.name)
            ),
            // API リファレンスでは budget の name は「検索用ディナー予算」、average は「平均ディナー予算」だが、
            // average はお店が書く自由な文で、実際には「ランチ 1501～2000円」のように昼の値段が入っている店もあった
            // （#7 の確認中に白川郷の店で見つけた）。枠の見出しを「ディナーの予算」にすると昼の値段がディナーに見えるので、
            // 見出しは「予算」にし、ディナーだと決まっている name だけ項目名に「ディナー」と書く。
            Section(
                title: "予算",
                items: [
                    Item(label: "ディナーの目安", value: Self.nonEmpty(shop.budget.name)),
                    Item(label: "平均", value: Self.nonEmpty(shop.budget.average)),
                ]
            ),
        ]
    }

    /// 緯度経度から、地図と経路に使う場所を作る。緯度経度として正しくない値や、(0, 0)（値が無いときに入りがちな値）なら
    /// nil にして、地図と経路を出さない（海の上の地図や、でたらめな経路を出さないため）。
    /// API の緯度経度は、`datum` を指定しなければ世界測地系で、MapKit・「マップ」アプリと同じなので変換しない。
    private static func makeLocation(latitude: Double, longitude: Double, name: String) -> Location? {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude),
            !(latitude == 0 && longitude == 0)
        else {
            return nil
        }
        // Apple の「Adopting unified Maps URLs」（iOS 18.4 以降）の書き方。座標は「緯度,経度」。
        let coordinate = "\(latitude),\(longitude)"
        guard
            let placeURL = makeMapsURL(
                path: "/place",
                queryItems: [
                    URLQueryItem(name: "coordinate", value: coordinate), URLQueryItem(name: "name", value: name),
                ]
            ),
            let walkingDirectionsURL = makeMapsURL(
                path: "/directions",
                // 出発地（source）を省くと、今いる場所からの経路になる。検索の半径は 300m〜3km なので徒歩にする。
                queryItems: [
                    URLQueryItem(name: "destination", value: coordinate), URLQueryItem(name: "mode", value: "walking"),
                ]
            )
        else {
            return nil
        }
        return Location(
            latitude: latitude,
            longitude: longitude,
            placeURL: placeURL,
            walkingDirectionsURL: walkingDirectionsURL
        )
    }

    /// 店名に日本語や空白が入っても壊れないよう、URL は文字列をつなげずに `URLComponents` で組み立てる。
    private static func makeMapsURL(path: String, queryItems: [URLQueryItem]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "maps.apple.com"
        components.path = path
        components.queryItems = queryItems
        return components.url
    }

    /// 空文字や空白だけの値を nil にそろえる。API は値が無い項目を空文字で返すため。
    private static func nonEmpty(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
