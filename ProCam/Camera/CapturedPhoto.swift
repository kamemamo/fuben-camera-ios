import Foundation
import ImageIO
import UIKit

/// 最後に撮った 1 枚。写真ライブラリを読む許可を求めずに見返せるよう、
/// 保存したものと同じデータをアプリの一時フォルダに置いておく
struct CapturedPhoto: Identifiable, Equatable, Sendable {
    let id = UUID()
    let url: URL

    private static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("LastPhoto", isDirectory: true)

    /// 書き込めなかったときは nil
    init?(data: Data) {
        url = Self.folder.appendingPathComponent(id.uuidString)
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try data.write(to: url)
        } catch {
            return nil
        }
    }

    func delete() {
        try? FileManager.default.removeItem(at: url)
    }

    /// 前に開いていたときの写真を消す
    static func deleteAll() {
        try? FileManager.default.removeItem(at: folder)
    }

    /// 画面に出す画像を読む。大きすぎるとメモリーを使いすぎるので、長い辺の上限を決めておく
    func loadImage(maxPixelSize: Int = 6000) async -> UIImage? {
        let url = url
        return await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            ]
            let index = CGImageSourceGetPrimaryImageIndex(source)
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options as CFDictionary) else {
                return nil
            }
            return UIImage(cgImage: image)
        }.value
    }
}
