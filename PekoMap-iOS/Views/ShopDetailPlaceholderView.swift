import SwiftUI

/// 店舗詳細画面の仮の画面。#13 で作り直すまで、一覧で選んだお店が渡ってくることを確かめるために使う。
struct ShopDetailPlaceholderView: View {
    let shop: Shop

    var body: some View {
        Text("お店の詳しい情報は準備中です。")
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding()
            .navigationTitle(shop.name)
    }
}
