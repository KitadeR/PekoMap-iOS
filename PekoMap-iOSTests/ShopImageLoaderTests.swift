import Foundation
import Synchronization
import Testing
import UIKit

@testable import PekoMap_iOS

struct ShopImageLoaderTests {
    @Test func loadsAndDecodesImageOnFirstRequest() async throws {
        let url = try #require(URL(string: "https://imgfp.hotp.jp/thumbnail.jpg"))
        let fetcher = FakeImageDataFetcher(.success(Self.makePNGData()))
        let loader = ShopImageLoader(fetcher: fetcher)

        #expect(loader.cachedImage(for: url) == nil)
        let image = try #require(await loader.image(for: url))

        #expect(image.size == CGSize(width: 2, height: 2))
        #expect(fetcher.requestedURLs == [url])
    }

    @Test func returnsSameDecodedImageWithoutFetchingAgain() async throws {
        let url = try #require(URL(string: "https://imgfp.hotp.jp/thumbnail.jpg"))
        let fetcher = FakeImageDataFetcher(.success(Self.makePNGData()))
        let loader = ShopImageLoader(fetcher: fetcher)

        let first = try #require(await loader.image(for: url))
        let second = try #require(await loader.image(for: url))

        // 同じインスタンスが返る＝データからもう一度デコードしていない。
        #expect(first === second)
        #expect(loader.cachedImage(for: url) === first)
        #expect(fetcher.requestedURLs.count == 1)
    }

    @Test func returnsNilAndRetriesAfterFetchFailure() async throws {
        let url = try #require(URL(string: "https://imgfp.hotp.jp/thumbnail.jpg"))
        let fetcher = FakeImageDataFetcher(.failure, .success(Self.makePNGData()))
        let loader = ShopImageLoader(fetcher: fetcher)

        #expect(await loader.image(for: url) == nil)
        #expect(loader.cachedImage(for: url) == nil)

        // 失敗は覚えておかないので、次に表示されたときにもう一度読み込む。
        #expect(await loader.image(for: url) != nil)
        #expect(fetcher.requestedURLs.count == 2)
    }

    @Test func returnsNilForDataThatIsNotAnImage() async throws {
        let url = try #require(URL(string: "https://imgfp.hotp.jp/thumbnail.jpg"))
        let fetcher = FakeImageDataFetcher(.success(Data("not an image".utf8)))
        let loader = ShopImageLoader(fetcher: fetcher)

        #expect(await loader.image(for: url) == nil)
        #expect(loader.cachedImage(for: url) == nil)
    }

    @Test func keepsImagesPerURL() async throws {
        let url = try #require(URL(string: "https://imgfp.hotp.jp/thumbnail.jpg"))
        let otherURL = try #require(URL(string: "https://imgfp.hotp.jp/large.jpg"))
        let fetcher = FakeImageDataFetcher(.success(Self.makePNGData()), .success(Self.makePNGData()))
        let loader = ShopImageLoader(fetcher: fetcher)

        let thumbnail = try #require(await loader.image(for: url))
        let large = try #require(await loader.image(for: otherURL))

        #expect(thumbnail !== large)
        #expect(fetcher.requestedURLs == [url, otherURL])
    }

    /// 2×2px の PNG。デコードできる本物の画像データを、通信せずに用意するため。
    private static func makePNGData() -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2), format: makeOneScaleFormat()).pngData { context in
            UIColor.systemOrange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
    }

    /// 端末の画面の倍率に関係なく、ポイントとピクセルを 1 対 1 にする（大きさの確認がずれないように）。
    private static func makeOneScaleFormat() -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return format
    }
}

/// 通信せずに決めたデータや失敗を返す `ImageDataFetching` の偽物。読み込みを頼まれた URL を記録する。
nonisolated final class FakeImageDataFetcher: ImageDataFetching {
    enum Outcome: Sendable {
        case success(Data)
        case failure
    }

    private struct State {
        var outcomes: [Outcome]
        var requestedURLs: [URL] = []
    }

    private let state: Mutex<State>

    init(_ outcomes: Outcome...) {
        state = Mutex(State(outcomes: outcomes))
    }

    var requestedURLs: [URL] { state.withLock { $0.requestedURLs } }

    func imageData(from url: URL) async throws -> Data {
        let outcome = state.withLock { state in
            state.requestedURLs.append(url)
            return state.outcomes.removeFirst()
        }
        switch outcome {
        case .success(let data): return data
        case .failure: throw URLError(.notConnectedToInternet)
        }
    }
}
