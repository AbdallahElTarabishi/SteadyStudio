import SwiftUI
import UIKit

/// Displays a processed monitoring frame (peaking / zebra / false color) on top of
/// the live preview. Shown only when `image` is non-nil.
struct VideoPreviewRenderView: UIViewRepresentable {
    let image: CGImage?

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: UIImageView, context: Context) {
        guard let image = image else { return }
        uiView.image = UIImage(cgImage: image)
    }
}
