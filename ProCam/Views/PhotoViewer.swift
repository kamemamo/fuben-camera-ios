import PhotosUI
import SwiftUI
import UIKit

/// 最後に撮った写真か、一覧で選んだ写真を画面いっぱいに出す。指で広げるか 2 回タップすると拡大する
struct PhotoViewer: View {
    let lastPhoto: CapturedPhoto?
    /// まだ保存中の写真があるか（終わるのを待って、新しいほうを出す）
    let isSaving: Bool
    let message: String?

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var loadedID: CapturedPhoto.ID?
    @State private var showsList = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var pickedPhoto: CapturedPhoto?
    @State private var isLoadingPicked = false
    @State private var pickFailed = false

    private var photo: CapturedPhoto? { pickedPhoto ?? lastPhoto }
    /// 一覧で選んだ写真を見ているあいだは、撮った写真の保存を待たない
    private var isWaiting: Bool { isLoadingPicked || (pickedPhoto == nil && isSaving) }

    var body: some View {
        ZStack {
            Color.black
            if isWaiting || (photo != nil && loadedID != photo?.id) {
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
                if let message = pickFailed ? String(localized: "写真を読み込めませんでした。") : message {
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
        // 写真ライブラリを読む許可は要らない。選んだ 1 枚だけがアプリに渡る
        .photosPicker(isPresented: $showsList, selection: $pickedItem, matching: .images,
                      preferredItemEncoding: .current)
        .task(id: pickedItem) { await loadPicked() }
        .onDisappear { pickedPhoto?.delete() }
    }

    private func loadPicked() async {
        guard let item = pickedItem else { return }
        // 同じ写真をもう一度選べるように戻しておく
        defer { if !Task.isCancelled { pickedItem = nil } }
        pickFailed = false
        isLoadingPicked = true
        defer { isLoadingPicked = false }
        guard let loaded = try? await item.loadTransferable(type: CapturedPhoto.self) else {
            pickFailed = !Task.isCancelled
            return
        }
        pickedPhoto?.delete()
        pickedPhoto = loaded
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
            Button { showsList = true } label: {
                capsuleLabel("一覧", systemImage: "square.grid.3x3")
            }
            .disabled(isLoadingPicked)
            // 保存中は、前の写真を渡さないように出さない
            if let photo, !isWaiting {
                ShareLink(items: photo.files) {
                    capsuleLabel("共有", systemImage: "square.and.arrow.up")
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
    }

    private func capsuleLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.system(size: 13, weight: .bold))
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(.black.opacity(0.5), in: Capsule())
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
