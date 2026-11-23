import SwiftUI

/// M1 の疎通確認用の仮画面。現在地の取得結果だけを表示する。
/// M2 で検索画面に置き換えるため、表示以外の処理（権限の判断・位置取得）は LocationProvider に任せている。
struct ContentView: View {
    @State private var locationProvider = LocationProvider()
    @State private var message = "現在地を取得していません"

    var body: some View {
        VStack(spacing: 16) {
            Text("PekoMap")
                .font(.largeTitle.bold())
            Text(message)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("locationMessage")
            Button("現在地を取得") {
                Task { await fetchLocation() }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }

    private func fetchLocation() async {
        do {
            let coordinate = try await locationProvider.currentCoordinate()
            message = String(format: "緯度 %.4f / 経度 %.4f", coordinate.latitude, coordinate.longitude)
            if locationProvider.isAccuracyReduced {
                message += "\nおおよその位置のため、数 km ずれていることがあります。"
            }
        } catch LocationError.denied {
            // 端末全体の位置情報サービスがオフの場合も「拒否」になるので、両方の確認先を案内する。
            message = "位置情報を使えません。設定アプリで、位置情報サービスがオンになっているか、PekoMap の位置情報の許可を確認してください。"
        } catch {
            message = "現在地を取得できませんでした。"
        }
    }
}

#Preview {
    ContentView()
}
