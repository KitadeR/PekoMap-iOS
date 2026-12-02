import SwiftUI

/// ホットペッパーグルメ Webサービスのクレジット。
///
/// ご利用案内で、API を使うすべてのアプリに表示する義務がある（#7）。検索結果と店舗詳細の両方から使うので、
/// 文言とリンク先を 1 か所にまとめる。利用規約でクレジットの改変は禁止されているので、文言は変えない。
struct HotPepperCreditView: View {
    /// 寄せる向き。ふだんは真ん中、地図の画面では左下の Apple のロゴとぶつからないよう右に寄せる。
    var alignment: HorizontalAlignment = .center

    /// ご利用案内で指定されたリンク先。
    private static let serviceURL = URL(string: "http://webservice.recruit.co.jp/")

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            poweredBy
            // ご利用案内の「画像利用の際は【画像提供：ホットペッパー グルメ】と必ず明記」が、
            // クレジットの画像のことかお店の写真のことか読み切れないので、お店の写真を出すこのアプリでは並べて出す。
            Text("【画像提供：ホットペッパー グルメ】")
                .font(.caption2)
                .foregroundStyle(.secondary)
                // 上のリンクは押しやすさのために 44pt の高さを取っていて、文字の下が空く。2 行がひとまとまりに
                // 見えるよう、その空きに重ねて近づける。押せない文字なので、リンクを押す邪魔をしないようにする。
                .padding(.top, -12)
                .allowsHitTesting(false)
        }
        .multilineTextAlignment(alignment == .trailing ? .trailing : .center)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }

    @ViewBuilder
    private var poweredBy: some View {
        // ご利用案内の HTML と同じく、リンクは「ホットペッパーグルメ Webサービス」の部分。
        // Link の中では `.secondary` がリンクの色（アプリ全体の色）を薄くした色になるので、「Powered by」はシステムの灰色を
        // 指定する。リンクの部分は下線で押せることを伝える（色はアプリ全体の色の黒）。
        let label = Text("Powered by \(Text("ホットペッパーグルメ Webサービス").foregroundStyle(.tint).underline())")
            .font(.footnote)
            .foregroundStyle(Color(uiColor: .secondaryLabel))
        // 決まった文字列なので URL は必ず作れるが、強制アンラップを避けるため、作れなかったときも文言だけは出す
        // （表示の義務を満たすため）。
        if let url = Self.serviceURL {
            Link(destination: url) {
                label
                    // 文字が小さいので、押せる部分を 44pt 以上にする。
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
        } else {
            label
        }
    }
}

#Preview {
    HotPepperCreditView()
        .padding()
}
