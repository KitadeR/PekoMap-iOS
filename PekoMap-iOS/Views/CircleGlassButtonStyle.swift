import SwiftUI

/// 地図の上や、シートの左上に置く丸いガラスのボタン（戻る・閉じる）。
///
/// 標準の `.buttonStyle(.glass)` は中身の外にさらに余白を足すので、中身を 44pt にすると一回り大きくなり、
/// 横に並ぶ条件の枠やチップより目立ってしまう。そこで、ガラスの丸を中身にじかに付け、見た目も押せる範囲も
/// 同じ大きさにする。戻る・閉じるの大きさは、ここ 1 か所で決める。
struct CircleGlassButtonStyle: ButtonStyle {
    /// 丸の直径の下限。押せる大きさの下限（Apple HIG の 44pt）と同じにする。
    static let minimumDiameter: CGFloat = 44

    /// 丸の直径。地図の画面の戻るボタンは、横の条件の枠の高さを渡してそろえる（文字を大きくする設定で枠が
    /// 高くなったときも、戻るボタンだけ小さく残らないように）。
    var diameter: CGFloat = Self.minimumDiameter

    func makeBody(configuration: Configuration) -> some View {
        let size = max(diameter, Self.minimumDiameter)
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Color.primary)
            .frame(width: size, height: size)
            .glassEffect(.regular.interactive(), in: .circle)
            .contentShape(.circle)
    }
}
