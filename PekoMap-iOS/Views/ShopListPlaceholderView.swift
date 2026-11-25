import SwiftUI

/// 検索結果画面の仮の画面。#12 で一覧に置き換えるまで、検索条件画面から条件が渡ってくることを確かめるために使う。
struct ShopListPlaceholderView: View {
    let query: ShopSearchQuery

    var body: some View {
        List {
            LabeledContent("検索範囲", value: query.range.label)
            LabeledContent("緯度", value: query.latitude.formatted(.number.precision(.fractionLength(4))))
            LabeledContent("経度", value: query.longitude.formatted(.number.precision(.fractionLength(4))))
        }
        .navigationTitle("検索結果")
    }
}

#Preview {
    NavigationStack {
        ShopListPlaceholderView(query: ShopSearchQuery(latitude: 35.658, longitude: 139.7016))
    }
}
