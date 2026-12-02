import SwiftUI

/// 位置情報が使えないうちに、ホームの代わりに全画面で出す案内。
///
/// PekoMap は今いる場所の近くのお店を探すアプリで、位置情報が無いと何も探せない。だから、ホームを出して中身が空のまま
/// にするより、何が必要で次に何をすればよいかを 1 画面で伝える。
struct LocationPermissionView: View {
    enum Kind {
        /// 位置情報の確認にまだ答えていない。「続ける」で OS の確認を出す。
        case intro
        /// OS の確認を出している間。案内の文と絵は消して、白い画面だけにする（確認を読むことに集中できるように）。
        case asking
        /// 許可されなかった、または端末全体の位置情報サービスがオフ。設定アプリでしか直せない。
        case denied
    }

    let kind: Kind
    let onContinue: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            switch kind {
            case .intro:
                ScrollView {
                    intro
                        .padding(.horizontal, 24)
                        .padding(.top, 72)
                }
                .scrollBounceBehavior(.basedOnSize)
                // Apple HIG「Privacy」：確認の前に出す画面のボタンは 1 つだけにし、「許可」ではなく「続ける」のような
                // 言葉にする。閉じる・あとで、は置かない（確認を見ずに抜けられると、選ぶ機会を逸らすことになるため）。
                primaryButton("続ける", action: onContinue)
            case .asking:
                Spacer()
            case .denied:
                ScrollView {
                    denied
                        .padding(.horizontal, 24)
                        .padding(.top, 72)
                }
                .scrollBounceBehavior(.basedOnSize)
                primaryButton("設定を開く", action: onOpenSettings)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemBackground))
    }

    // MARK: - 案内（まだ答えていない）

    private var intro: some View {
        VStack(spacing: 16) {
            Text("近くのお店を探すために\n現在地を使います")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("このあと、次のような確認が出ます。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            PermissionAlertSample()
                .padding(.vertical, 8)
            Text("使ってよければ「アプリの使用中は許可」を押してください。あとから設定アプリで変えられます。")
                .font(.subheadline)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 設定の案内（許可されなかった）

    private var denied: some View {
        VStack(spacing: 16) {
            Text("位置情報がオフのため\n近くのお店を探せません")
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("PekoMap は、今いる場所の近くのお店を探すアプリです。設定アプリで位置情報をオンにすると使えます。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            VStack(alignment: .leading, spacing: 14) {
                // 「設定を開く」で開けるのは設定アプリの PekoMap の画面まで（その先の位置情報の画面へ直接開く公開の方法は
                // 無い）。端末によっては設定アプリの最初の画面が開くこともあるので、そのときの道順も添える。
                step(1, "下の「設定を開く」を押す")
                step(2, "「位置情報」を押す（見つからないときは「アプリ」→「PekoMap」の中）")
                step(3, "「このアプリの使用中」を選ぶ")
                step(4, "PekoMap に戻ると、近くのお店が出ます")
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
            // 端末全体の位置情報サービスがオフでも「拒否」と同じ扱いになるので、その確認先も書いておく。
            Text("端末全体の位置情報サービスがオフのときは、設定アプリの「プライバシーとセキュリティ」→「位置情報サービス」もオンにしてください。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func step(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(number)")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .frame(minWidth: 28, minHeight: 28)
                .background(Color.key, in: .circle)
                .accessibilityHidden(true)
            Text(text)
                .font(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("手順\(number)、\(text)")
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 56)
        }
        .buttonStyle(PrimaryButtonStyle())
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
    }
}

/// OS の位置情報の確認の見本。押す前に「このあと何が出て、使うならどこを押すか」が分かるようにする。
/// 本物と取り違えないよう、角丸の箱とボタンだけの簡単な形にし、押しても何も起きない。言葉と並びは本物と同じにする。
private struct PermissionAlertSample: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isArrowNudged = false

    private static let options = ["1度だけ許可", "アプリの使用中は許可", "許可しない"]
    private static let recommended = "アプリの使用中は許可"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("“PekoMap” に位置情報の使用を許可しますか？")
                .font(.footnote.bold())
            ForEach(Self.options, id: \.self) { option in
                let isRecommended = option == Self.recommended
                Text(option)
                    .font(.footnote.weight(isRecommended ? .bold : .regular))
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .background(Color(.systemGray5), in: .capsule)
                    .overlay {
                        if isRecommended {
                            Capsule().stroke(Color.key, lineWidth: 2)
                        }
                    }
                    .overlay(alignment: .trailing) {
                        if isRecommended {
                            arrow
                        }
                    }
            }
        }
        .padding(14)
        .frame(maxWidth: 300)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 24))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("このあと出る確認の見本。1度だけ許可、アプリの使用中は許可、許可しない、の 3 つから選びます")
    }

    /// 押すところを指す矢印。ボタンの方へ小さく行き来させて目を引く。「動きを減らす」がオンなら止める。
    private var arrow: some View {
        Image(systemName: "arrow.left")
            .font(.title3.bold())
            .foregroundStyle(Color.key)
            .offset(x: 40 + (isArrowNudged ? -6 : 0))
            .accessibilityHidden(true)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true)) {
                    isArrowNudged = true
                }
            }
    }
}

#Preview("案内") {
    LocationPermissionView(kind: .intro, onContinue: {}, onOpenSettings: {})
}

#Preview("設定の案内") {
    LocationPermissionView(kind: .denied, onContinue: {}, onOpenSettings: {})
}
