import SwiftUI
import UIKit

/// 最後に撮った写真を画面いっぱいに出す。指で広げるか 2 回タップすると拡大する
struct PhotoViewer: View {
    let photo: CapturedPhoto?
    /// まだ保存中の写真があるか（終わるのを待って、新しいほうを出す）
    let isSaving: Bool
    let message: String?
    let onOpenPhotos: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var loadedID: CapturedPhoto.ID?

    var body: some View {
        ZStack {
            Color.black
            if isSaving || (photo != nil && loadedID != photo?.id) {
                ProgressView()
                    .tint(.white)
                    .accessibilityLabel("写真を読み込み中")
            } else if let image {
                ZoomableImage(image: image)
            } else {
                Text("写真を表示できません。\n写真アプリで確かめてください。")
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.8))
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                buttons
                if let message {
                    Text(message)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.7), in: Capsule())
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .accessibilityAction(.escape) { dismiss() }
        .task(id: photo?.id) {
            guard let photo else { return }
            let loaded = await photo.loadImage()
            guard !Task.isCancelled else { return }
            image = loaded
            loadedID = photo.id
        }
    }

    private var buttons: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 44, height: 44)
                    .background(.black.opacity(0.5), in: Circle())
            }
            .accessibilityLabel("閉じる")
            Spacer()
            Button(action: onOpenPhotos) {
                Text("写真アプリを開く")
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(.black.opacity(0.5), in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }
}

private struct ZoomableImage: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> ZoomableImageScrollView { ZoomableImageScrollView() }

    func updateUIView(_ view: ZoomableImageScrollView, context: Context) {
        view.image = image
    }
}

private final class ZoomableImageScrollView: UIScrollView, UIScrollViewDelegate {
    private let imageView = UIImageView()
    private var fittedSize = CGSize.zero

    var image: UIImage? {
        get { imageView.image }
        set {
            guard newValue !== imageView.image else { return }
            imageView.image = newValue
            fittedSize = .zero
            setNeedsLayout()
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        backgroundColor = .black
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        decelerationRate = .fast
        addSubview(imageView)
        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = String(localized: "撮った写真")

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // 画面の向きが変わったら、全体が見える大きさに合わせ直す
        if bounds.size != fittedSize { fit() }
        centerImage()
    }

    private func fit() {
        guard let size = image?.size, size.width > 0, size.height > 0,
              bounds.width > 0, bounds.height > 0 else { return }
        fittedSize = bounds.size
        minimumZoomScale = 1
        maximumZoomScale = 1
        zoomScale = 1
        imageView.frame = CGRect(origin: .zero, size: size)
        contentSize = size
        let whole = min(bounds.width / size.width, bounds.height / size.height)
        // 写真の 1 画素が画面の 2 画素になる所まで拡大できる
        maximumZoomScale = max(whole * 3, 2 / traitCollection.displayScale)
        minimumZoomScale = whole
        zoomScale = whole
    }

    private func centerImage() {
        let x = max(0, (bounds.width - contentSize.width) / 2)
        let y = max(0, (bounds.height - contentSize.height) / 2)
        let inset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if contentInset != inset { contentInset = inset }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerImage() }

    @objc private func toggleZoom(_ recognizer: UITapGestureRecognizer) {
        guard zoomScale <= minimumZoomScale * 1.01 else {
            setZoomScale(minimumZoomScale, animated: true)
            return
        }
        // 写真の 1 画素が画面の 1 画素になる大きさ（ピントを確かめやすい）
        let scale = min(max(1 / traitCollection.displayScale, minimumZoomScale * 2), maximumZoomScale)
        let center = recognizer.location(in: imageView)
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        zoom(to: CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                        width: size.width, height: size.height), animated: true)
    }
}
