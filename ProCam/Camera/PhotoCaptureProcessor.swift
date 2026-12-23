import AVFoundation
import Photos
import UIKit
import UniformTypeIdentifiers

/// 1 回の撮影を受け持ち、写真ライブラリへ保存する
final class PhotoCaptureProcessor: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let note: String?
    private let onWillCapture: @Sendable () -> Void
    private let completion: @Sendable (CaptureResult) -> Void

    private var rawData: Data?
    private var processedData: Data?
    private var thumbnail: UIImage?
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
            errorMessage = String(localized: "撮影に失敗しました：\(error.localizedDescription)")
            return
        }
        if photo.isRawPhoto {
            rawData = photo.fileDataRepresentation()
        } else {
            processedData = photo.fileDataRepresentation()
        }
        if thumbnail == nil, let cgImage = photo.previewCGImageRepresentation() {
            let raw = photo.metadata[kCGImagePropertyOrientation as String] as? UInt32
            let orientation = raw.flatMap(CGImagePropertyOrientation.init(rawValue:)) ?? .right
            thumbnail = UIImage(cgImage: cgImage, scale: 1, orientation: UIImage.Orientation(orientation))
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput,
                     didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
                     error: Error?) {
        if let error, errorMessage == nil {
            errorMessage = String(localized: "撮影に失敗しました：\(error.localizedDescription)")
        }
        guard errorMessage == nil, rawData != nil || processedData != nil else {
            finish()
            return
        }
        save()
    }

    private func save() {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [self] status in
            guard status == .authorized || status == .limited else {
                errorMessage = String(localized: "写真の保存が許可されていません。設定アプリで「写真」へのアクセスを許可してください。")
                finish()
                return
            }
            PHPhotoLibrary.shared().performChanges({ [self] in
                // RAW+HEIF は 2 枚の写真に分けて保存する。1 枚にまとめると、写真アプリの共有で RAW を渡せない
                if let processedData {
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: processedData, options: nil)
                }
                if let rawData {
                    let rawOptions = PHAssetResourceCreationOptions()
                    rawOptions.uniformTypeIdentifier = UTType(AVFileType.dng.rawValue)?.identifier ?? AVFileType.dng.rawValue
                    PHAssetCreationRequest.forAsset().addResource(with: .photo, data: rawData, options: rawOptions)
                }
            }, completionHandler: { [self] success, error in
                if !success {
                    let reason = error?.localizedDescription ?? String(localized: "不明なエラー")
                    errorMessage = String(localized: "写真の保存に失敗しました：\(reason)")
                }
                finish()
            })
        }
    }

    private func finish() {
        let photo = errorMessage == nil ? CapturedPhoto(processed: processedData, raw: rawData) : nil
        completion(CaptureResult(thumbnail: thumbnail, photo: photo, errorMessage: errorMessage, note: note))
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
