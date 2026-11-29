import SwiftUI

/// ジャンルを 1 つ選ぶ画面。検索条件画面の「ジャンル」から進み、選ぶと検索条件画面に戻る。
///
/// 最初は標準の `Picker`（`.navigationLink`）で作ったが、iOS 26.0 では「料理で選ぶ」などの見出しが選べる行のように
/// 並び、iOS 27.2 では選んでも前の画面に戻らなかった（どちらもシミュレータで確認）。どの OS でも同じ見た目と動きに
/// するため、一覧を自分で作る。
struct ShopGenrePickerView: View {
    @Binding var selection: ShopGenre?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                row(for: nil, title: "指定しない")
            }
            ForEach(ShopGenre.Category.allCases, id: \.self) { category in
                Section(category.title) {
                    ForEach(ShopGenre.genres(in: category)) { genre in
                        row(for: genre, title: genre.name)
                    }
                }
            }
        }
        .navigationTitle("ジャンル")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(for genre: ShopGenre?, title: String) -> some View {
        let isSelected = selection == genre
        return Button {
            selection = genre
            // 1 つしか選べないので、選んだらすぐ戻る（戻るボタンを押す手間を省く）。
            dismiss()
        } label: {
            HStack {
                // ボタンの中では文字がボタンの色（青）になるので、ほかの一覧とそろえて黒（ダークモードでは白）にする。
                Text(title)
                    .foregroundStyle(Color.primary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .accessibilityHidden(true)
                }
            }
        }
        // チェックの画像は読み上げないので、選ばれていることは「選択中」として伝える。
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    NavigationStack {
        ShopGenrePickerView(selection: .constant(nil))
    }
}
