import Foundation

/// 店舗詳細に出す内容。`Shop` から、項目の並び順と空の項目の扱いを決める。
///
/// 並び順や「空なら情報なし」の判断を View に書くと単体テストで確かめられないので、ここに切り出す。
/// 詳細は通信しない（一覧の API の応答に必要な値が全部入っている）ため、ViewModel ではなく値の型にした。
/// 詳細をシートで出すか別の形で出すかに関係なく使えるよう、出し方の情報は持たない。
nonisolated struct ShopDetailContent: Equatable, Sendable {
    /// 情報の 1 行。
    nonisolated struct Item: Equatable, Sendable {
        let label: String
        /// 空のときは nil。必ず出す項目は、行ごと消すと「無いのか、ほかの場所にあるのか」が分からなくなるので、
        /// 画面では行を残して「情報なし」と出す。
        let value: String?
    }

    /// 営業時間の 1 行。お店が書く 1 つの文を、曜日のまとまり・時間帯・ラストオーダーに分けたもの。
    nonisolated struct HoursLine: Equatable, Sendable {
        /// 「月～金」など。前の行と同じ曜日の 2 つ目の時間帯なら nil。
        let days: String?
        let hours: String
        /// 「料理L.O. 22:00 ドリンクL.O. 22:00」など。時間帯より目立たせないので分けて持つ。
        let lastOrder: String?
    }

    /// 地図アプリで開く、お店の場所。
    ///
    /// 経路ではなくお店の概要を開く。写真・口コミ・メニュー・営業時間を確かめてから向かえるため（ホットペッパーの
    /// API に口コミとメニューは無い）。経路は概要の画面から 1 回で出せる。
    nonisolated struct Location: Equatable, Sendable {
        let latitude: Double
        let longitude: Double
        /// Apple の「マップ」アプリでお店を開く URL。
        let appleMapsURL: URL
        /// Google マップでお店を開く URL。アプリが無ければ Safari で開くので、Android の人に送っても開ける。
        let googleMapsURL: URL
    }

    /// 共有で送る文に入れるもの。店名はいつも入れる（何の店か分からない文にしないため）。
    nonisolated struct ShareOptions: Equatable, Sendable {
        var includesPage = true
        var includesMap = true
        var includesGenre = true
        /// 住所・アクセス・予算。リンクを開かなくても、どこにあって・いくらくらいかが分かるようにする。
        var includesDetails = true
    }

    let name: String
    /// ジャンル名（「居酒屋」など）。共有の文に入れるかを選べるので、名前の下の行とは別に持つ。空なら nil。
    let genre: String?
    /// 名前の下の 1 行（「居酒屋 ・ 渋谷駅」）。何の店か・どのあたりかを先に伝える。どちらも無ければ nil。
    let subtitle: String?
    /// お店のひとこと。探す情報ではないので、空なら出さない。
    let catchCopy: String?
    let photoURL: URL?
    /// 半分の高さでも見える要約（ランチ・ディナー・定休日）。読み取れたものだけを入れる（分からないマスは出さない）。
    let summary: [Item]
    let address: String?
    let access: String?
    /// 地図アプリのボタンと、共有の地図のリンクに使う。緯度経度が正しくないお店では nil。
    let location: Location?
    /// 空なら画面では「情報なし」。
    let hours: [HoursLine]
    let closedDays: String?
    /// ディナーはいつも出し、ランチはランチをしていないお店では出さない。
    let budget: [Item]
    /// 料金についてのお店のメモ（平均予算の文・席料など）。自由な文なので、書き換えずに小さく添える。
    let budgetNotes: [String]
    /// こだわり。「あり」「利用可」「OK」のように、あると分かるものだけ（無いことは並べない）。
    let features: [String]
    /// お店からの案内。無ければ出さない。
    let shopMessage: String?
    /// 無い店ではボタンを出さない。共有の「お店のページ」もこの URL（API が返すお店の URL はこれだけのため）。
    let pageURL: URL?

    /// 必ず出す項目（住所・アクセス・営業時間・定休日・予算）に「情報なし」があるか。あるときだけ、
    /// お店のページで確かめられることを添える。
    var hasMissingValue: Bool {
        address == nil || access == nil || hours.isEmpty || closedDays == nil || budget.contains { $0.value == nil }
    }

    init(shop: Shop) {
        name = shop.name
        let genre = ShopText.nonEmpty(shop.genre.name)
        self.genre = genre
        let station = ShopText.nonEmpty(shop.stationName).map { $0.hasSuffix("駅") ? $0 : $0 + "駅" }
        let subtitleParts = [genre, station].compactMap { $0 }
        subtitle = subtitleParts.isEmpty ? nil : subtitleParts.joined(separator: " ・ ")
        catchCopy = ShopText.nonEmpty(shop.catchCopy)
        photoURL = shop.photo.largeURL
        pageURL = shop.pageURL

        // ランチの値段は API の決まった項目に無く、平均予算の文から読み取る（読めないお店も多い）。
        // ランチをしていないお店で「ランチ 情報なし」と出すと、ランチがあるように見えるので出さない。
        let hasLunch = ShopText.nonEmpty(shop.lunch) != "なし"
        let (lunchPrice, dinner) = ShopText.budget(of: shop)
        closedDays = ShopText.nonEmpty(shop.close)

        summary = [
            Item(label: "ランチ", value: lunchPrice),
            Item(label: "ディナー", value: dinner),
            Item(label: "定休日", value: closedDays),
        ].filter { $0.value != nil }

        address = ShopText.nonEmpty(shop.address)
        // 一覧の `mobileAccess` は短い。詳細では詳しい `access` を出す（まれに半角カナがあるので同じ処理で直す）。
        access = ShopText.access(shop.access)
        location = Self.makeLocation(
            latitude: shop.latitude, longitude: shop.longitude, name: shop.name, address: address)
        hours = Self.hoursLines(shop.open)

        budget = (hasLunch ? [Item(label: "ランチ", value: lunchPrice)] : []) + [Item(label: "ディナー", value: dinner)]
        budgetNotes = [
            ShopText.nonEmpty(shop.budget.average).map { "平均：\($0)" },
            Self.memo(shop.budgetMemo),
        ].compactMap { $0 }
        features = Self.features(shop.facilities)
        shopMessage = Self.memo(shop.shopDetailMemo)
    }

    /// 共有で送る文。店名の下に、読めば分かる情報（住所・アクセス・予算）を置き、リンクはそのあとにまとめる。
    ///
    /// URL は長く、折り返すと前後の文が読みにくくなるので、読む情報を先に、リンクを後にする。リンクはラベルの次の行に
    /// 置き、まとまりの間を空行で区切って、URL が何行に折り返しても何のリンクかが分かるようにする。
    /// 地図のリンクは店名と住所で探す形でいちばん長いので、ほかを邪魔しないよう最後に置く。
    /// 選んでいても、お店に値が無いもの（URL が無い・緯度経度が正しくない・住所が空）は入れない。
    func shareText(_ options: ShareOptions) -> String {
        var blocks = [options.includesGenre ? genre.map { "\(name)（\($0)）" } ?? name : name]
        if options.includesDetails {
            let prices = budget.compactMap { item in item.value.map { "\(item.label) \($0)" } }
            let details = [
                address.map { "📍 \($0)" },
                access.map { "🚃 \($0)" },
                prices.isEmpty ? nil : "💴 " + prices.joined(separator: " / "),
            ].compactMap { $0 }
            if !details.isEmpty {
                blocks.append(details.joined(separator: "\n"))
            }
        }
        if options.includesPage, let pageURL {
            blocks.append("▼ お店のページ（ホットペッパーグルメ）\n\(pageURL.absoluteString)")
        }
        if options.includesMap, let location {
            blocks.append("▼ 地図（Google マップ）\n\(location.googleMapsURL.absoluteString)")
        }
        return blocks.joined(separator: "\n\n")
    }

    /// 営業時間の文を行に分ける。改行の位置は一覧と同じ `ShopText.openingHours` で決める。
    static func hoursLines(_ text: String) -> [HoursLine] {
        guard let formatted = ShopText.openingHours(text) else { return [] }
        return formatted.split(separator: "\n").compactMap { rawLine in
            var line = String(rawLine).trimmingCharacters(in: .whitespaces)
            var days: String?
            // 「月～金: 11:00～」のように、時刻より前に「:」があれば、その前を曜日のまとまりとして分ける。
            if let match = line.firstMatch(of: /^([^0-9:：]{1,20})[:：]\s*(.*)$/) {
                days = String(match.output.1).trimmingCharacters(in: .whitespaces)
                line = String(match.output.2)
            }
            // ラストオーダーのカッコは、時間帯より目立たせないので別に持つ。
            var lastOrder: String?
            if let match = line.firstMatch(of: /[（(]([^）)]*L\.?O\.?[^）)]*)[）)]/) {
                lastOrder = String(match.output.1).trimmingCharacters(in: .whitespaces)
                line.removeSubrange(match.range)
            }
            let hours = line.trimmingCharacters(in: .whitespaces)
            guard !hours.isEmpty || lastOrder != nil else { return nil }
            return HoursLine(days: days, hours: hours, lastOrder: lastOrder)
        }
    }

    /// 設備の値から、こだわりとして出すものを選ぶ。値は「あり ：お店のメモ」のように後ろにメモが付くことがあるので、
    /// 「：」より前だけで判断する。「なし」「未確認」「不可」は出さない（無いことを並べても選ぶ手がかりにならないため）。
    /// どの値が返るかは、本物の API の 400 件（渋谷・梅田）で確かめた。
    static func features(_ facilities: Shop.Facilities) -> [String] {
        func head(_ value: String) -> String {
            let beforeMemo = value.split(separator: "：", maxSplits: 1).first.map(String.init) ?? value
            return beforeMemo.trimmingCharacters(in: .whitespaces)
        }
        var result: [String] = []
        let nonSmoking = head(facilities.nonSmoking)
        if nonSmoking == "全面禁煙" || nonSmoking == "一部禁煙" { result.append(nonSmoking) }
        if head(facilities.privateRoom) == "あり" { result.append("個室あり") }
        if head(facilities.card) == "利用可" { result.append("カード利用可") }
        let child = head(facilities.child)
        if child == "お子様連れOK" || child == "お子様連れ歓迎" { result.append(child) }
        if head(facilities.wifi) == "あり" { result.append("Wi-Fi あり") }
        if head(facilities.freeDrink) == "あり" { result.append("飲み放題あり") }
        if head(facilities.english) == "あり" { result.append("英語メニューあり") }
        return result
    }

    /// お店が書くメモ。「-」だけのような、中身の無いメモは出さない。
    private static func memo(_ text: String) -> String? {
        guard let value = ShopText.nonEmpty(text), value.contains(where: { !"-－ー―".contains($0) }) else {
            return nil
        }
        return value
    }

    /// 緯度経度から、地図アプリで開く場所を作る。緯度経度として正しくない値や、(0, 0)（値が無いときに入りがちな値）なら
    /// nil にして、地図のボタンとリンクを出さない（海の上の地図を出さないため）。
    /// API の緯度経度は、`datum` を指定しなければ世界測地系で、MapKit・「マップ」アプリと同じなので変換しない。
    private static func makeLocation(latitude: Double, longitude: Double, name: String, address: String?) -> Location? {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude),
            !(latitude == 0 && longitude == 0)
        else {
            return nil
        }
        let coordinate = "\(latitude),\(longitude)"
        guard
            // Apple の「Adopting unified Maps URLs」（iOS 18.4 以降）の検索の形。place で座標を渡すとピンが立つだけで、
            // お店の写真や営業時間が出ない。お店の場所を中心に店名で探すと、マップにあるお店の情報がそのまま開く。
            let appleMapsURL = makeURL(
                host: "maps.apple.com",
                path: "/search",
                queryItems: [
                    URLQueryItem(name: "query", value: name), URLQueryItem(name: "center", value: coordinate),
                ]
            ),
            // Google の「Maps URLs」の検索の形。公式資料で勧められている「店名,住所」で探すと、ピンだけでなく
            // お店の情報（口コミ・メニュー・写真）が開く。住所が無いお店は、緯度経度で場所だけを開く。
            let googleMapsURL = makeURL(
                host: "www.google.com",
                path: "/maps/search/",
                queryItems: [
                    URLQueryItem(name: "api", value: "1"),
                    URLQueryItem(name: "query", value: address.map { "\(name),\($0)" } ?? coordinate),
                ]
            )
        else {
            return nil
        }
        return Location(
            latitude: latitude,
            longitude: longitude,
            appleMapsURL: appleMapsURL,
            googleMapsURL: googleMapsURL
        )
    }

    /// 店名に日本語や空白が入っても壊れないよう、URL は文字列をつなげずに `URLComponents` で組み立てる。
    private static func makeURL(host: String, path: String, queryItems: [URLQueryItem]) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        components.queryItems = queryItems
        return components.url
    }
}
