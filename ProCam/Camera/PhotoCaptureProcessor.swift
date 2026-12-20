import AVFoundation
import Photos
import UIKit
import UniformTypeIdentifiers

/// 1 回の撮影を受け持ち、写真ライブラリへ保存する。
/// 3 レンズ同時撮影では、レンズごとに 1 枚ずつ届いた写真をまとめて保存する。
final class PhotoCaptureProcessor: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private struct ProcessedPhoto {
        let data: Data
        /// 並べ順（超広角 → 広角 → 望遠）
        let order: Int
    }

    private let note: String?
    private let onWillCapture: @Sendable () -> Void
    private let completion: @Sendable (CaptureResult) -> Void

    private var rawData: Data?
    private var processed: [ProcessedPhoto] = []
    private var thumbnail: UIImage?
    private var thumbnailIsWide = false
    private var errorMessage: String?

    init(note: String?,
         onWillCapture: @escaping @Sendable () -> Void,
         completion: @escaping @Sendable (CaptureResult) -> Void) {
        self.note = note
        self.onWillCapture = onWillCapture
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        onWillCapture()
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            // 同時撮影では 1 枚失敗しても、ほかのレンズの写真は保存する
            errorMessage = "撮影に失敗しました：\(error.localizedDescription)"
            return
        }
        guard let data = photo.fileDataRepresentation() else { return }
        if photo.isRawPhoto {
            rawData = data
        } else {
            processed.append(ProcessedPhoto(data: data, order: Self.order(of: photo.sourceDeviceType)))
        }

        // サムネイルは 1×（広角）の写真を優先する
        let isWide = photo.sourceDeviceType == .builtInWideAngleCamera
        if thumbnail == nil || (isWide && !thumbnailIsWide), let cgImage = photo.previewCGImageRepresentation() {
            let raw = photo.metadata[kCGImagePropertyOrientation as String] as? UInt32
            let orientation = raw.flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .right
            thumbnail = UIImage(cgImage: cgImage, scale: 1, orientation: UIImage.Orientation(orientation))
            thumbnailIsWide = isWide
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        if let error, errorMessage == nil {
            errorMessage = "撮影に失敗しました：\(error.localizedDescription)"
        }
        guard rawData != nil || !processed.isEmpty else {
            finish(savedCount: 0)
            return
        }
        save()
    }

    private static func order(of type: AVCaptureDevice.DeviceType?) -> Int {
        switch type {
        case .builtInUltraWideCamera?: 0
        case .builtInWideAngleCamera?: 1
        case .builtInTelephotoCamera?: 2
        default: 3
        }
    }

    private func save() {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [self] status in
            guard status == .authorized || status == .limited else {
                errorMessage = "写真の保存が許可されていません。設定アプリで「写真」へのアクセスを許可してください。"
                finish(savedCount: 0)
                return
            }
            let photos = processed.sorted { $0.order < $1.order }.map(\.data)
            let raw = rawData
            let count = raw != nil && photos.count == 1 ? 1 : photos.count + (raw == nil ? 0 : 1)

            PHPhotoLibrary.shared().performChanges({
                let rawOptions = PHAssetResourceCreationOptions()
                rawOptions.uniformTypeIdentifier = UTType(AVFileType.dng.rawValue)?.identifier ?? AVFileType.dng.rawValue

                if let raw, photos.count == 1 {
                    // RAW+HEIF：HEIF を表に、RAW を対になる素材として 1 枚にまとめる
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, data: photos[0], options: nil)
                    request.addResource(with: .alternatePhoto, data: raw, options: rawOptions)
                    return
                }
                // それ以外は 1 枚ずつ別の写真として保存する（同時撮影はレンズの順に並ぶ）
                for data in photos {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
                }
                if let raw {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: raw, options: rawOptions)
                }
            }, completionHandler: { [self] success, error in
                if !success {
                    errorMessage = "写真の保存に失敗しました：\(error?.localizedDescription ?? "不明なエラー")"
                }
                finish(savedCount: success ? count : 0)
            })
        }
    }

    private func finish(savedCount: Int) {
        completion(CaptureResult(thumbnail: thumbnail, errorMessage: errorMessage, note: note, savedCount: savedCount))
    }
}

private extension UIImage.Orientation {
    init(_ orientation: CGImagePropertyOrientation) {
        switch orientation {
        case .up: self = .up
        case .upMirrored: self = .upMirrored
        case .down: self = .down
        case .downMirrored: self = .downMirrored
        case .left: self = .left
        case .leftMirrored: self = .leftMirrored
        case .right: self = .right
        case .rightMirrored: self = .rightMirrored
        }
    }
}
