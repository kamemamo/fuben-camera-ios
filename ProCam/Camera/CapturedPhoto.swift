import CoreTransferable
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// アプリの中で見る 1 枚。写真ライブラリを読む許可を求めずに見返せるよう、
/// 保存したものと同じデータをアプリの一時フォルダに置いておく
struct CapturedPhoto: Identifiable, Equatable, Sendable {
    let id = UUID()
    /// 共有で渡すファイル。RAW+HEIF では HEIF と RAW の 2 つ
    let files: [URL]
    /// 画面に出すほう。RAW+HEIF では、撮ったときの見た目に近い HEIF
    private let url: URL

    private static let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("LastPhoto", isDirectory: true)

    /// 書き込めなかったときは nil
    init?(processed: Data?, raw: Data?) {
        // 共有した相手にも名前が見えるので、撮った日時を付ける。
        // 続けて撮っても重ならないよう、写真ごとにフォルダを分ける
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd_HHmmss"
        let name = "Fuben_\(formatter.string(from: Date()))"
        let folder = Self.folder.appendingPathComponent(id.uuidString, isDirectory: true)
        var files: [URL] = []
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if let processed {
                let file = folder.appendingPathComponent(name).appendingPathExtension(Self.fileExtension(of: processed))
                try processed.write(to: file)
                files.append(file)
            }
            if let raw {
                let file = folder.appendingPathComponent(name).appendingPathExtension("DNG")
                try raw.write(to: file)
                files.append(file)
            }
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
        guard let first = files.first else { return nil }
        self.files = files
        url = first
    }

    /// 写真の一覧で選んだ 1 枚。渡されたファイルはすぐ消えるので、写しを取っておく
    init(copying file: URL) throws {
        let folder = Self.folder.appendingPathComponent(id.uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent(file.lastPathComponent)
        files = [url]
        try FileManager.default.copyItem(at: file, to: url)
    }

    /// HEIF を使えないカメラでは JPEG になる
    private static func fileExtension(of data: Data) -> String {
        let type = CGImageSourceCreateWithData(data as CFData, nil).flatMap(CGImageSourceGetType) as String?
        return type == UTType.jpeg.identifier ? "JPG" : "HEIC"
    }

    func delete() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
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

extension CapturedPhoto: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { try CapturedPhoto(copying: $0.file) }
    }
}
