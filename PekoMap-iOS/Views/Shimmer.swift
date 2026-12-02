import SwiftUI

extension View {
    /// 読み込み中の仮の枠に、薄い光が左から右へ流れる動き（シマー）を付ける。
    ///
    /// 灰色の形が止まったままだと、読み込んでいるのか、止まっているのかが分かりにくい。光を流して「今取りに行っている」
    /// ことを伝える。光は仮の枠の形（灰色の帯や角丸の四角）の中だけに出す。
    func shimmering() -> some View {
        modifier(Shimmer())
    }
}

/// `shimmering()` の中身。仮の枠を出しているところ（ホーム・地図のカード・一覧）で同じ動きを使うため、ここ 1 か所で決める。
private struct Shimmer: ViewModifier {
    /// 光が端から端まで流れる時間と、流れ終わってから次に流れ始めるまでの間。速すぎると落ち着かず、止まりが無いと
    /// 光がつながって見えるので、1.2 秒で流して 0.2 秒止める。
    private static let sweepDuration: Double = 1.2
    private static let pauseDuration: Double = 0.2

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if reduceMotion {
            // 「視差効果を減らす」がオンのときは動かさず、灰色の形だけを残す。
            content
        } else {
            content
                .overlay {
                    TimelineView(.animation) { timeline in
                        GeometryReader { proxy in
                            light(width: proxy.size.width, at: timeline.date)
                        }
                    }
                    // 光は仮の枠の形の中だけに出す（帯と帯の間の白いところは光らせない）。
                    .mask { content }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
        }
    }

    private func light(width: CGFloat, at date: Date) -> some View {
        let bandWidth = width * 0.6
        let cycle = Self.sweepDuration + Self.pauseDuration
        // 時刻から位置を決めるので、画面にある仮の枠はどれも同じ速さで、そろって光る。
        let elapsed = date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle)
        let progress = min(elapsed / Self.sweepDuration, 1)
        let offset = -bandWidth + (width + bandWidth) * progress
        // ダークモードでは灰色が暗いので、光も弱くする（明るすぎると点滅して見えるため）。
        // ライトでは仮の枠の灰色がもともと薄いので、白をほぼそのまま重ねないと光が見えない。
        let highlight = Color.white.opacity(colorScheme == .dark ? 0.15 : 0.9)
        return LinearGradient(colors: [.clear, highlight, .clear], startPoint: .leading, endPoint: .trailing)
            .frame(width: bandWidth)
            .offset(x: offset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
