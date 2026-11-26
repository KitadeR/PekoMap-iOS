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
    }

    let name: String
    /// 店名の下に出すジャンル。予算は「予算」の枠で出すので、ここには入れない。
    let genre: String?
    /// 店名の下に小さく出す一言。店の説明の飾りで、探す情報ではないので、空なら出さない。
    let catchCopy: String?
    let photoURL: URL?
    /// 何の店か → いつ行けるか → どこにあるか → いくらか、の順（#14 で決めた順番）。
    let sections: [Section]
    /// 無い店ではボタンを出さない。
    let pageURL: URL?

    init(shop: Shop) {
        name = shop.name
        genre = Self.nonEmpty(shop.genre.name)
        catchCopy = Self.nonEmpty(shop.catchCopy)
        photoURL = shop.photo.largeURL
        pageURL = shop.pageURL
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
                ]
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

    /// 空文字や空白だけの値を nil にそろえる。API は値が無い項目を空文字で返すため。
    private static func nonEmpty(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
