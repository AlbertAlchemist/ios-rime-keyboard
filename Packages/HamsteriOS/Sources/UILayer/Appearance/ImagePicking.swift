//
//  ImagePicking.swift
//
//  从相册选图，再裁成要的形状。用系统的选图界面，不需要相册权限。
//

import ImageIO
import PhotosUI
import SwiftUI
import UIKit

/// 要一张图：选图 → 裁剪 → 交回
struct ImageRequest: Identifiable {
  let id = UUID()
  /// 宽除以高
  var ratio: CGFloat
  var done: (UIImage) -> Void
}

struct ImagePickingView: UIViewControllerRepresentable {
  let request: ImageRequest
  @Environment(\.dismiss) private var dismiss

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  func makeUIViewController(context: Context) -> UINavigationController {
    var configuration = PHPickerConfiguration()
    configuration.filter = .images
    let picker = PHPickerViewController(configuration: configuration)
    picker.delegate = context.coordinator
    let navigation = UINavigationController(rootViewController: picker)
    navigation.isNavigationBarHidden = true
    return navigation
  }

  func updateUIViewController(_: UINavigationController, context _: Context) {}

  final class Coordinator: NSObject, PHPickerViewControllerDelegate {
    private let parent: ImagePickingView
    init(_ parent: ImagePickingView) { self.parent = parent }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
      guard let provider = results.first?.itemProvider else { return parent.dismiss() }
      provider.loadFileRepresentation(forTypeIdentifier: "public.image") { url, _ in
        let image = url.flatMap { Self.load($0) }
        DispatchQueue.main.async {
          guard let image = image else { return self.parent.dismiss() }
          let crop = CropViewController(image: image, ratio: self.parent.request.ratio) { result in
            if let result = result { self.parent.request.done(result) }
            self.parent.dismiss()
          }
          picker.navigationController?.isNavigationBarHidden = false
          picker.navigationController?.setViewControllers([crop], animated: true)
        }
      }
    }

    /// 照片可能有几千万像素，按需要的大小读
    private static func load(_ url: URL) -> UIImage? {
      let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 3000] as [CFString: Any]
      return CGImageSourceCreateWithURL(url as CFURL, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options as CFDictionary) }.map { UIImage(cgImage: $0) }
    }
  }
}

/// 双指缩放、拖动，框里的就是要的
final class CropViewController: UIViewController, UIScrollViewDelegate {
  private let image: UIImage
  private let ratio: CGFloat
  private let done: (UIImage?) -> Void
  let scroll = UIScrollView()
  private let picture: UIImageView
  private let hint = UILabel()

  init(image: UIImage, ratio: CGFloat, done: @escaping (UIImage?) -> Void) {
    self.image = image
    self.ratio = ratio
    self.done = done
    picture = UIImageView(image: image)
    super.init(nibName: nil, bundle: nil)
    title = "裁剪"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    overrideUserInterfaceStyle = .dark
    navigationItem.leftBarButtonItem = UIBarButtonItem(title: "取消", primaryAction: UIAction { [weak self] _ in self?.done(nil) })
    navigationItem.rightBarButtonItem = UIBarButtonItem(title: "完成", primaryAction: UIAction { [weak self] _ in self.map { $0.done($0.cropped()) } })
    scroll.delegate = self
    scroll.showsHorizontalScrollIndicator = false
    scroll.showsVerticalScrollIndicator = false
    scroll.contentInsetAdjustmentBehavior = .never
    // 框外的部分也看得见，但暗一些
    scroll.clipsToBounds = true
    scroll.layer.borderColor = UIColor.white.withAlphaComponent(0.8).cgColor
    scroll.layer.borderWidth = 1
    scroll.addSubview(picture)
    view.addSubview(scroll)
    hint.text = "拖动和缩放，框里的部分会用上"
    hint.font = .preferredFont(forTextStyle: .footnote)
    hint.textColor = .secondaryLabel
    hint.textAlignment = .center
    view.addSubview(hint)
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let area = view.bounds.inset(by: view.safeAreaInsets).insetBy(dx: 16, dy: 40)
    let width = min(area.width, area.height * ratio)
    let frame = CGRect(x: area.midX - width / 2, y: area.midY - width / ratio / 2, width: width, height: width / ratio)
    guard frame != scroll.frame, width > 0 else { return }
    scroll.frame = frame
    hint.frame = CGRect(x: 0, y: frame.maxY + 12, width: view.bounds.width, height: 20)
    scroll.zoomScale = 1
    picture.frame = CGRect(origin: .zero, size: image.size)
    scroll.contentSize = image.size
    let smallest = max(frame.width / image.size.width, frame.height / image.size.height)
    scroll.minimumZoomScale = smallest
    scroll.maximumZoomScale = smallest * 8
    scroll.zoomScale = smallest
    scroll.contentOffset = CGPoint(x: (scroll.contentSize.width - frame.width) / 2, y: (scroll.contentSize.height - frame.height) / 2)
  }

  func viewForZooming(in _: UIScrollView) -> UIView? { picture }

  func cropped() -> UIImage? {
    let zoom = scroll.zoomScale
    let rect = CGRect(x: scroll.contentOffset.x / zoom, y: scroll.contentOffset.y / zoom, width: scroll.bounds.width / zoom, height: scroll.bounds.height / zoom)
    return image.cgImage?.cropping(to: rect.integral.intersection(CGRect(origin: .zero, size: image.size))).map { UIImage(cgImage: $0) }
  }
}
