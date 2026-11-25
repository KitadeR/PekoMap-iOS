import CoreLocation

@testable import PekoMap_iOS

/// 権限の状態と CoreLocation への要求を記録するだけの偽物。
/// `LocationProvider` と、それを使う ViewModel のテストで共有する。
final class FakeLocationManager: LocationManaging {
    var authorizationStatus: CLAuthorizationStatus
    var accuracyAuthorization: CLAccuracyAuthorization
    private(set) var authorizationRequestCount = 0
    private(set) var locationRequestCount = 0

    init(status: CLAuthorizationStatus, accuracy: CLAccuracyAuthorization = .fullAccuracy) {
        authorizationStatus = status
        accuracyAuthorization = accuracy
    }

    func requestWhenInUseAuthorization() { authorizationRequestCount += 1 }
    func requestLocation() { locationRequestCount += 1 }
}

/// Task で始めた呼び出しが、continuation を登録するところまで進むのを待つ。
/// 子タスクの実行開始タイミングはスケジューラ次第なので、1 回の yield だけでは足りないことがある。
func settle() async {
    for _ in 0..<50 { await Task.yield() }
}
