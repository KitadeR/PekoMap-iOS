import Observation
import UIKit

/// 写真のデータを取ってくる窓口。テストで通信せずに、決めたデータや失敗を返せるよう差し替える。
protocol ImageDataFetching: Sendable {
    nonisolated func imageData(from url: URL) async throws -> Data
}

nonisolated enum ImageLoadingError: Error, Equatable {
    /// HTTP ステータスが 2xx 以外。
    case httpStatus(Int)
}

/// `URLSession` で写真のデータを取ってくる実装。
nonisolated struct URLSessionImageDataFetcher: ImageDataFetching {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    @concurrent
    func imageData(from url: URL) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ImageLoadingError.httpStatus(http.statusCode)
        }
        return data
    }
}

/// お店の写真を読み込み、デコードした画像を URL ごとに覚えておく。
///
/// `URLSession` の `URLCache` でも通信は省けるが、持っているのはデータなので、使うたびにデコードし直しになる
/// （`AsyncImage` では、一覧で行が画面に戻るたびに読み直していた。#36 のコメント）。ここではデコード済みの
/// `UIImage` を持ち、一度デコードした写真は、行が作り直されても詳細を開き直しても、そのまま使う。
/// 一覧と詳細で同じキャッシュを使うため、アプリで 1 つだけ作って `@Environment` で渡す。
@Observable
final class ShopImageLoader {
    /// キャッシュに持つ枚数の上限。
    ///
    /// `NSCache` は上限が無くてもメモリが足りなくなると自分で消すが、いつ・どれだけ消すかは公式に書かれていない。
    /// 一覧はスクロールで 1,000 件を超えて読めるので（渋谷 1km で 1,270 件）、上限が無いと、デコードした写真
    /// （1 枚あたり約 113〜227KB）を 100MB 以上持ち続けることがある。200 枚なら、すべて詳細の大きい写真でも
    /// 約 45MB に収まり、一覧で行き来する範囲の写真は十分に残る。写真の大きさは 2 種類だけなので、容量ではなく
    /// 枚数で決めている。
    static let defaultCountLimit = 200

    @ObservationIgnored private let fetcher: any ImageDataFetching
    @ObservationIgnored private let cache = NSCache<NSURL, UIImage>()

    init(fetcher: any ImageDataFetching = URLSessionImageDataFetcher(), countLimit: Int = defaultCountLimit) {
        self.fetcher = fetcher
        cache.countLimit = countLimit
    }

    /// デコード済みの画像がキャッシュにあれば返す。通信もデコードもしないので、画面を描くたびに呼んでよい。
    func cachedImage(for url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    /// 写真を読み込んで返す。キャッシュにあればそれを返し、通信もデコードもしない。
    ///
    /// 読めなかったときは nil を返す。写真の代わりの見た目を出すだけなので、エラーとしては扱わない。
    /// 失敗はキャッシュしないので、次に表示されたときにもう一度読み込む。
    func image(for url: URL) async -> UIImage? {
        if let cached = cachedImage(for: url) {
            return cached
        }
        guard let data = try? await fetcher.imageData(from: url),
            let image = await Self.decode(data)
        else {
            return nil
        }
        cache.setObject(image, forKey: url as NSURL)
        return image
    }

    /// データから、表示用にデコードし終えた画像を作る。キャッシュにはこれを入れるので、表示のたびにデコードしない。
    ///
    /// `byPreparingForDisplay()` は `prepareForDisplay(completionHandler:)` の async 版。Apple のドキュメントでは
    /// 「画像をデコードし、表示用の新しい画像を返す」もので、デコードで画面が引っかかるときに、その処理を
    /// メインスレッドの外へ移すために使うとされている。デコードできないときは nil が返るので、読めなかった写真として扱う。
    /// `@concurrent` にするのは、データから画像を作る処理もメインスレッドで行わないため。
    @concurrent
    private static func decode(_ data: Data) async -> UIImage? {
        guard let image = UIImage(data: data) else {
            return nil
        }
        return await image.byPreparingForDisplay()
    }
}
